#include <KScreen/Config>
#include <KScreen/ConfigMonitor>
#include <KScreen/GetConfigOperation>
#include <KScreen/Output>
#include <KSvg/FrameSvg>
#include <KWindowEffects>
#include <LayerShellQt/Window>
#include <Plasma/Theme>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QRegion>

// The bits QML can't do: input mask (so the transparent zoom headroom is click-through)
// and KWin blur/contrast behind the panel SVG, using the Plasma theme's own settings.
class Komet : public QObject
{
    Q_OBJECT
public:
    explicit Komet(Plasma::Theme *theme)
        : m_theme(theme)
    {
        // Same SVG the QML draws; resolves to the current Plasma theme.
        m_frame.setImagePath(QStringLiteral("widgets/panel-background"));
        connect(theme, &Plasma::Theme::themeChanged, this, &Komet::apply);
    }

    QWindow *window = nullptr;

    Q_INVOKABLE void setRegions(const QRectF &input, const QRectF &background)
    {
        m_input = input.toAlignedRect();
        m_background = background.toAlignedRect();
        apply();
    }

    // Also called after the surface is recreated (moving screens unmaps/remaps it).
    void apply()
    {
        // An empty region means "whole surface" to KWin, so never send one.
        if (!window || m_background.isEmpty()) {
            return;
        }
        m_frame.resizeFrame(m_background.size());
        const QRegion mask = m_frame.mask();
        const QRegion blur = mask.isEmpty() ? QRegion(m_background) : mask.translated(m_background.topLeft());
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
    Plasma::Theme *m_theme;
    KSvg::FrameSvg m_frame;
    QRegion m_input;
    QRect m_background;
};

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("komet"));
    app.setOrganizationName(QStringLiteral("komet"));
    app.setDesktopFileName(QStringLiteral("komet"));

    Plasma::Theme theme;
    Komet komet(&theme);

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("komet"), &komet);
    engine.rootContext()->setContextProperty(QStringLiteral("plasmaTheme"), &theme);
    engine.loadFromModule("Komet", "Main");

    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().value(0));
    if (!window) {
        return 1;
    }
    komet.window = window;

    // Must be configured before the window is first shown.
    auto *ls = LayerShellQt::Window::get(window);
    ls->setScope(QStringLiteral("dock"));
    ls->setLayer(LayerShellQt::Window::LayerTop);
    ls->setAnchors({LayerShellQt::Window::AnchorBottom, LayerShellQt::Window::AnchorLeft, LayerShellQt::Window::AnchorRight});
    ls->setExclusiveZone(window->property("exclusiveZone").toInt());
    ls->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);

    // Qt's primaryScreen() doesn't follow Plasma's screen priority on Wayland; libkscreen does.
    // A layer surface can't change output, so moving means unmap + remap.
    KScreen::ConfigPtr config;
    auto place = [&] {
        const auto primary = config ? config->primaryOutput() : KScreen::OutputPtr();
        QScreen *target = QGuiApplication::primaryScreen();
        for (QScreen *s : QGuiApplication::screens()) {
            if (primary && s->name() == primary->name()) {
                target = s;
            }
        }
        if (window->isVisible() && ls->screen() == target) {
            return;
        }
        window->hide();
        window->setScreen(target);
        ls->setScreen(target);
        window->show();
        komet.apply();
    };
    QObject::connect(new KScreen::GetConfigOperation, &KScreen::ConfigOperation::finished, &app, [&](KScreen::ConfigOperation *op) {
        config = qobject_cast<KScreen::GetConfigOperation *>(op)->config();
        if (config) {
            KScreen::ConfigMonitor::instance()->addConfig(config);
            QObject::connect(config.data(), &KScreen::Config::prioritiesChanged, &app, place);
        }
        place(); // also the first show; falls back to Qt's primary if kscreen is unavailable
    });
    QObject::connect(&app, &QGuiApplication::screenAdded, &app, place);
    QObject::connect(&app, &QGuiApplication::screenRemoved, &app, [&] { QMetaObject::invokeMethod(&app, place, Qt::QueuedConnection); });

    return app.exec();
}

#include "main.moc"
