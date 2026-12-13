#!/usr/bin/env python3
# Records an area of the current KWin's screen as PNG frames, through KWin's screenshot
# D-Bus interface (much faster than one spectacle process per frame). For docs/gallery.sh.
# Usage: capture.py X Y W H SECONDS OUTDIR   -> OUTDIR/0000.png ... and OUTDIR/frames.txt
# (an ffmpeg concat list with each frame's real duration)
import os
import sys
import threading
import time

from gi.repository import Gio, GLib
from PIL import Image

x, y, w, h = map(int, sys.argv[1:5])
seconds, out = float(sys.argv[5]), sys.argv[6]
os.makedirs(out, exist_ok=True)
bus = Gio.bus_get_sync(Gio.BusType.SESSION)

frames, start = [], time.monotonic()
while time.monotonic() - start < seconds:
    time.sleep(max(0.0, start + len(frames) / 30 - time.monotonic()))  # 30 fps is plenty
    read, write = os.pipe()
    fds = Gio.UnixFDList.new()
    index = fds.append(write)
    os.close(write)
    # KWin may fill the pipe before it replies, and a frame is bigger than a pipe's buffer:
    # read it while the call runs, or both sides wait forever.
    chunks = []
    reader = threading.Thread(target=lambda: chunks.append(os.fdopen(read, "rb").read()))
    reader.start()
    reply, _ = bus.call_with_unix_fd_list_sync(
        "org.kde.KWin", "/org/kde/KWin/ScreenShot2", "org.kde.KWin.ScreenShot2", "CaptureArea",
        GLib.Variant("(iiuua{sv}h)", (x, y, w, h, {}, index)), GLib.VariantType("(a{sv})"),
        Gio.DBusCallFlags.NONE, 5000, fds, None)
    for fd in fds.steal_fds():  # close our copy of the write end, so the reader sees EOF
        os.close(fd)
    reader.join()
    frames.append((time.monotonic() - start, reply.unpack()[0], chunks[0]))

# Decode after recording, so capturing stays fast.
with open(os.path.join(out, "frames.txt"), "w") as concat:
    for i, (t, meta, data) in enumerate(frames):
        size = (meta["width"], meta["height"])
        # QImage format: 4-6 are ARGB32 (BGRA bytes), 16-18 RGBX/RGBA8888 (RGBA bytes).
        order = "BGRA" if meta["format"] in (4, 5, 6) else "RGBA"
        image = Image.frombuffer("RGBA", size, data, "raw", order, meta["stride"], 1)
        name = f"{i:04d}.png"
        image.convert("RGB").save(os.path.join(out, name))
        next_t = frames[i + 1][0] if i + 1 < len(frames) else t + 0.04
        concat.write(f"file '{name}'\nduration {next_t - t:.4f}\n")
print(f"{len(frames)} frames in {frames[-1][0]:.1f} s")
