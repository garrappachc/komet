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
| `ui/Previews.qml` | window previews: live thumbnails of a running app's windows | you |
| `ui/Trash.qml` | the Trash applet: the example to copy for a new applet | you |
| `ui/layout.mjs` | the zoom math, a pure function | you |
| `ui/*` | anything else you add: more `.qml` files are types usable from `Main.qml` by file name | you |
| `default/` | the shipped UI of this version, for reference and diffs. Don't edit: rewritten on every start | komet |
| `ui.error` | exists only when the last load of `ui/` failed: why | komet |
| `ui.log` | the running UI's warnings (binding errors, TypeErrors), since it was loaded | komet |
| `komet.conf` | settings and pinned apps (`QtCore.Settings` in `Main.qml`) | the UI |
| `AGENTS.local.md` | the person's notes | them, or you when asked |

## Changing things safely

1. Edit files in `ui/`. Every save reloads the dock (after 300 ms). For a
   change across several files, work on a draft copy and copy it into `ui/`
   in one command, so the dock never loads it half-applied.
2. If the new UI fails to load, **the last good one keeps running** and
   `ui.error` says why. Check for it after every edit:
   `cat ~/.config/komet/ui.error 2>/dev/null || echo loaded`.
3. A UI can load and still be broken at run time: read `ui.log`. Your own
   `console.log` goes to journald, not there; to see it, run the check with
   `QT_FORCE_STDERR_LOGGING=1 komet --check ...`.
4. Before calling something done:
   - `komet --check` loads `ui/` once offscreen and prints `ok` or the errors
     (exit code 1), including exceptions in the first 1.5 s of running.
     `komet --check <dir>` checks another folder, e.g. a draft before you
     copy it into `ui/`. It works on a copy of the settings, so it never
     changes them.
   - `komet --check [dir] --shot /tmp/check.png` also saves a picture of that
     offscreen dock: the person's pins and settings, auto-hide off, no windows
     open (so no running dots or unpinned apps), not hovered. The best way to
     see a change, and the only one while the real dock is hidden.
   - Neither check can click, hover or drag. Say what you could not try, so
     the person tries it on the live dock.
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
no keyboard), then shows it. Its height is yours.

There is one dock per screen: `Main.qml` is loaded once per screen, each copy
in its own QML engine (its own `komet`, `TasksModel`, `Settings`). They share
nothing in memory; when `komet.conf` changes, the host copies the changed keys
into every copy's (category-less) `Settings`, so pins and settings stay in step.
State that lives only in QML (hover, open menus, the order of running unpinned
apps) is per screen. `komet --shot` grabs the dock on the primary screen.

- `komet.setRegions(input, background[, popup])` (`rect`s in window
  coordinates): `input` is where the surface takes pointer input, everything
  else is click-through; `background`, and `popup` if given (the previews
  panel), are where KWin blurs and adds contrast (shaped like the theme's
  panel SVG). Call it whenever the bar or
  the hover state changes, as `syncRegions()` in `Main.qml` does. An empty
  rect is ignored.
- `komet.textColor`, `komet.highlightColor`: the Plasma theme's colours for
  things drawn on the panel (dots, lines, highlights); they follow theme
  changes. Use these, not `plasmaTheme.palette`, which is undefined in QML
  (a Rectangle given it silently turns white).
- `plasmaTheme`: the Plasma theme (`Plasma::Theme`): `themeName`,
  `blurBehindEnabled`, `backgroundContrast` and the rest of its properties.
- `komet.exec(argv, callback)`: runs a program (no shell; use
  `["sh", "-c", "..."]` if you need one) and calls
  `callback(exitCode, stdout, stderr)` when it ends. A program that can't
  start gives exit code -1 and the reason in stderr. Pending callbacks are
  dropped when the UI reloads.
- `komet.startDetached(argv)`: starts an app that outlives the dock; `true`
  if it started.
- `komet.readFile(path)`: a whole text file, `undefined` if unreadable. `~/`
  is the home folder. For folders, use `Qt.labs.folderlistmodel`.
- D-Bus goes through `exec`: `qdbus6 <service> <path> <method> [args]`, or
  `busctl --user --json=short call ...` for typed calls and JSON output.
- `LayerShell.Window.exclusionZone` (`import org.kde.layershell`): space the
  dock reserves at the screen edge; 0 lets windows go under it.

## Adding an applet

`Trash.qml` is the reference applet; copy its shape:

- An `Item` that is one more slot in the row: `Main.qml` adds it to
  `slotCount`, places it at `row.xs[i]` with width `slot * row.scales[i]`,
  and gives `layout()` a gap before it (`[[at, width], ...]`) for its
  separator. Zoom, the cursor's fixed point and centring then just work.
- Two icons like the app delegates: native size on whole pixels at rest, a
  large mipmapped copy scaled while zoomed.
- `HoverHandler` + in-surface `ToolTip`, `TapHandler` for clicks, a `Menu`
  with `popupType: Popup.Window` opened at the click point.
- State from the system without polling where possible (`FolderListModel`
  watches the trash folder); actions through `komet.exec`/`startDetached`;
  a confirmation (`kdialog`) before anything destructive.
- Drops arrive through the dock-wide `DropArea` in `Main.qml`, which hands
  them to whichever applet is under the pointer.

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
- Live window thumbnails: `TaskManager.ScreencastingRequest { uuid }` (a
  window id from the `WinIdList` role) gives a `nodeId` for
  `PipeWireSourceItem` (`import org.kde.pipewire`). See `Previews.qml`; the
  stream runs while the item exists, so create them only when shown.
- `Qt.openUrlExternally(url)`: open a file, folder or `trash:/` in its app.
- Other modules: `ls /usr/lib/qt6/qml/`, and read their `.qmltypes`.

Poll with a `Timer` for things that don't notify (a `Timer` around `exec` or
`readFile` every few seconds is fine; every frame is not). Anything that needs
more from the host (new Wayland protocols, KWin interfaces, signals from
D-Bus) is a change to komet itself: say so rather than faking it.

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
- Drag-and-drop only reaches the surface inside the `input` rect too. With
  auto-hide on, a hidden dock has just its 1 px strip at the bottom edge: a
  drop target must count a drag over that strip as hovering, so the dock
  comes up for it.
- `FolderListModel` given a folder that doesn't exist lists the working
  directory instead, silently. Check `folder` against what you set before
  trusting `count` (see `Trash.qml`).
- `ui/` may hold more than QML: tests or notes next to the code are fine
  (e.g. a `node` test for `layout.mjs`); only `.qml` and `.mjs` files that
  `Main.qml` uses are loaded.
