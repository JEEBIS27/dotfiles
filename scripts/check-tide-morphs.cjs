// Run with node scripts/check-tide-morphs.cjs. The shell uses this geometry
// directly and can receive a new broker snapshot during any transition.
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")
const source = path.join(__dirname, "../vendor/jeebis-tide-shell/qml/island/ActivityMorph.js")
const { mode, pose, blend, ringRadius, ringWidth } = vm.runInNewContext(fs.readFileSync(source, "utf8") + "\n({mode,pose,blend,ringRadius,ringWidth})")

assert.equal(mode(null), "")
assert.equal(mode({ kind: "notification" }), "")
for (const kind of ["working", "progress"]) {
    for (const value of [null, undefined, NaN, Infinity]) assert.equal(mode({kind, value}), "dots")
    for (const value of [0, 9, 25, 100]) assert.equal(mode({kind, value}), "ring")
}
assert.equal(mode({kind:"needs"}), "ask")
assert.equal(mode({kind:"done", failed:true}), "failed")
assert.equal(mode({kind:"done"}), "check")
for (const [phase, expected] of Object.entries({
    starting: "dots", recording: "recording", saving: "saving", saved: "check", error: "failed"
})) {
    assert.equal(mode({kind:"record", phase}), expected)
}
const near = (actual, expected) => assert.ok(Math.abs(actual - expected) < 1e-8, actual + " vs " + expected)
const radius = (x, y) => Math.hypot(x - 11.5, y - 9)
assert.ok(ringRadius + ringWidth / 2 <= 10)
for (const value of [-4, 0, 1, 2, 17, 25, 50, 75, 95, 98, 99, 100, 180]) {
    const ring = pose("ring", value)
    assert.equal(ring.fraction, Math.max(0, Math.min(1, value / 100)))
    assert.equal(ring.track, 1)
    assert.equal(ring.pen, value > 0 ? ringWidth : 0)
    assert.equal(ring.rays, 0)
    near(ring.left[12], ring.right[0])
    near(ring.left[13], ring.right[1])
    for (const half of [ring.left, ring.right]) {
        assert.equal(half.length, 14)
        for (const i of [0, 6, 12]) near(radius(half[i], half[i + 1]), ringRadius)
    }
    const gap = Math.hypot(ring.left[0] - ring.right[12], ring.left[1] - ring.right[13])
    if (value >= 95 && value < 100) assert.ok(gap > ringWidth + 1)
    if (value >= 100) near(gap, 0)
}
// Sweep clockwise, remaining circular through large and interrupted updates.
const half = blend(pose("ring", 0), pose("ring", 100), 0.5)
near(half.left[12], 11.5 + ringRadius)
near(half.left[13], 9)
const reversed = blend(half, pose("ring", 0), 0.5)
near(reversed.fraction, 0.25)
near(radius(reversed.right[12], reversed.right[13]), ringRadius)
const changing = blend(reversed, pose("check"), 0.4)
assert.equal(blend(changing, pose("ring", 72), 0), changing)
const states = ["dots", "ring", "ask", "failed", "check", "recording", "saving"]
for (const before of states) for (const after of states) {
    const a = pose(before, 66)
    const b = pose(after, 34)
    assert.equal(blend(null, b, 0), b)
    assert.equal(blend(a, b, 1), b)
    for (const fraction of [0, 0.06, 0.45, 0.89, 1]) {
        const partial = blend(a, b, fraction)
        assert.equal(blend(partial, a, 0), partial)
        assert.equal(blend(partial, a, 1), a)
        assert.ok(Object.values(partial).flat().every(Number.isFinite))
    }
}
console.log("Tide activity states, measured geometry, save results and interrupted transitions OK")

// A returning task takes its original slot and moving a row reuses its button.
const orderSource = path.join(path.dirname(source), "ActivityOrder.js")
const { retain, reconcile } = vm.runInNewContext(fs.readFileSync(orderSource, "utf8") + "\n({retain,reconcile})")
const rows = []
const model = {
    get count() { return rows.length },
    get(i) { return rows[i] },
    insert(i, item) { rows.splice(i, 0, item) },
    remove(i) { rows.splice(i, 1) },
    move(from, to) { rows.splice(to, 0, rows.splice(from, 1)[0]) }
}
let order = retain([], ["codex", "claude", "gemini"])
reconcile(model, order)
const focused = rows[2]
order = retain(order, ["gemini", "codex", "claude", "antigravity"])
reconcile(model, order.filter(id => id !== "claude"))
assert.deepEqual(rows.map(r => r.activityId), ["codex", "gemini", "antigravity"])
assert.equal(rows[1], focused)
reconcile(model, order)
assert.deepEqual(rows.map(r => r.activityId), ["codex", "claude", "gemini", "antigravity"])
assert.equal(rows[2], focused)
reconcile(model, ["gemini", "codex"])
assert.equal(rows[0], focused)
reconcile(model, [])
assert.equal(rows.length, 0)
console.log("Tide agent order and keyed row reuse OK")
