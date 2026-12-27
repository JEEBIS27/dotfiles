import QtQuick

ShaderEffect {
    id: liquid
    required property Item main
    property real satelliteY: main.y + main.height / 2
    required property real satelliteX
    required property real satelliteWidth
    required property real satelliteHeight
    property real separation: 1
    // The dock is round even when a named activity is much wider. Match the
    // resting contours at both ends before switching to the native surfaces.
    readonly property real dockWidth: Math.min(main.width, satelliteHeight, satelliteWidth)
    readonly property real contourWidth: dockWidth + (satelliteWidth - dockWidth) * separation
    required property real stroke
    required property color fillTint
    required property color edgeTint
    readonly property real padding: stroke + 3
    x: Math.min(main.x, satelliteX - contourWidth / 2) - padding
    y: Math.min(main.y, satelliteY - satelliteHeight / 2) - padding
    width: Math.max(main.x + main.width, satelliteX + contourWidth / 2) - x + padding
    height: Math.max(main.y + main.height, satelliteY + satelliteHeight / 2) - y + padding
    readonly property vector2d canvasSize: Qt.vector2d(width, height)
    readonly property vector4d body: Qt.vector4d(main.x + main.width / 2 - x, main.y + main.height / 2 - y, main.width, main.height)
    readonly property vector4d satellite: Qt.vector4d(satelliteX - x, satelliteY - y, contourWidth, satelliteHeight)
    // Native backdrop blur must follow the shader contour, even while the
    // hidden label still takes up its full width in the row.
    readonly property Item satelliteSurface: Item {
        parent: liquid
        x: liquid.satellite.x - width / 2
        y: liquid.satellite.y - height / 2
        width: liquid.contourWidth
        height: liquid.satelliteHeight
    }
    readonly property real bodyRadius: main.radius
    // The shader divides by tension, so retain a subpixel epsilon at rest.
    readonly property real tension: Math.max(0.001, Math.min(main.height, satelliteHeight) * 0.48 * Math.sin(Math.PI * separation))
    fragmentShader: Qt.resolvedUrl("liquid.frag.qsb")
}
