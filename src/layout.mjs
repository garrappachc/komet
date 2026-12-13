// Parabolic dock magnification. Pure function, shared by Main.qml and layout.test.mjs.
//
// u: cursor x in *unzoomed* coordinates (0 = left edge of the first slot). Using the
// unzoomed frame is what keeps it jitter-free: the input never depends on the output.
// t: hover progress 0..1 (animated in/out).
//
// Each slot j grows by ext[j]. The row is shifted left by K, the part of the growth that
// lies left of the cursor, so the point under the cursor stays put and the row grows
// towards both sides in proportion (like macOS).
//
// gapAt/gapW: an unzoomed gap of gapW px before slot gapAt (the pinned | running separator).
// u includes the gap; the zoom is computed as if it weren't there, then the gap is put back,
// so the cursor point still stays put. gapX is the gap's left edge.
export function layout(n, u, t, slot, maxZoom, radius, gapAt = n, gapW = 0) {
    u -= Math.min(Math.max(u - gapAt * slot, 0), gapW);
    const scales = [], xs = [];
    let K = 0, E = 0;
    for (let j = 0; j < n; j++) {
        const d = Math.abs(u - (j + 0.5) * slot);
        const f = d < radius ? (1 + Math.cos(Math.PI * d / radius)) / 2 : 0;
        const s = 1 + (maxZoom - 1) * f * t;
        const e = slot * (s - 1);
        scales.push(s);
        K += e * Math.min(Math.max((u - j * slot) / slot, 0), 1);
        E += e;
    }
    let x = -K;
    let gapX = x;
    for (let j = 0; j < n; j++) {
        if (j === gapAt) {
            gapX = x;
            x += gapW;
        }
        xs.push(x);
        x += slot * scales[j];
    }
    if (gapAt >= n) {
        gapX = x;
        x += gapW;
    }
    return { xs, scales, left: -K, width: x + K, gapX };
}
