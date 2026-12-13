#!/usr/bin/env bash
# CI: install an Arch Plasma stack, build + install komet, run the e2e test.
# Runs in archlinux:latest with the host's /dev/dri (see .github/workflows/ci.yml).
set -euo pipefail
pacman -Syu --noconfirm --needed git cmake extra-cmake-modules ninja gcc pkgconf \
    qt6-declarative kirigami ksvg kwindowsystem layer-shell-qt libei libkscreen libplasma plasma-workspace \
    kwin spectacle kcalc dolphin imagemagick dbus mesa breeze breeze-icons \
    qqc2-desktop-style plasma-integration noto-fonts >/dev/null
setcap -r /usr/bin/kwin_wayland # its CAP_SYS_NICE can't be granted in a container
cmake -B build -G Ninja -DCMAKE_INSTALL_PREFIX=/usr/local >/dev/null
cmake --build build >/dev/null
cmake --install build >/dev/null
export XDG_RUNTIME_DIR=$(mktemp -d) KOMET=/usr/local/bin/komet
tests/e2e/run.sh
