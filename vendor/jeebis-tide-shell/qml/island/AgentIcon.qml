pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import IslandBackend

// Small palette-aware silhouettes. CLI agents often share a terminal icon.
Item {
    id: icon
    required property string agent
    implicitWidth: 21
    implicitHeight: 21
    visible: !!agent
    Accessible.ignored: true

    Shape {
        anchors.centerIn: parent
        width: 24; height: 24
        scale: Math.min(icon.width, icon.height) / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillRule: ShapePath.OddEvenFill
            fillGradient: LinearGradient {
                x1: 5; y1: 2; x2: 18; y2: 22
                GradientStop {
                    position: 0
                    color: icon.agent === "claude" ? StyleTokens.spectrum[1]
                         : icon.agent === "antigravity" ? StyleTokens.spectrum[0]
                         : icon.agent === "gemini" ? StyleTokens.spectrum[5] : StyleTokens.textPrimary
                }
                GradientStop {
                    position: 1
                    color: icon.agent === "claude" ? StyleTokens.spectrum[0]
                         : icon.agent === "antigravity" ? StyleTokens.spectrum[4]
                         : icon.agent === "gemini" ? StyleTokens.spectrum[3] : StyleTokens.textPrimary
                }
            }
            PathSvg {
                path: {
                    switch (icon.agent) {
                    case "codex": // Cloud with a cut-out shell prompt
                        return "M6 21C-1 21 -2 11 4 9C5 0 18 0 20 9C26 11 25 21 18 21Z"
                            + " M5 10L6.5 8.5L11 13L6.5 17.5L5 16L8 13Z M12 15H18V17H12Z"
                    case "claude":
                        return "M11 0H13L13.4 7L17 1L19 2L16 9L22 5L23 7L17 11L24 11.5V13.5L17 14"
                            + "L23 18L22 20L15 16L18 22L16 23L13 17L12 24H10L10 17L6 23L4 22L8 15"
                            + "L2 19L1 17L7 13.5L0 13V11L7 10L1 6L2 4L9 8L6 2L8 1L11 7Z"
                    case "gemini":
                        return "M12 0Q13.5 10.5 24 12Q13.5 13.5 12 24Q10.5 13.5 0 12Q10.5 10.5 12 0"
                    case "antigravity":
                        return "M1 20C7 13 6 2 12 2S17 13 23 20Q24 23 21 22C17 19 16 14 12 14S7 19 3 22Q0 23 1 20"
                    default:
                        return ""
                    }
                }
            }
        }
    }
}
