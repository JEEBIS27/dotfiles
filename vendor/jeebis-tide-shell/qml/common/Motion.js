.pragma library

// Milliseconds for transitions. Timers that decide how long to show
// information stay in the user's timing preferences.
const press = 105
const hover = 135
const toggle = 200
const morph = 240
const enter = 265
const exit = 165
const travel = 360
const result = 410
const breathe = 2000

function clamp(t) { return Math.max(0, Math.min(1, t)) }
function mix(a, b, t) { return a + (b - a) * clamp(t) }
function smooth(t) {
    const u = clamp(t)
    return u * u * (3 - 2 * u)
}
