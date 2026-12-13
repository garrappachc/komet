# komet

A minimal dock for KDE Plasma 6 (Wayland): pinned apps | running apps, with running dots and parabolic zoom.

Uses the same parts as plasmashell, so it looks and behaves like Plasma:

| Concern | Provided by |
|---|---|
| Window list, pinned launchers, grouping, activities, startup feedback, activate/minimize | `org.kde.taskmanager` (libtaskmanager, the stock Task Manager's backend) |
| Docking to the screen edge, reserved space | LayerShellQt (`zwlr_layer_shell_v1`, scope `dock`) |
| Background, shadow, rounded mask | Current Plasma theme SVG (`widgets/panel-background`) via KSvg |
| Blur + background contrast | KWindowEffects, configured from the Plasma theme (like panels) |
| Indicator colors | Plasma theme palette |
| Animation speed | Kirigami units (follows System Settings → Animation speed) |
| Minimize animation target | `requestPublishDelegateGeometry` |

## Build

```sh
sudo pacman -S cmake extra-cmake-modules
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
- Hover: app name tooltip
- Drag: reorder (within pinned or within running apps)
- Auto-hide on: push the pointer against the bottom edge under the dock to bring it back
- Right click: New Window, Pin/Unpin, Close, Configure Dock…

The settings window (icon size, spacing, magnification and its reach, distance from the screen edge,
auto-hide, current-desktop-only) applies changes live. Pins and settings live in
`~/.config/komet/komet.conf`. The zoom math is in `src/layout.mjs`; check it with
`node src/layout.test.mjs`.

## End-to-end test

```sh
cmake --build build && cmake --install build && tests/e2e/run.sh
```

Runs the installed dock in a private headless KWin (own D-Bus session, fresh config, so it never
touches your desktop) with two apps, drives a real pointer through KWin's EIS interface
(`build/ei-input`, libei), takes screenshots with Spectacle and checks hover zoom, zoom
tracking, tooltips, leaving, the context menu, clicks, drag-to-reorder, the settings window and auto-hide. Screenshots and logs end up in `build/e2e/`.

## Not (yet) included

Dodge-windows hiding, multi-monitor (shows on the primary screen),
non-bottom edges, window previews, X11.
