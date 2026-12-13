# komet

A minimal dock for KDE Plasma 6 (Wayland): pinned apps | running apps, with running dots and parabolic zoom.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/gallery/demo-dark.gif">
  <img src="docs/gallery/demo-light.gif" alt="Sweeping the pointer along Komet: icons magnify with tooltips, then System Settings bounces while it starts">
</picture>

## Gallery

Real screenshots from KWin, in your browser's light or dark theme (Breeze Light / Breeze Dark).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/gallery/rest-dark.png">
  <img src="docs/gallery/rest-light.png" alt="The dock at rest: pinned apps, a separator, a running unpinned app, the trash">
</picture>

Pinned apps first, then running ones, then the trash; dots mark running apps. Blur and
contrast come from the Plasma theme.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/gallery/previews-dark.png">
  <img src="docs/gallery/previews-light.png" alt="Live window previews of two Dolphin windows above the dock">
</picture>

Rest on a running app for live previews of its windows; click one to switch to it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/gallery/menu-dark.png">
  <img src="docs/gallery/menu-light.png" alt="Right-click menu: New Window, Unpin, Close, Configure Dock">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/gallery/bounce-dark.png">
  <img src="docs/gallery/bounce-light.png" alt="An icon bouncing while its app starts">
</picture>

Right click for the usual actions; an app bounces while it starts.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/gallery/settings-dark.png">
  <img src="docs/gallery/settings-light.png" alt="The Configure Komet window">
</picture>

Everything applies live. Regenerate these (and the clip at the top, also as `.mp4`) with `docs/gallery.sh light` and `docs/gallery.sh dark`
(a private nested KWin with a throwaway home, so nothing on your desktop is touched).

## How it works

Uses the same parts as plasmashell, so it looks and behaves like Plasma:

| Concern | Provided by |
|---|---|
| Window list, pinned launchers, grouping, activities, startup feedback, activate/minimize | `org.kde.taskmanager` (libtaskmanager, the stock Task Manager's backend) |
| Docking to the screen edge, reserved space | LayerShellQt (`zwlr_layer_shell_v1`, scope `dock`) |
| Background, shadow, rounded mask | Current Plasma theme SVG (`widgets/panel-background`) via KSvg |
| Blur + background contrast | KWindowEffects, configured from the Plasma theme (like panels) |
| Indicator colors | Plasma theme colours (`Plasma::Theme::color`) |
| Animation speed | Kirigami units (follows System Settings → Animation speed) |
| Minimize animation target | `requestPublishDelegateGeometry` |
| Window previews | KWin screencasts (`zkde_screencast_unstable_v1`) over PipeWire, via `ScreencastingRequest` + `PipeWireSourceItem`, like the stock task manager |

## Build

```sh
sudo pacman -S cmake extra-cmake-modules kdialog # kdialog: "Empty Trash" confirmation
cmake -B build -G Ninja -DCMAKE_INSTALL_PREFIX=~/.local
cmake --build build && cmake --install build
```

Installing matters: KWin only hands out the window-list protocol to executables named
in an installed `.desktop` file with `X-KDE-Wayland-Interfaces`. Run it from the
installed path (`~/.local/bin/komet`), not from `build/`.

Start on login: System Settings → Autostart → Add Application → Komet.

## Use

- Left click: launch / activate / minimize if already active
- Middle click: new instance
- Hover: app name tooltip; rest on a running app for live window previews (click one to switch to it)
- Trash (right end): click opens it, drop files to trash them, right click: Open, Empty Trash
- Drag: reorder (within pinned or within running apps)
- Auto-hide on: push the pointer against the bottom edge under the dock to bring it back
- Right click: New Window, Pin/Unpin, Close, Configure Dock…

The settings window (icon size, spacing, magnification and its reach, distance from the screen edge,
auto-hide, current-desktop-only, window previews) applies changes live. Pins and settings live in
`~/.config/komet/komet.conf`. The zoom math is in `src/layout.mjs`; check it with
`node src/layout.test.mjs`.

## Changing the dock (agents welcome)

The whole UI is plain QML in `~/.config/komet/ui/`, copied there on first start and
reloaded on every save; nothing needs rebuilding. Tell your agent what you want and point it
at `~/.config/komet/AGENTS.md` (rewritten on every start): the files, the host API, how to
check a change and how to get back.

```sh
komet --check [dir]      # load a UI folder offscreen, print ok or the errors
komet --shot file.png    # save what the running dock draws
komet --safe             # run the built-in UI, ignore ui/
komet                    # (re)start: replaces a running dock
```

A broken edit leaves the last good UI running and says why in `~/.config/komet/ui.error`;
run-time warnings go to `ui.log`. `default/` holds this version's shipped UI for diffs.

## End-to-end test

```sh
cmake --build build && cmake --install build && tests/e2e/run.sh
```

Runs the installed dock in a private headless KWin (own D-Bus session, fresh config, so it never
touches your desktop) with two apps, drives a real pointer through KWin's EIS interface
(`build/ei-input`, libei), takes screenshots with Spectacle and checks hover zoom, zoom
tracking, tooltips, leaving, the context menu, clicks, drag-to-reorder, the settings window, auto-hide, and the agent loop (edit, reload, broken edit, `--check`, `--shot`). Screenshots and logs end up in `build/e2e/`.

CI (`.github/workflows/ci.yml`) builds komet, runs the layout test and `komet --check`, and runs
this same end-to-end test in an Arch container on a virtual GPU (`vgem`; Mesa renders in
software). Its screenshots are uploaded as the `e2e` artifact.

## Not (yet) included

Dodge-windows hiding, multi-monitor (shows on the primary screen),
non-bottom edges, X11.
