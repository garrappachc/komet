#!/usr/bin/env bash
# Screenshots for the README gallery, from the installed dock in a private nested KWin
# (like tests/e2e/run.sh): Plasma's "Next" wallpaper, a throwaway home (no personal files
# in the shots), a few pinned and running apps. Real KWin, so blur and shadows are real.
#
# Usage: docs/gallery.sh [light|dark]     (after: cmake --build build && cmake --install build)
# Writes docs/gallery/<scene>-<theme>.png
set -Eeuo pipefail # -E: the ERR trap below also reports failures inside functions

if [[ -z "${KOMET_GALLERY_INNER:-}" ]]; then
    # A throwaway home for everything: this script, the session bus and whatever the bus
    # starts (kactivitymanagerd, portals, D-Bus-activated apps). Separate statements: in one
    # `export`, $HOME would still expand to the real home.
    export KOMET=${KOMET:-$HOME/.local/bin/komet}
    export LANG=en_US.UTF-8 LANGUAGE=en_US:en LC_ALL=en_US.UTF-8 # app names in English
    # Read-only lookups (komet's icon from a ~/.local install) still see the real data dir.
    export XDG_DATA_DIRS=${XDG_DATA_DIRS:-/usr/local/share:/usr/share}:$HOME/.local/share
    export HOME=$(mktemp -d)
    export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share XDG_STATE_HOME=$HOME/.local/state XDG_CACHE_HOME=$HOME/.cache
    exec 9>&1
    exec env KOMET_GALLERY_INNER=1 dbus-run-session -- "$0" "$@" >/dev/null 2>&1
fi
exec >&9 9>&-
mkdir -p "$(dirname "$0")/../build"
exec 2>"$(dirname "$0")/../build/gallery.log" # errors; stdout is the summary
trap 'echo "failed at line $LINENO: $BASH_COMMAND" >&2' ERR

theme=${1:-light}
root=$(cd "$(dirname "$0")/.." && pwd)
out=$root/docs/gallery
ei=$root/build/ei-input
komet=$KOMET
W=1920 H=1080
mkdir -p "$out"

[[ $HOME == /tmp/* && $XDG_CONFIG_HOME == /tmp/* && $XDG_DATA_HOME == /tmp/* ]] || { echo "refusing: not in a throwaway home" >&2; exit 1; }
mkdir -p "$XDG_CONFIG_HOME/komet"
# Pinned: six apps (two of them running); kcalc runs unpinned, after the separator.
cat >"$XDG_CONFIG_HOME/komet/komet.conf" <<EOF
[General]
launchers=applications:firefox.desktop, applications:org.kde.dolphin.desktop, applications:org.kde.konsole.desktop, applications:org.kde.kate.desktop, applications:systemsettings.desktop, applications:org.kde.elisa.desktop
EOF
wallpaper=/usr/share/wallpapers/Next/contents/images/5120x2880.png
# Applying a colour scheme means writing its colours into kdeglobals, as Plasma does.
scheme=BreezeLight
if [[ $theme == dark ]]; then
    scheme=BreezeDark
    wallpaper=/usr/share/wallpapers/Next/contents/images_dark/5120x2880.png
fi
{ cat "/usr/share/color-schemes/$scheme.colors"; printf '\n[General]\nColorScheme=%s\n' "$scheme"; } >"$XDG_CONFIG_HOME/kdeglobals"
printf '[Theme]\nname=breeze-%s\n' "$theme" >"$XDG_CONFIG_HOME/plasmarc"

export QT_FORCE_STDERR_LOGGING=1
unset DISPLAY
sock=komet-gallery-$$
log=$root/build/gallery; rm -rf "$log"; mkdir -p "$log" # logs and full-size frames, kept
kwin_wayland --virtual --socket "$sock" --width $W --height $H >"$log/kwin.log" 2>&1 &
cleanup() {
    set +e # a failed kill (a job that already exited) must not end the cleanup early
    kill ${EI_PID:-} $(jobs -p) 2>/dev/null; wait 2>/dev/null
    # Bus-activated services (kactivitymanagerd, ksecretd, portals) outlive dbus-run-session,
    # and dying apps can activate more, so sweep until a pass finds nothing on our bus.
    local p left
    for _ in $(seq 20); do
        left=0
        for p in /proc/[0-9]*; do
            [[ ${p#/proc/} == $$ ]] && continue
            grep -qzx "DBUS_SESSION_BUS_ADDRESS=$DBUS_SESSION_BUS_ADDRESS" "$p/environ" 2>/dev/null && kill "${p#/proc/}" 2>/dev/null && left=1
        done
        (( left )) || break
        sleep 0.3
    done
    rm -rf "$HOME" # last, so a late service can't recreate it
}
trap cleanup EXIT
for _ in $(seq 100); do [[ -S $XDG_RUNTIME_DIR/$sock ]] && break; sleep 0.1; done
export WAYLAND_DISPLAY=$sock

# The wallpaper: a background layer surface, so it's no task and sits under everything.
cat >"$log/wallpaper.qml" <<EOF
import QtQuick
import org.kde.layershell as LayerShell
Window {
    LayerShell.Window.layer: LayerShell.Window.LayerBackground
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.scope: "desktop"
    visible: true
    Image { anchors.fill: parent; source: "file://$wallpaper"; fillMode: Image.PreserveAspectCrop; sourceSize.width: $W }
}
EOF
/usr/lib/qt6/bin/qml "$log/wallpaper.qml" >/dev/null 2>&1 &
for app in dolphin konsole kcalc; do "$app" >/dev/null 2>&1 & done
sleep 1; dolphin --new-window /usr/share/wallpapers >/dev/null 2>&1 & # a second window, for the previews
"$komet" >"$log/komet.log" 2>&1 &
sleep 5

# Minimise the app windows: the dock is the subject. (A KWin script runs once: load anew.)
printf 'workspace.windowList().forEach(w => { if (w.normalWindow) w.minimized = true; });\n' >"$log/minimize.js"
minimize() {
    local id; id=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$log/minimize.js" "min$RANDOM")
    qdbus6 org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script.run >/dev/null
    sleep 1
}
minimize

# Row: 6 pinned | kcalc | trash, 60 px slots, half-slot separators, centred.
slot=60 y=$((H - 8 - 32))
icon() { local i=$1; echo $((W / 2 - (8 * slot + 2 * slot / 2) / 2 + slot / 2 + i * slot + (i >= 6 ? slot / 2 : 0) + (i >= 7 ? slot / 2 : 0))); }
grab() { spectacle -b -n -f -o "$1" >/dev/null 2>&1 || spectacle -b -n -f -o "$1" >/dev/null 2>&1; }
shot() { # name crop
    grab "$log/$1.png"
    magick "$log/$1.png" -crop "$2" +repage "$out/$1-$theme.png"
}
dock=1200x340+$((W / 2 - 600))+$((H - 340)) # the dock and some wallpaper above it

coproc EI { exec "$ei"; }
read -r -t 10 -u "${EI[0]}" reply
input() { echo "$*" >&"${EI[1]}"; read -r -t 10 -u "${EI[0]}" reply; sleep 0.6; }

input move 200 200;                     shot rest "$dock"
input move $(( $(icon 3) - 10 )) $y;    shot zoom "$dock"   # on Kate, slightly left of centre
input move "$(icon 1)" $y; sleep 1.2;   shot previews "$dock" # rest on Dolphin (running)
input move "$(icon 1)" $y click right;  shot menu "$dock"
input move 200 200 click left
input move "$(icon 5)" $y click left    # launch Elisa (pinned, not running)
echo "move 200 200" >&"${EI[1]}"; read -r -t 10 -u "${EI[0]}" reply
# Keep the frame where Elisa's icon is highest: the one differing most from the rest shot.
column=80x150+$(( $(icon 5) - 40 ))+$((H - 158))
best=0
for i in 1 2 3 4 5 6; do
    grab "$log/b$i.png"
    d=$( (magick compare -metric AE "$log/rest.png[$column]" "$log/b$i.png[$column]" null: 2>&1 || true) | cut -d' ' -f1 | cut -d. -f1) # exits 1 when they differ
    if (( d > best )); then best=$d; magick "$log/b$i.png" -crop "$dock" +repage "$out/bounce-$theme.png"; fi
done
pgrep -x elisa >/dev/null && echo "elisa started; best bounce frame differs by $best px" || echo "elisa did not start"
sleep 3
minimize # Elisa too

# Demo clip: sweep along the dock, then launch System Settings (pinned, not running; slow
# enough to start that it bounces a few times). New windows are minimised as they appear,
# so the app doesn't cover the clip.
printf 'workspace.windowAdded.connect(w => { if (w.normalWindow) w.minimized = true; });\n' >"$log/autominimize.js"
id=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$log/autominimize.js" autominimize)
qdbus6 org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script.run >/dev/null
input move 200 200
area=(840 200 $((W / 2 - 420)) $((H - 200))) # w h x y
timeout 60 python3 "$root/docs/capture.py" "${area[2]}" "${area[3]}" "${area[0]}" "${area[1]}" 7.5 "$log/demo" >"$log/capture.log" 2>&1 &
capture=$!
sleep 0.5
sweep="move $(( $(icon 0) - 60 )) $((H - 1))"
for ((px = $(icon 0) - 60; px <= $(icon 7) + 40; px += 10)); do sweep+=" move $px $y sleep 20"; done
for ((px = $(icon 7) + 40; px >= $(icon 4); px -= 10)); do sweep+=" move $px $y sleep 20"; done
input $sweep sleep 300 click left sleep 150 move $(icon 4) $((H - 300))
wait $capture
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript autominimize >/dev/null
ffmpeg -v error -y -f concat -i "$log/demo/frames.txt" -vf "fps=30,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4" "$out/demo-$theme.gif"
ffmpeg -v error -y -f concat -i "$log/demo/frames.txt" -vf "fps=30,format=yuv420p" -c:v libx264 -crf 18 -movflags +faststart "$out/demo-$theme.mp4"
echo "demo: $(cat "$log/capture.log")"

input move "$(icon 0)" $y click right; input move $(( $(icon 0) + 40 )) $((y - 85)) click left
sleep 1.5;                              shot settings "760x560+580+260"


echo "gallery ($theme): $out"
