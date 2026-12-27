import QtQuick

// Draw both ends of each switch with the same paths. The owner keeps the
// input target fixed and supplies progress tied to the confirmed state.
Canvas {
    id: glyph
    required property string symbol
    required property real amount
    required property real expansion
    required property color ink
    antialiasing: true
    Accessible.ignored: true
    onSymbolChanged: requestPaint()
    onAmountChanged: requestPaint()
    onExpansionChanged: requestPaint()
    onInkChanged: requestPaint()
    onCanvasSizeChanged: requestPaint()
    onVisibleChanged: if (visible) requestPaint()

    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        ctx.clearRect(0, 0, width, height)
        ctx.scale(width / 24, height / 24)
        ctx.fillStyle = ctx.strokeStyle = ink
        ctx.lineWidth = 1.9
        ctx.lineJoin = ctx.lineCap = "round"
        const t = amount
        const e = expansion
        ctx.beginPath()
        switch (symbol) {
        case "silent":
            ctx.moveTo(4, 17)
            ctx.bezierCurveTo(9, 12, 3, 4, 12, 4)
            ctx.bezierCurveTo(21, 4, 15, 12, 20, 17)
            ctx.closePath()
            ctx.moveTo(12, 3.8); ctx.lineTo(12, 2.4)
            ctx.moveTo(10, 20); ctx.quadraticCurveTo(12, 22, 14, 20)
            ctx.stroke()
            if (t > 0) {
                // A cut either side of the stroke keeps the slash legible.
                ctx.beginPath()
                ctx.moveTo(3, 3); ctx.lineTo(3 + 18 * t, 3 + 18 * t)
                ctx.globalCompositeOperation = "destination-out"
                ctx.lineWidth = 4.6
                ctx.stroke()
                ctx.globalCompositeOperation = "source-over"
                ctx.lineWidth = 2
                ctx.stroke()
            }
            break
        case "night":
            // Let the sun's upper right edge curve in to form the moon.
            ctx.translate(12, 12)
            ctx.rotate(-Math.PI / 4)
            const r = 5.2 + 3.7 * t
            const side = 0.48 * t, arc = Math.acos(side)
            const y = r * Math.sin(arc), x = r * side
            const inner = r * (1 - 1.15 * t)
            const control = r * (0.55 - 0.39 * t)
            ctx.moveTo(x, -y)
            ctx.bezierCurveTo(control, -y, inner, -y * 0.55, inner, 0)
            ctx.bezierCurveTo(inner, y * 0.55, control, y, x, y)
            ctx.arc(0, 0, r, arc, 2 * Math.PI - arc)
            ctx.closePath()
            ctx.fill()
            if (t < 1) {
                ctx.globalAlpha = 1 - t
                ctx.beginPath()
                for (let i = 0; i < 8; i++) {
                    ctx.moveTo(8, 0)
                    ctx.lineTo(10.3 - 2.3 * t, 0)
                    ctx.rotate(Math.PI / 4)
                }
                ctx.stroke()
            }
            break
        case "awake":
            ctx.moveTo(3.5, 8); ctx.lineTo(16.5, 8)
            ctx.lineTo(16.5, 12); ctx.quadraticCurveTo(16.5, 18, 10, 18)
            ctx.quadraticCurveTo(3.5, 18, 3.5, 12); ctx.closePath()
            ctx.moveTo(16.5, 9); ctx.bezierCurveTo(23.5, 7, 23, 15, 16.5, 14)
            ctx.moveTo(3, 21); ctx.lineTo(18, 21)
            ctx.stroke()
            ctx.globalAlpha = Math.max(e * 0.55, t)
            ctx.lineWidth = 1.45
            ctx.beginPath()
            for (let i = 0; i < 3; ++i) {
                const x = 6.5 + i * 3.8
                ctx.moveTo(x, 5.4)
                ctx.bezierCurveTo(x + 2, 4, x - 2, 3.5, x, 5 - 3.5 * Math.max(e, t))
            }
            ctx.stroke()
            break
        case "capture":
            ctx.translate(12, 12)
            const edge = 8 + 2 * e
            for (let i = 0; i < 4; ++i) {
                ctx.moveTo(-edge, -edge + 5)
                ctx.arcTo(-edge, -edge, -edge + 4, -edge, 2)
                ctx.lineTo(-edge + 5, -edge)
                ctx.rotate(Math.PI / 2)
            }
            ctx.stroke()
            ctx.beginPath()
            ctx.roundedRect(-5 - e, -3.4 - e, 10 + 2 * e, 6.8 + 2 * e, 1.6, 1.6)
            ctx.fill()
            break
        case "record":
            // The lens retracts while the body becomes the stop square.
            const right = 14.5 + 4.5 * t
            ctx.roundedRect(2.5 + 2.5 * t, 6 - t, 12 + 2 * t, 12 + 2 * t, 2, 2)
            ctx.fill()
            ctx.beginPath()
            ctx.moveTo(right + 1.5 * (1 - t), 9)
            ctx.lineTo(21.5 - 2.5 * t, 6)
            ctx.lineTo(21.5 - 2.5 * t, 18)
            ctx.lineTo(right + 1.5 * (1 - t), 15)
            ctx.closePath()
            ctx.fill()
            break
        case "timer":
            ctx.moveTo(5.6, 3); ctx.lineTo(18.4, 3)
            ctx.moveTo(5.6, 21); ctx.lineTo(18.4, 21)
            for (let dir of [-1, 1]) {
                const edgeX = 12 + dir * 5.5
                const waist = 12 + dir * (1.1 + 7.4 * e)
                ctx.moveTo(edgeX, 3)
                ctx.bezierCurveTo(edgeX, 10, waist, 9, waist, 12)
                ctx.bezierCurveTo(waist, 15, edgeX, 14, edgeX, 21)
            }
            ctx.stroke()
            break
        case "bluetooth":
            const upper = 4 + 1.5 * t
            ctx.moveTo(5.7, 6.8); ctx.lineTo(12 + upper, 16.8)
            ctx.lineTo(12, 21.8); ctx.lineTo(12, 2.2)
            ctx.lineTo(12 + upper, 7.2); ctx.lineTo(5.7, 17.2)
            ctx.stroke()
            break
        case "power":
            const gap = 0.53 + 0.52 * e
            ctx.arc(12, 13, 8.4, -Math.PI / 2 + gap, 3 * Math.PI / 2 - gap)
            ctx.moveTo(12, 2); ctx.lineTo(12, 11)
            ctx.lineWidth = 2.3
            ctx.stroke()
            break
        }
    }
}
