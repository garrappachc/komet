# Komet

<!-- Written by komet on every start. Edits here are overwritten. -->

If `AGENTS.local.md` is in this folder, read it too: the person's own notes on
their setup (what they changed, how they like it). Komet never writes or
replaces it; put lasting notes about this machine's dock there.

Komet is a dock for KDE Plasma 6 on Wayland: an app list with running dots,
parabolic zoom, pinned | running separator, auto-hide, tooltips. Its whole
interface is the QML in `ui/`, and the dock reloads it while it runs. When
someone asks for something ("bigger dots", "a clock on the right", "add a
Trash applet", "make it hide faster"), you do it by editing `ui/`. Nothing in
the shipped dock is special: it is built from the same parts you have.

## The files

| Path | What it is | Written by |
|---|---|---|
| `ui/Main.qml` | the dock: window, bar, icons, zoom, menu, auto-hide | you (copied from `default/` on first start) |
| `ui/SettingsWindow.qml` | the "Configure Dock…" window | you |
| `ui/layout.mjs` | the zoom math, a pure function | you |
| `ui/*` | anything else you add: more `.qml` files are types usable from `Main.qml` by file name | you |
| `default/` | the shipped UI of this version, for reference and diffs. Don't edit: rewritten on every start | komet |
| `ui.error` | exists only when the last load of `ui/` failed: why | komet |
| `ui.log` | the running UI's warnings (binding errors, TypeErrors), since it was loaded | komet |
| `komet.conf` | settings and pinned apps (`QtCore.Settings` in `Main.qml`) | the UI |
| `AGENTS.local.md` | the person's notes | them, or you when asked |

## Changing things safely

1. Edit files in `ui/`. Every save reloads the dock (after 300 ms).
2. If the new UI fails to load, **the last good one keeps running** and
   `ui.error` says why. Check for it after every edit:
   `cat ~/.config/komet/ui.error 2>/dev/null || echo loaded`.
3. A UI can load and still be broken at run time: read `ui.log`.
4. Before calling something done:
   - `komet --check` loads `ui/` once offscreen (throwaway settings) and prints
     `ok` or the errors (exit code 1). `komet --check <dir>` checks another
     folder, e.g. a draft before you copy it into `ui/`.
   - `qmllint` (`/usr/lib/qt6/bin/qmllint`) catches typos statically; expect
     some noise about context properties (`komet`, `plasmaTheme`).
   - `komet --shot /tmp/dock.png` saves what the running dock draws, then look
     at it. The picture is the whole transparent surface, the bar at the
     bottom; it has no blur (the compositor adds that). It shows the dock as it
     is right now: hidden by auto-hide means an empty picture (check
     `autoHide` in `komet.conf`).
5. Escape hatch: `komet --safe` replaces the running dock with the built-in
   UI and ignores `ui/`. To start over: move `ui/` away and run `komet`.
   Running `komet` always replaces the running dock; start it detached so it
   outlives your shell: `setsid -f komet`.

## The host: what C++ gives the QML

The root of `Main.qml` must be a `Window` with `visible: false`: komet makes
it a layer-shell surface (scope `dock`, top layer, anchored bottom/left/right,
no keyboard) on the primary screen, then shows it. Its height is yours.

- `komet.setRegions(input, background)` (two `rect`s in window coordinates):
  `input` is where the surface takes pointer input, everything else is
  click-through; `background` is where KWin blurs and adds contrast behind
  the bar (shaped like the theme's panel SVG). Call it whenever the bar or
  the hover state changes, as `syncRegions()` in `Main.qml` does. An empty
  rect is ignored.
- `plasmaTheme`: the Plasma theme (`Plasma::Theme`): `plasmaTheme.palette`
  and the rest of its properties.
- `LayerShell.Window.exclusionZone` (`import org.kde.layershell`): space the
  dock reserves at the screen edge; 0 lets windows go under it.

## QML that works here

- `org.kde.taskmanager`: `TasksModel` (apps and windows, pinning via
  `launcherList`, `requestActivate`, `requestNewInstance`, `requestClose`,
  `move`, ...), `ActivityInfo`, `VirtualDesktopInfo`. Roles: `display`,
  `decoration`, `AppName`, `IsWindow`, `IsActive`, `IsLauncher`,
  `HasLauncher`, `IsGroupParent`, `IsStartup`, `LauncherUrlWithoutIcon`.
  Read `/usr/lib/qt6/qml/org/kde/taskmanager/taskmanager.qmltypes` for the rest.
- `org.kde.kirigami`: `Icon`, `Units` (durations follow the system's
  animation speed), `Theme`, `Separator`, `FormLayout` for settings.
- `org.kde.ksvg`: `FrameSvgItem { imagePath: "widgets/panel-background" }`,
  the current Plasma theme's panel look.
- `QtQuick.Controls` (Breeze-styled): `Menu`, `ToolTip`, `SpinBox`, ...
- `QtCore`: `Settings` (persists into `komet.conf`).
- `Qt.labs.folderlistmodel`: list and watch a folder.
- `Qt.openUrlExternally(url)`: open a file, folder or `trash:/` in its app.
- Other modules: `ls /usr/lib/qt6/qml/`, and read their `.qmltypes`.

There is no API yet to run programs, call D-Bus or read arbitrary files from
QML. If a request needs one, say so rather than faking it.

## Hard-won rules

- Keep icons on whole pixels at rest (`Math.round`) and at their native size;
  scale a separate large, mipmapped copy for zoom. Otherwise they blur.
- `Menu` needs `popupType: Popup.Window` to leave the dock surface; open it at
  the click point (`popup(item, x, y)`): Wayland gives no global cursor.
- Never make a `ToolTip` a `Popup.Window`: the popup grabs the pointer and the
  dock never sees it leave. Draw tooltips inside the surface instead.
- Work in unzoomed coordinates for anything that depends on the pointer
  (zoom, drop targets), or the zoom feeds back into itself and jitters.
- Every pixel of the surface that should not take clicks must be outside the
  `input` rect; the surface spans the whole screen width.
