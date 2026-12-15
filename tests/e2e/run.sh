#!/usr/bin/env bash
# End-to-end run of the installed dock in a private, headless KWin with its own D-Bus
# session and a fresh config: real compositor, real input (libei), real screenshots.
# Nothing touches the running desktop.
#
# Usage: tests/e2e/run.sh [outdir]       (after: cmake --build build && cmake --install build)
# Env:   KOMET=path/to/komet  KOMET_E2E_APPS="kcalc dolphin"
set -euo pipefail

if [[ -z "${KOMET_E2E_INNER:-}" ]]; then
    # A throwaway home for everything: this script, the session bus and whatever the bus
    # starts (kactivitymanagerd, portals, D-Bus-activated apps). Separate statements: in one
    # `export`, $HOME would still expand to the real home.
    export KOMET=${KOMET:-$HOME/.local/bin/komet}
    export HOME=$(mktemp -d)
    export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share XDG_STATE_HOME=$HOME/.local/state XDG_CACHE_HOME=$HOME/.cache
    # Results go to fd 9; the bus and the services it starts get /dev/null, so they can't
    # hold a pipe (e.g. `run.sh | tail`) open.
    exec 9>&1
    exec env KOMET_E2E_INNER=1 dbus-run-session -- "$0" "$@" >/dev/null 2>&1
fi

exec >&9 9>&-
root=$(cd "$(dirname "$0")/../.." && pwd)
out=$(realpath -m "${1:-$root/build/e2e}")
ei=$root/build/ei-input
komet=$KOMET
apps=(${KOMET_E2E_APPS:-kcalc dolphin})
W=1920 H=1080
mkdir -p "$out" && rm -f "$out"/*.png "$out"/*.log
exec 2>"$out/session.log" # dbus/portal chatter; our results go to stdout

[[ $HOME == /tmp/* && $XDG_CONFIG_HOME == /tmp/* && $XDG_DATA_HOME == /tmp/* ]] || { echo "refusing: not in a throwaway home" >&2; exit 1; }
mkdir -p "$XDG_CONFIG_HOME" # empty: no pins, default theme, deterministic
export QT_FORCE_STDERR_LOGGING=1
unset DISPLAY
sock=komet-e2e-$$
kwin_wayland --virtual --output-count 2 --socket "$sock" --width $W --height $H >"$out/kwin.log" 2>&1 &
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

for app in "${apps[@]}"; do "$app" >/dev/null 2>&1 & done
"$komet" >"$out/komet.log" 2>&1 &
komet_pid=$!
sleep 4

# Dock geometry, mirrors the constants at the top of src/Main.qml.
n=${#apps[@]} slot=60 # iconSize 48 + spacing 12
y=$((H - 8 - 32))
# The row is n apps, then a half-slot separator and the trash, centred.
icon() { echo $((W / 2 - ((n + 1) * slot + slot / 2) / 2 + slot / 2 + $1 * slot)); }

shot() {
    # ponytail: spectacle now and then drops the capture (KWin logs "broken pipe"); retry.
    for _ in 1 2 3; do spectacle -b -n -f -o "$out/$1.png" >/dev/null 2>&1 && [[ -s $out/$1.png ]] && break; done
    magick "$out/$1.png" -crop 900x220+$((W / 2 - 450))+$((H - 220)) +repage -background black -alpha remove "$out/$1-dock.png"
    magick "$out/$1.png" -crop 900x220+$((W + W / 2 - 450))+$((H - 220)) +repage -background black -alpha remove "$out/$1-dock2.png" # second screen, to the right
}

# One input process for the whole run (see ei-input.cpp for why).
# Lockstep: wait for "ready", then for "done" after each command, so a slow device setup
# can't queue commands up and fire them after the screenshots were taken.
coproc EI { exec "$ei"; }
read -r -t 10 -u "${EI[0]}" reply && [[ $reply == ready ]] || { echo "FAIL ei-input not ready"; exit 1; }
input() { echo "$*" >&"${EI[1]}"; read -r -t 10 -u "${EI[0]}" reply; sleep 0.5; }
shot 1-rest
input move "$(icon 0)" $y;            shot 2-hover-first
input move "$(icon $((n - 1)))" $y;   shot 3-hover-last
sleep 1;                              shot 3-tooltip
input move 200 200;                   shot 4-left
input move "$(icon 0)" $y click right; shot 5-menu
input move 200 200 click left;        shot 6-menu-closed
input move "$(icon 0)" $y click left; shot 7-click-first
input move 200 200;                   shot 8-left-after-click
input move "$(icon 0)" $y; input press left # hover first, like a hand would
input move $(( $(icon 0) + 15 )) $y; input move "$(icon 1)" $y
input release left; input move 200 200; shot 9-dragged
# A second window turns the (now second) icon into a group; clicking it must activate it.
"${apps[0]}" >/dev/null 2>&1 & sleep 2
input move "$(icon 0)" $y click left; input move 200 200; shot 9-other-active
input move "$(icon 1)" $y click left; input move 200 200; shot 9-group-active
# Pin the first icon ("Pin to Dock" is the 2nd item of the menu above the click): a
# separator now splits it from the running-only app, pushing that one right.
input move "$(icon 0)" $y click right; input move $(( $(icon 0) + 10 )) $((y - 150)) click left
input move 200 200; sleep 1;          shot 9-pinned # the other dock picks the pin up from komet.conf
# "Configure Dock…" is the last menu item; the menu flips up, so it sits just above the click.
input move "$(icon 0)" $y click right; input move $(( $(icon 0) + 40 )) $((y - 85)) click left
sleep 1;                              shot 10-settings
input move 980 411 scroll up; sleep 1; shot 11-icon-size-up # over the "Icon size" field; any SpinBox style
# Auto-hide through the config file plus a reload (which re-reads it): no clicks on a
# settings window whose layout depends on fonts. (The reload closes that window.)
ui=$XDG_CONFIG_HOME/komet/ui
autohide() {
    local conf=$XDG_CONFIG_HOME/komet/komet.conf
    grep -q '^\[General\]' "$conf" 2>/dev/null || printf '[General]\n' >>"$conf"
    sed -i '/^autoHide=/d; s/^\[General\]$/[General]\nautoHide='"$1"'/' "$conf"
    touch "$ui/Main.qml"; sleep 2
}
input move 200 200; autohide true;    shot 12-hidden
input move $((W / 2)) $((H - 1));     shot 13-revealed # pushed against the bottom edge
input move 200 200; autohide false;   shot 14-before-edit

# The agent loop: edit ui/, the dock reloads; a broken edit keeps the last good UI running.
sed -i 's/readonly property int padding: 8/readonly property int padding: 20/' "$ui/Main.qml"
sleep 2;                              shot 15-reloaded
cp "$ui/Main.qml" "$out/Main.qml.good"; echo '}' >>"$ui/Main.qml"
sleep 2;                              shot 16-broken
[[ -s $XDG_CONFIG_HOME/komet/ui.error ]] && broken_reported=1 || broken_reported=0
"$komet" --check "$ui" >/dev/null 2>&1 && check_broken=0 || check_broken=1
cp "$out/Main.qml.good" "$ui/Main.qml"; sleep 2
[[ -e $XDG_CONFIG_HOME/komet/ui.error ]] && error_cleared=0 || error_cleared=1
"$komet" --check "$ui" >/dev/null 2>&1 && check_good=1 || check_good=0
"$komet" --shot "$out/17-self.png" >/dev/null 2>&1 || true

# Expected after the drag: the rest image with the first two icon slots swapped.
x0=$(( $(icon 0) - slot / 2 - (W / 2 - 450) )) x1=$((x0 + slot))
magick "$out/1-rest-dock.png" \
    \( -clone 0 -crop ${slot}x220+$x0+0 +repage \) \( -clone 0 -crop ${slot}x220+$x1+0 +repage \) \
    \( -clone 0 -clone 2 -geometry +$x0+0 -composite -clone 1 -geometry +$x1+0 -composite \) \
    -delete 0-2 "$out/1-rest-swapped-dock.png"

# Checks. Pixel diffs compare only the bar strip at the bottom edge (no windows there).
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
diffpx() {
    local crop="[900x80+0+140]" # bottom 80 rows of the *-dock.png crops
    magick compare -metric AE "$out/$1-dock.png$crop" "$out/$2-dock.png$crop" null: 2>&1 | cut -d' ' -f1 | cut -d. -f1
}
check "komet still running"             "kill -0 $komet_pid"
check "no QML/JS errors in komet.log"   "! grep -qE 'qrc:|TypeError|ReferenceError|Unable to assign' '$out/komet.log'"
check "hover zooms"                     "(( \$(diffpx 1-rest 2-hover-first) > 500 ))"
check "zoom follows the pointer"        "(( \$(diffpx 2-hover-first 3-hover-last) > 500 ))"
toppx() { magick compare -metric AE "$out/$1-dock.png[900x110+0+0]" "$out/$2-dock.png[900x110+0+0]" null: 2>&1 | cut -d' ' -f1 | cut -d. -f1; }
above() { # pixels differing above the dock, where the window previews open
    magick compare -metric AE "$out/$1.png[900x200+$((W / 2 - 450))+$((H - 420))]" "$out/$2.png[900x200+$((W / 2 - 450))+$((H - 420))]" null: 2>&1 | cut -d' ' -f1 | cut -d. -f1
}
check "window previews open on a running app" "(( \$(above 1-rest 3-tooltip) > 500 && \$(above 1-rest 4-left) < 100 ))" # 0 without previews
check "tooltip shows above the icon"    "(( \$(toppx 1-rest 3-tooltip) > 200 && \$(toppx 1-rest 4-left) < 100 ))"
check "leaving restores rest"           "(( \$(diffpx 1-rest 4-left) < 100 ))"
check "menu closes and dock rests"      "(( \$(diffpx 1-rest 6-menu-closed) < 100 ))"
check "leaving after a click restores"  "(( \$(diffpx 1-rest 8-left-after-click) < 100 ))"
check "drag reorders, mirrors rest"     "(( \$(diffpx 9-dragged 1-rest) > 500 && \$(diffpx 9-dragged 1-rest-swapped) < 100 ))"
check "clicking a group raises it"      "(( \$(magick compare -metric AE '$out/9-other-active.png' '$out/9-group-active.png' null: 2>&1 | cut -d' ' -f1 | cut -d. -f1) > 10000 ))"
twin() { magick compare -metric AE "$out/$1-dock.png[900x80+0+140]" "$out/$1-dock2.png[900x80+0+140]" null: 2>&1 | cut -d' ' -f1 | cut -d. -f1; }
check "a dock on the second screen too"  "(( \$(twin 1-rest) < 100 ))"
check "pins and settings reach it"       "(( \$(twin 9-pinned) < 100 && \$(twin 11-icon-size-up) < 100 ))"
check "pinning adds a separator"        "(( \$(diffpx 9-group-active 9-pinned) > 500 ))"
check "settings window opens"           "(( \$(magick compare -metric AE '$out/9-dragged.png' '$out/10-settings.png' null: 2>&1 | cut -d' ' -f1 | cut -d. -f1) > 10000 ))"
check "icon size applies live"          "(( \$(diffpx 10-settings 11-icon-size-up) > 500 ))"
check "auto-hide slides the dock away"   "(( \$(diffpx 11-icon-size-up 12-hidden) > 500 && \$(diffpx 12-hidden 13-revealed) > 500 ))"
check "screen edge reveals it"          "(( \$(diffpx 11-icon-size-up 13-revealed) > 500 ))"
check "editing ui/ reloads the dock"     "(( \$(diffpx 14-before-edit 15-reloaded) > 500 ))"
check "broken edit: last good UI stays"  "(( broken_reported && \$(diffpx 15-reloaded 16-broken) < 100 ))"
check "fixing it clears ui.error"        "(( error_cleared ))"
check "--check fails broken, passes good" "(( check_broken && check_good ))"
check "--shot saves the dock"            "[[ \$(magick '$out/17-self.png' -alpha extract -format '%[fx:mean>0.001]' info: 2>/dev/null) == 1 ]]"
echo "screenshots + logs: $out"
exit $fail
