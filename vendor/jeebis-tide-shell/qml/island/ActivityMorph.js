// Two strokes and a satellite point share a center at (11.5, 9).
// Interpolate control points so a reversal starts at the actual visible shape.
function mode(row) {
    switch (row?.kind) {
    case "working":
    case "progress":
        return row.value != null && Number.isFinite(Number(row.value)) ? "ring" : "dots"
    case "needs": return "ask"
    case "done": return row.failed ? "failed" : "check"
    case "record":
        switch (row.phase) {
        case "starting": return "dots"
        case "saving": return "saving"
        case "saved": return "check"
        case "error": return "failed"
        default: return "recording"
        }
    default: return ""
    }
}

function stroke(x, y, u = x, v = y) {
    return [x, y, x, y, u, v, u, v]
}

// Each half has two cubics, so a full sweep never needs more than a
// quarter-turn per curve. The other marks can fold back into those paths.
const ringRadius = 8.25
const ringWidth = 2.7
function ringHalf(start, step) {
    const r = ringRadius
    const tangent = 4 / 3 * Math.tan(step / 4) * r
    const path = [11.5 + r * Math.sin(start), 9 - r * Math.cos(start)]
    for (let i = 0; i < 2; i++) {
        const from = start + i * step, to = from + step
        const x = 11.5 + r * Math.sin(to), y = 9 - r * Math.cos(to)
        path.push(path[path.length - 2] + tangent * Math.cos(from),
            path[path.length - 1] + tangent * Math.sin(from),
            x - tangent * Math.cos(to), y - tangent * Math.sin(to), x, y)
    }
    return path
}

function pose(state, value = 0) {
    const head = { left: stroke(4.5, 9), right: stroke(11.5, 9), point: [18.5, 9],
        pen: 4, dot: 2, disc: 0, track: 0, fraction: 0, record: 0, round: 0, rays: 0 }
    switch (state) {
    case "ask":
    case "failed":
        head.disc = 1
        head.dot = 1.14
        head.point = [11.5, 13.75]
        head.pen = 2.05
        if (state === "ask") {
            head.left = [8.7, 6.45, 8.75, 2.7, 14.4, 2.65, 14.4, 6.2]
            head.right = [14.4, 6.2, 14.4, 8.6, 11.5, 8.35, 11.5, 10.35]
        } else {
            head.left = stroke(11.5, 4.3, 11.5, 7.25)
            head.right = stroke(11.5, 7.25, 11.5, 10.2)
        }
        break
    case "ring": {
        head.track = 1
        head.fraction = Math.max(0, Math.min(1, Number(value) / 100))
        // Round caps cover part of the sweep. Keep a visible gap until
        // 100%, even when the missing portion is smaller than one pixel.
        const full = head.fraction === 1
        const turn = 2 * Math.PI
        const sweep = full ? turn : Math.min(head.fraction * turn, turn - 1.5 / ringRadius)
        const cap = full ? 0 : Math.min(Math.asin(ringWidth / (2 * ringRadius)), sweep * 0.49)
        const step = (sweep - 2 * cap) / 4
        head.pen = head.fraction > 0 ? ringWidth : 0
        head.left = ringHalf(cap, step)
        head.right = ringHalf(cap + 2 * step, step)
        head.dot = 0
        head.point = head.right.slice(-2)
        return head
    }
    case "check":
        head.left = stroke(5.7, 9.3, 10, 13.25)
        head.right = stroke(10, 13.25, 17.5, 4.95)
        head.pen = 2.45
        head.point = [17.5, 4.95]
        head.dot = 0
        head.rays = 1
        break
    case "recording":
    case "saving":
        head.left = stroke(6.5, 9)
        head.right = stroke(16.5, 9)
        head.point = [11.5, 9]
        head.pen = head.dot = 0
        head.record = 1
        head.round = state === "recording" ? 5 : 1.2
        break
    }
    // A degenerate second curve keeps the same number of control points
    // when a ring turns into a check, a question, or three separate dots.
    for (const p of [head.left, head.right])
        p.push(p[6], p[7], p[6], p[7], p[6], p[7])
    return head
}

function blend(a, b, t) {
    if (!a || t >= 1) return b
    if (t <= 0) return a
    const mix = (x, y) => x + (y - x) * t
    // Interpolate the sweep itself. Blending distant endpoints would
    // pull the arc through the center on large or reversed updates.
    if (a.track === 1 && b.track === 1)
        return pose("ring", 100 * mix(a.fraction, b.fraction))
    const out = {}
    for (const key of Object.keys(b))
        out[key] = Array.isArray(b[key]) ? b[key].map((v, i) => mix(a[key][i], v)) : mix(a[key], b[key])
    return out
}
