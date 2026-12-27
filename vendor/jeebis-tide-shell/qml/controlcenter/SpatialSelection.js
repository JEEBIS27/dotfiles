// Zero delegates the arrow to focus navigation. Ctrl always navigates.
// Screen y increases downwards, while a vertical meter fills upwards.
function sliderStep(slider, horizontal, direction, fine, moveOnly) {
    if (moveOnly) return 0
    if (slider === "profile") return horizontal ? direction : 0
    if (horizontal || (slider !== "volume" && slider !== "brightness")) return 0
    return -direction * (fine ? 0.01 : 0.05)
}

// Project into the direction of travel. For vertical moves, the cross
// coordinate is the column we entered from. Keep it through wide buttons
// so reversing course over a media or output row returns to the same tile.
function next(rects, current, horizontal, direction, previous) {
    const start = horizontal ? "x" : "y"
    const size = horizontal ? "width" : "height"
    const cross = horizontal ? "y" : "x"
    const span = horizontal ? "height" : "width"
    const source = rects[current]
    const lane = previous && previous.horizontal === horizontal && previous.index === current
        ? previous.lane : source[cross] + source[span] / 2
    let index = current
    let best = Infinity
    for (let i = 0; i < rects.length; ++i) {
        const rect = rects[i]
        const gap = direction > 0 ? rect[start] - source[start] - source[size]
            : source[start] - rect[start] - rect[size]
        if (i === current || gap < -0.5) continue
        const low = rect[cross], high = low + rect[span]
        // Left/right stay in the same row, including a tall slider spanning
        // several rows. Up/down may need to reach an offset header control.
        if (horizontal && (high <= source[cross] || low >= source[cross] + source[span])) continue
        const miss = Math.max(0, low - lane, lane - high)
        const score = gap + 2 * miss
        if (score < best) {
            best = score
            index = i
        }
    }
    return { index, horizontal, lane }
}
