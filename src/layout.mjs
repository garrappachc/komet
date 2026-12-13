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
// gaps: [[at, w], ...] sorted by at: an unzoomed gap of w px before slot `at` (separators:
// pinned | running, apps | trash). u includes the gaps; the zoom is computed as if they
// weren't there, then the gaps are put back, so the cursor point still stays put.
// gapXs[k] is gap k's left edge.
export function layout(n, u, t, slot, maxZoom, radius, gaps = []) {
    let before = 0, cut = 0;
    for (const [at, w] of gaps) {
        cut += Math.min(Math.max(u - at * slot - before, 0), w);
        before += w;
    }
    u -= cut;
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
    const gapXs = [];
    let g = 0;
    for (let j = 0; j <= n; j++) {
        for (; g < gaps.length && gaps[g][0] <= j; g++) {
            gapXs.push(x);
            x += gaps[g][1];
        }
        if (j < n) {
            xs.push(x);
            x += slot * scales[j];
        }
    }
    for (; g < gaps.length; g++) { // gaps past the end
        gapXs.push(x);
        x += gaps[g][1];
    }
    return { xs, scales, left: -K, width: x + K, gapXs };
}
