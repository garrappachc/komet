#include <KSvg/FrameSvg>
#include <KWindowEffects>
#include <LayerShellQt/Window>
#include <Plasma/Theme>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusReply>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QGuiApplication>
#include <QWindow>
#include <QIcon>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QRegion>
#include <QSettings>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QThread>
#include <QTimer>
#include <cstdio>
#include <map>
#include <memory>

// The UI is plain QML in ~/.config/komet/ui, reloaded on change, so agents (and people) can
// rewrite the dock without rebuilding. This host keeps only what QML can't do.
// See data/AGENTS.md, installed to ~/.config/komet/AGENTS.md on every start.

static const QString builtinDir = QStringLiteral(":/qt/qml/Komet/src/");
static const QStringList uiFiles = {QStringLiteral("Main.qml"), QStringLiteral("SettingsWindow.qml"), QStringLiteral("Trash.qml"), QStringLiteral("Previews.qml"), QStringLiteral("layout.mjs")};

static QString home()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/komet/");
}

static void writeFile(const QString &path, const QByteArray &data)
{
    QFile f(path);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(data);
    }
}

static void copyBuiltin(const QString &to)
{
    QDir().mkpath(to);
    for (const QString &name : uiFiles) {
        QFile::remove(to + name);
        QFile::copy(builtinDir + name, to + name);
        QFile::setPermissions(to + name, QFile::ReadOwner | QFile::WriteOwner | QFile::ReadGroup | QFile::ReadOther);
    }
}

// `komet` in QML: what QML can't do. One per loaded UI (parented to its engine), so a reload
// drops pending callbacks with the engine they belong to.
// - input mask (so the transparent zoom headroom is click-through) and KWin blur/contrast
//   behind the panel SVG, using the Plasma theme's own settings;
// - small system primitives for agent-written widgets: run programs, read files.
class Komet : public QObject
{
    Q_OBJECT
    // The Plasma theme's colours for things on the panel. (Plasma::Theme's QPalette is
    // undefined in QML, so these are the way to get them.)
    Q_PROPERTY(QColor textColor READ textColor NOTIFY colorsChanged)
    Q_PROPERTY(QColor highlightColor READ highlightColor NOTIFY colorsChanged)
public:
    Komet(Plasma::Theme *theme, QQmlEngine *engine)
        : QObject(engine)
        , m_theme(theme)
        , m_engine(engine)
    {
        // Same SVG the QML draws; resolves to the current Plasma theme.
        m_frame.setImagePath(QStringLiteral("widgets/panel-background"));
        connect(theme, &Plasma::Theme::themeChanged, this, &Komet::apply);
        connect(theme, &Plasma::Theme::themeChanged, this, &Komet::colorsChanged);
    }

    QWindow *window = nullptr;

    QColor textColor() const
    {
        return m_theme->color(Plasma::Theme::TextColor);
    }
    QColor highlightColor() const
    {
        return m_theme->color(Plasma::Theme::HighlightColor);
    }

Q_SIGNALS:
    void colorsChanged();

public:

    // input: where the surface takes pointer input. background, and optionally a popup (the
    // window previews): panel-SVG-shaped areas that get blur and contrast.
    Q_INVOKABLE void setRegions(const QRectF &input, const QRectF &background, const QRectF &popup = QRectF())
    {
        m_input = input.toAlignedRect();
        m_background = background.toAlignedRect();
        m_popup = popup.toAlignedRect();
        apply();
    }

    // Runs argv[0] with the rest as arguments (no shell); callback(exitCode, stdout, stderr).
    // A program that can't start reports exitCode -1 and the reason in stderr.
    Q_INVOKABLE void exec(const QStringList &argv, const QJSValue &callback = QJSValue())
    {
        auto *p = new QProcess(this); // dies with this UI, callback included
        connect(p, &QProcess::finished, this, [this, p, callback](int code, QProcess::ExitStatus status) {
            call(callback, {status == QProcess::NormalExit ? code : -1, QString::fromUtf8(p->readAllStandardOutput()), QString::fromUtf8(p->readAllStandardError())});
            p->deleteLater();
        });
        connect(p, &QProcess::errorOccurred, this, [this, p, callback](QProcess::ProcessError e) {
            if (e == QProcess::FailedToStart) {
                call(callback, {-1, QString(), p->errorString()});
                p->deleteLater();
            }
        });
        if (argv.isEmpty()) {
            call(callback, {-1, QString(), QStringLiteral("exec: empty argv")});
            return;
        }
        p->start(argv.first(), argv.mid(1));
    }

    // Starts a program that outlives the dock (an app, a file manager).
    Q_INVOKABLE bool startDetached(const QStringList &argv)
    {
        return !argv.isEmpty() && QProcess::startDetached(argv.first(), argv.mid(1));
    }

    // A whole text file, or null if it can't be read. "~/" means the home folder.
    Q_INVOKABLE QVariant readFile(QString path) const
    {
        if (path.startsWith(QStringLiteral("~/"))) {
            path.replace(0, 1, QDir::homePath());
        }
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? QVariant(QString::fromUtf8(f.readAll())) : QVariant();
    }

    // Also called after the surface is recreated (moving screens unmaps/remaps it).
    void apply()
    {
        // An empty region means "whole surface" to KWin, so never send one.
        if (!window || m_background.isEmpty()) {
            return;
        }
        QRegion blur = shape(m_background);
        if (!m_popup.isEmpty()) {
            blur += shape(m_popup);
        }
        window->setMask(m_input);
        KWindowEffects::enableBlurBehind(window, m_theme->blurBehindEnabled(), blur);
        KWindowEffects::enableBackgroundContrast(window,
                                                 m_theme->backgroundContrastEnabled(),
                                                 m_theme->backgroundContrast(),
                                                 m_theme->backgroundIntensity(),
                                                 m_theme->backgroundSaturation(),
                                                 blur);
    }

private:
    // The panel SVG's own outline (rounded corners) at this size and place.
    QRegion shape(const QRect &rect)
    {
        m_frame.resizeFrame(rect.size());
        const QRegion mask = m_frame.mask();
        return mask.isEmpty() ? QRegion(rect) : mask.translated(rect.topLeft());
    }

    void call(const QJSValue &callback, const QJSValueList &args)
    {
        if (!callback.isCallable()) {
            return;
        }
        const QJSValue r = callback.call(args);
        if (r.isError()) { // an exception in the callback: report it like any QML error
            QQmlError e;
            e.setUrl(QUrl(r.property(QStringLiteral("fileName")).toString()));
            e.setLine(r.property(QStringLiteral("lineNumber")).toInt());
            e.setDescription(r.toString());
            Q_EMIT m_engine->warnings({e});
        }
    }

    Plasma::Theme *m_theme;
    QQmlEngine *m_engine;
    KSvg::FrameSvg m_frame;
    QRegion m_input;
    QRect m_background;
    QRect m_popup;
};

// Loads a UI folder into its own engine; problems end up in `errors`.
static std::unique_ptr<QQmlApplicationEngine> loadUi(const QString &dir, Plasma::Theme *theme, QStringList *errors)
{
    auto engine = std::make_unique<QQmlApplicationEngine>();
    auto *komet = new Komet(theme, engine.get());
    QObject::connect(engine.get(), &QQmlEngine::warnings, engine.get(), [errors](const QList<QQmlError> &list) {
        for (const QQmlError &e : list) {
            errors->append(e.toString());
        }
    });
    engine->rootContext()->setContextProperty(QStringLiteral("komet"), komet);
    engine->rootContext()->setContextProperty(QStringLiteral("plasmaTheme"), theme);
    const QString main = dir + QStringLiteral("Main.qml");
    engine->load(main.startsWith(u':') ? QUrl(QStringLiteral("qrc") + main) : QUrl::fromLocalFile(main));
    if (!qobject_cast<QQuickWindow *>(engine->rootObjects().value(0))) {
        if (errors->isEmpty()) {
            errors->append(main + QStringLiteral(": the root object must be a Window"));
        }
        return nullptr;
    }
    return engine;
}

// The running docks, one per screen, each its own engine on the same UI folder: owns them,
// swaps them on reload, answers D-Bus.
class Host : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.komet")
public:
    Host(Plasma::Theme *theme, bool safe)
        : m_theme(theme)
        , m_safe(safe)
    {
        m_debounce.setSingleShot(true);
        m_debounce.setInterval(300); // editors write in several steps
        connect(&m_debounce, &QTimer::timeout, this, &Host::Reload);
        connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_debounce, qOverload<>(&QTimer::start));
        connect(&m_watcher, &QFileSystemWatcher::fileChanged, &m_debounce, qOverload<>(&QTimer::start));
        // komet.conf is replaced on every write (rename), so watch its folder.
        m_confWatcher.addPath(home());
        connect(&m_confWatcher, &QFileSystemWatcher::directoryChanged, this, &Host::syncConfig);
        m_conf = readConfig();

        connect(qApp, &QGuiApplication::screenAdded, this, [this](QScreen *s) {
            QStringList errors;
            if (!add(s, m_dir, errors) && !add(s, builtinDir, errors)) {
                appendLog(QStringLiteral("no dock for screen %1:\n%2").arg(s->name(), errors.join(u'\n')));
            }
        });
        connect(qApp, &QGuiApplication::screenRemoved, this, [this](QScreen *s) {
            auto node = m_docks.extract(s);
            if (!node.empty()) {
                node.mapped().engine.release()->deleteLater(); // not from inside Qt's screen teardown
            }
        });
    }

    void start()
    {
        const QString ui = home() + QStringLiteral("ui/");
        if (!QFileInfo::exists(ui + QStringLiteral("Main.qml"))) {
            copyBuiltin(ui);
        }
        if (m_safe) {
            report(QStringLiteral("safe mode (komet --safe): running the built-in UI, ui/ is not loaded"));
            QStringList errors;
            swap(errors, builtinDir);
            return;
        }
        m_watcher.addPath(ui);
        if (!Reload()) {
            QStringList errors;
            swap(errors, builtinDir);
            appendLog(QStringLiteral("ui/ failed to load (see ui.error); running the built-in UI"));
        }
    }

public Q_SLOTS:
    // Loads ~/.config/komet/ui. On failure the current UI keeps running and ui.error says why.
    Q_SCRIPTABLE bool Reload()
    {
        const QString ui = home() + QStringLiteral("ui/");
        for (const QString &name : uiFiles) {
            if (QFileInfo::exists(ui + name)) {
                m_watcher.addPath(ui + name); // re-add: saving by rename drops the watch
            }
        }
        QStringList errors;
        if (!swap(errors, ui)) {
            report(QStringLiteral("%1: ui/ failed to load; %2 keeps running\n\n%3\n")
                       .arg(QDateTime::currentDateTime().toString(Qt::ISODate), m_docks.empty() ? QStringLiteral("the built-in UI") : QStringLiteral("the last good UI"),
                            errors.join(u'\n')));
            return false;
        }
        QFile::remove(home() + QStringLiteral("ui.error"));
        return true;
    }

    // Saves what the dock window on the primary screen draws (no blur: that's the compositor's).
    Q_SCRIPTABLE QString Shot(const QString &path)
    {
        auto it = m_docks.find(QGuiApplication::primaryScreen());
        if (it == m_docks.end()) {
            it = m_docks.begin();
        }
        return it != m_docks.end() && it->second.window->grabWindow().save(path) ? path : QString();
    }

    Q_SCRIPTABLE void Quit()
    {
        QMetaObject::invokeMethod(qApp, &QCoreApplication::quit, Qt::QueuedConnection);
    }

private:
    struct Dock {
        std::unique_ptr<QQmlApplicationEngine> engine;
        QQuickWindow *window;
    };

    // Loads `dir` once per screen; all or nothing, so a broken edit leaves every dock as it was.
    bool swap(QStringList &errors, const QString &dir)
    {
        std::map<QScreen *, Dock> old;
        std::swap(old, m_docks);
        for (QScreen *s : QGuiApplication::screens()) {
            if (!add(s, dir, errors)) {
                std::swap(old, m_docks);
                return false; // the half-built new docks go with `old`
            }
        }
        m_dir = dir;
        // From here on, warnings (binding errors, TypeErrors) go to ui.log.
        writeFile(home() + QStringLiteral("ui.log"),
                  QStringLiteral("%1: loaded %2\n").arg(QDateTime::currentDateTime().toString(Qt::ISODate), dir).toUtf8() + errors.join(u'\n').toUtf8());
        return true; // the old UI goes once the new one is up
    }

    bool add(QScreen *screen, const QString &dir, QStringList &errors)
    {
        auto engine = loadUi(dir, m_theme, &errors);
        if (!engine) {
            return false;
        }
        QObject::disconnect(engine.get(), &QQmlEngine::warnings, nullptr, nullptr);
        connect(engine.get(), &QQmlEngine::warnings, this, [this](const QList<QQmlError> &list) {
            for (const QQmlError &e : list) {
                appendLog(e.toString());
            }
        });

        auto *window = qobject_cast<QQuickWindow *>(engine->rootObjects().value(0));
        // Must be configured before the window is first shown. A layer surface stays on its output.
        auto *ls = LayerShellQt::Window::get(window);
        ls->setScope(QStringLiteral("dock"));
        ls->setLayer(LayerShellQt::Window::LayerTop);
        ls->setAnchors({LayerShellQt::Window::AnchorBottom, LayerShellQt::Window::AnchorLeft, LayerShellQt::Window::AnchorRight});
        ls->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        window->setScreen(screen);
        ls->setScreen(screen);
        auto *komet = engine->rootContext()->contextProperty(QStringLiteral("komet")).value<Komet *>();
        komet->window = window;
        window->show();
        komet->apply();
        m_docks[screen] = {std::move(engine), window};
        return true;
    }

    // Each dock has its own QML Settings, and those don't notice each other's writes. So when
    // komet.conf changes (a pin, a setting, a hand edit), the keys that changed go to every
    // dock. Only changed keys: a dock mid-edit (dragging a slider) keeps its newer value.
    static QVariantMap readConfig()
    {
        QSettings s; // same file and in-process cache as QML's Settings
        s.sync();
        QVariantMap map;
        for (const QString &k : s.allKeys()) {
            map[k] = s.value(k);
        }
        return map;
    }

    void syncConfig()
    {
        const QVariantMap now = readConfig();
        for (auto it = now.begin(); it != now.end(); ++it) {
            if (m_conf.value(it.key()) == it.value()) {
                continue;
            }
            for (auto &[screen, dock] : m_docks) {
                for (QObject *o : dock.window->findChildren<QObject *>()) {
                    if (QByteArray(o->metaObject()->className()).startsWith("QQmlSettings") && o->property("category").toString().isEmpty()
                        && o->metaObject()->indexOfProperty(it.key().toUtf8()) >= 0) {
                        o->setProperty(it.key().toUtf8(), it.value());
                    }
                }
            }
        }
        m_conf = now;
    }

    void report(const QString &text)
    {
        writeFile(home() + QStringLiteral("ui.error"), text.toUtf8());
    }

    void appendLog(const QString &line)
    {
        QFile f(home() + QStringLiteral("ui.log"));
        if (f.open(QIODevice::Append)) {
            f.write(line.toUtf8() + '\n');
        }
    }

    Plasma::Theme *m_theme;
    bool m_safe;
    QString m_dir = builtinDir; // the UI the docks run, for screens plugged in later
    std::map<QScreen *, Dock> m_docks;
    QFileSystemWatcher m_watcher;
    QFileSystemWatcher m_confWatcher;
    QVariantMap m_conf;
    QTimer m_debounce;
};

// komet --check [dir] [--shot file.png]: load a UI folder once, offscreen, on a copy of the
// settings (pins included, auto-hide off so a picture shows the bar).
static int check(const QString &dir, const QString &shot)
{
    QTemporaryDir settings;
    QDir().mkpath(settings.path() + QStringLiteral("/komet"));
    QFile::copy(home() + QStringLiteral("komet.conf"), settings.path() + QStringLiteral("/komet/komet.conf"));
    QSettings(settings.path() + QStringLiteral("/komet/komet.conf"), QSettings::IniFormat).setValue(QStringLiteral("autoHide"), false);
    QSettings::setPath(QSettings::NativeFormat, QSettings::UserScope, settings.path());

    // Offscreen has no KDE platform theme, so take the icon theme from Plasma's config.
    const QString kdeglobals = QStandardPaths::locate(QStandardPaths::GenericConfigLocation, QStringLiteral("kdeglobals"));
    QIcon::setThemeSearchPaths(QStandardPaths::locateAll(QStandardPaths::GenericDataLocation, QStringLiteral("icons"), QStandardPaths::LocateDirectory));
    QIcon::setThemeName(QSettings(kdeglobals, QSettings::IniFormat).value(QStringLiteral("Icons/Theme"), QStringLiteral("breeze")).toString());

    Plasma::Theme theme;
    QStringList errors;
    auto engine = loadUi(QDir(dir).absolutePath() + u'/', &theme, &errors);
    if (engine) {
        auto *window = qobject_cast<QQuickWindow *>(engine->rootObjects().value(0));
        window->setWidth(1600); // the layer shell would make it screen-wide
        window->show();
        QTimer::singleShot(1500, qApp, &QCoreApplication::quit); // let bindings and timers run
        qApp->exec();
        if (!shot.isEmpty() && !window->grabWindow().save(shot)) {
            errors.append(QStringLiteral("--shot: could not save ") + shot);
        }
    }
    for (const QString &e : std::as_const(errors)) {
        std::fprintf(stderr, "%s\n", qPrintable(e));
    }
    std::printf("%s\n", errors.isEmpty() ? "ok" : "FAIL");
    return errors.isEmpty() ? 0 : 1;
}

static const char usage[] =
    "Usage: komet [--safe]            run the dock (replaces a running one)\n"
    "       komet --check [dir] [--shot file.png]\n"
    "                                 load a UI folder offscreen (default ~/.config/komet/ui), report errors,\n"
    "                                 optionally save a picture of it (your pins, auto-hide off, no windows)\n"
    "       komet --shot [file.png]   save what the running dock draws (default komet-shot.png)\n"
    "Files and how to change the dock: ~/.config/komet/AGENTS.md\n";

int main(int argc, char **argv)
{
    const QString cmd = argc > 1 ? QString::fromLocal8Bit(argv[1]) : QString();
    const QString arg = argc > 2 ? QString::fromLocal8Bit(argv[2]) : QString();
    if (cmd == u"--help" || cmd == u"-h") {
        std::printf("%s", usage);
        return 0;
    }
    if (cmd == u"--check") {
        qputenv("QT_QPA_PLATFORM", "offscreen");
        qputenv("QT_QUICK_BACKEND", "software"); // so --shot can read the frame back
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("komet"));
    app.setOrganizationName(QStringLiteral("komet"));
    app.setDesktopFileName(QStringLiteral("komet"));

    if (cmd == u"--check") {
        QStringList rest = app.arguments().mid(2);
        const QString dir = !rest.isEmpty() && !rest.first().startsWith(u'-') ? rest.takeFirst() : home() + QStringLiteral("ui");
        const QString shot = rest.size() == 2 && rest.first() == u"--shot" ? QFileInfo(rest.last()).absoluteFilePath() : QString();
        return check(dir, shot);
    }
    auto bus = QDBusConnection::sessionBus();
    const QString service = QStringLiteral("org.kde.komet");
    if (cmd == u"--shot") {
        const QString path = QFileInfo(arg.isEmpty() ? QStringLiteral("komet-shot.png") : arg).absoluteFilePath();
        QDBusReply<QString> reply = QDBusInterface(service, QStringLiteral("/Komet"), service, bus).call(QStringLiteral("Shot"), path);
        if (!reply.isValid() || reply.value().isEmpty()) {
            std::fprintf(stderr, "komet --shot: %s\n", reply.isValid() ? "could not grab the dock window" : qPrintable(reply.error().message()));
            return 1;
        }
        std::printf("%s\n", qPrintable(reply.value()));
        return 0;
    }
    if (!cmd.isEmpty() && cmd != u"--safe") {
        std::fprintf(stderr, "%s", usage);
        return 2;
    }

    // One dock at a time: a new one replaces the running one (handy after edits to the host).
    if (!bus.registerService(service)) {
        QDBusInterface(service, QStringLiteral("/Komet"), service, bus).call(QStringLiteral("Quit"));
        for (int i = 0; i < 50 && bus.interface()->isServiceRegistered(service); i++) {
            QThread::msleep(100);
        }
        bus.registerService(service);
    }

    QDir().mkpath(home());
    QFile agents(QStringLiteral(":/AGENTS.md"));
    if (agents.open(QIODevice::ReadOnly)) {
        writeFile(home() + QStringLiteral("AGENTS.md"), agents.readAll());
    }
    copyBuiltin(home() + QStringLiteral("default/")); // reference copy of the shipped UI, for diffs

    // KIO launches apps (a click on a pin) with an activation token for the focus window or,
    // as the dock never has focus, the first window there is; it creates that window if
    // needed. With docks coming and going per screen, the first could be a never-shown popup
    // window (menu, tooltip), and creating one of those outside its popup crashes in Qt.
    // So the first window is this one: never shown, never destroyed, safe to create.
    QWindow tokenWindow;
    Plasma::Theme theme;
    Host host(&theme, cmd == u"--safe");
    bus.registerObject(QStringLiteral("/Komet"), &host, QDBusConnection::ExportScriptableSlots);
    host.start();
    return app.exec();
}

#include "main.moc"
