// node src/layout.test.mjs
import assert from "node:assert/strict";
import { layout } from "./layout.mjs";

const slot = 54, n = 8, Z = 1.7, R = 3 * slot;
const close = (a, b) => assert.ok(Math.abs(a - b) < 1e-9, `${a} != ${b}`);

// Not hovered: plain row.
let l = layout(n, 100, 0, slot, Z, R);
l.xs.forEach((x, j) => close(x, j * slot));
close(l.width, n * slot);

// Cursor point stays fixed for any cursor position, so there's no feedback jitter.
for (let u = 0; u <= n * slot; u += 7) {
    l = layout(n, u, 1, slot, Z, R);
    const j = Math.min(Math.floor(u / slot), n - 1);
    close(l.xs[j] + (u - j * slot) / slot * slot * l.scales[j], u);
}

// Cursor on a slot centre: that slot gets the full zoom, the row grows symmetrically.
l = layout(n, 3.5 * slot, 1, slot, Z, R);
close(l.scales[3], Z);
close(l.scales[2], l.scales[4]);
assert.ok(l.left < 0 && l.left + l.width > n * slot);

// Continuous in u (no jumps when crossing slot boundaries).
for (let u = 1; u < n * slot; u += 0.5) {
    const a = layout(n, u - 0.01, 1, slot, Z, R), b = layout(n, u, 1, slot, Z, R);
    assert.ok(Math.abs(a.left - b.left) < 0.1 && Math.abs(a.width - b.width) < 0.1);
}
// A gap before slot 3: same zoom as without it, slots past it shifted by the gap, and the
// cursor point still fixed (also inside the gap).
const G = 30;
for (let u = 0; u <= n * slot + G; u += 5) {
    l = layout(n, u, 1, slot, Z, R, [[3, G]]);
    const v = u - Math.min(Math.max(u - 3 * slot, 0), G), plain = layout(n, v, 1, slot, Z, R);
    plain.xs.forEach((x, j) => close(l.xs[j], x + (j >= 3 ? G : 0)));
    close(l.width, plain.width + G);
    close(l.gapXs[0], plain.xs[3]);
    if (u > 3 * slot + G) {
        const j = Math.min(Math.floor(v / slot), n - 1);
        close(l.xs[j] + (v - j * slot) * l.scales[j], u);
    }
}
// Two gaps (pinned | running, apps | trash at the end): the cursor point stays fixed
// everywhere outside the gaps, and each gap sits right after its slot.
const gaps = [[3, G], [n, 20]];
for (let u = 0; u <= n * slot + G + 20; u += 3) {
    l = layout(n, u, 1, slot, Z, R, gaps);
    const v = u - Math.min(Math.max(u - 3 * slot, 0), G) - Math.min(Math.max(u - n * slot - G, 0), 20);
    const j = Math.floor(v / slot);
    const inGap = (u >= 3 * slot && u <= 3 * slot + G) || u >= n * slot + G;
    if (!inGap && j < n) {
        close(l.xs[j] + (v - j * slot) * l.scales[j], u);
    }
    close(l.gapXs[0] + G, l.xs[3]);
    close(l.gapXs[1], l.xs[n - 1] + slot * l.scales[n - 1]);
}
console.log("ok");
