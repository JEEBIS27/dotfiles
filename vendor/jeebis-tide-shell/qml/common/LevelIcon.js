.pragma library

// Share the same 24-unit drawing between the small OSD and both sides of
// the meter's clip. Leave the caller's transform and clipping path intact.
function draw(ctx, x, y, size, kind, value, ink, slash) {
    if (size <= 0) return
    const level = Math.max(0, Math.min(1, value))
    ctx.save()
    ctx.translate(x, y)
    ctx.scale(size / 24, size / 24)
    ctx.fillStyle = ctx.strokeStyle = ink
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    if (kind === "brightness")
        sun(ctx, level, slash ?? 0)
    else
        note(ctx, level, slash ?? (kind === "mute" || level === 0 ? 1 : 0))
    ctx.restore()
}

function sun(ctx, level, slash) {
    const size = Math.max(level, slash)
    const core = 3.5 + size * 1.35
    const reach = 6.5 + size * 4.4
    ctx.beginPath()
    ctx.arc(0, 0, core, 0, 2 * Math.PI)
    ctx.fill()
    ctx.lineWidth = 1.75
    ctx.beginPath()
    for (let i = 0; i < 8; ++i) {
        const angle = i * Math.PI / 4
        const x = Math.cos(angle), y = Math.sin(angle)
        ctx.moveTo((core + 2.6) * x, (core + 2.6) * y)
        ctx.lineTo(reach * x, reach * y)
    }
    ctx.stroke()
    if (slash <= 0) return
    // Cut a narrow gap around the stroke so it stays distinct across the sun.
    ctx.beginPath()
    ctx.moveTo(-8, -8)
    ctx.lineTo(-8 + 16 * slash, -8 + 16 * slash)
    ctx.globalCompositeOperation = "destination-out"
    ctx.lineWidth = 4.5
    ctx.stroke()
    ctx.globalCompositeOperation = "source-over"
    ctx.lineWidth = 1.9
    ctx.stroke()
}

function note(ctx, level, silence) {
    // Ease the note to the left just enough for the growing sound waves.
    const t = Math.max(0, Math.min(1, (level - 0.28) / 0.17))
    const spread = t * t * (3 - 2 * t) * (1 - silence)
    ctx.translate(0.65 - 3.45 * spread, 0)
    ctx.beginPath()
    ctx.arc(-3.5, 4.25, 3.65, 0, 2 * Math.PI)
    ctx.fill()
    ctx.lineWidth = 1.55
    ctx.beginPath()
    ctx.moveTo(-0.6, 4.25)
    ctx.lineTo(-0.6, -7.15)
    ctx.bezierCurveTo(4.6, -7, 7.5, -1.65, 5.15, 3.3)
    ctx.stroke()
    if (silence > 0) {
        ctx.lineWidth = 1.9
        ctx.beginPath()
        ctx.moveTo(-8.25, -7.75)
        ctx.lineTo(-8.25 + 15.25 * silence, -7.75 + 15.25 * silence)
        ctx.stroke()
    }
    if (spread <= 0) return
    const angle = 0.38 + 0.28 * level
    ctx.globalAlpha = spread * (0.38 + 0.62 * level)
    ctx.beginPath()
    ctx.arc(0, 0, 9, -angle, angle)
    ctx.stroke()
    if (level > 0.38) {
        ctx.globalAlpha = (1 - silence) * Math.min(1, (level - 0.38) / 0.2) * (0.24 + 0.53 * level)
        ctx.beginPath()
        ctx.arc(0, 0, 13.2, -angle, angle)
        ctx.stroke()
    }
}
