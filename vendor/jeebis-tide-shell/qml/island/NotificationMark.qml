import QtQuick
import Quickshell
import QtQuick.Shapes
import IslandBackend

Item {
    id: mark
    required property var row
    implicitHeight: 20
    implicitWidth: 20
    readonly property var icons: ({
        call:"call-start", email:"mail-unread", message:"mail-message-new", transfer:"folder-download",
        privacy:"microphone-sensitivity-high", calendar:"x-office-calendar", files:"folder",
        network:"network-wireless", bluetooth:"bluetooth", usb:"drive-removable-media", alarm:"alarm",
        battery:"battery", ime:"input-keyboard", build:"applications-development", sync:"folder-remote",
        github:"github", notification:"preferences-system-notifications"
    })
    readonly property string name: row?.icon || icons[row?.category] || "preferences-system-notifications"
    Accessible.ignored: true
    Image {
        id: image
        anchors.fill: parent
        sourceSize: Qt.size(36,36)
        fillMode: Image.PreserveAspectFit
        source: mark.visible ? Quickshell.iconPath(mark.name, true) : ""
    }
    Shape {
        width: 24; height: 24
        anchors.centerIn: parent
        scale: mark.height / 24
        visible: image.status !== Image.Ready
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "transparent"
            strokeColor: mark.row?.category === "privacy" ? StyleTokens.success : StyleTokens.accent
            strokeWidth: 1.9
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg {
                path: ({
                    email:"M5 5h14q2 0 2 2v10q0 2-2 2H5q-2 0-2-2V7q0-2 2-2M4 7l8 6 8-6",
                    message:"M9 18l-5 3v-5Q2 14 2 11a10 8 0 1 1 10 8z M8 11h.1M12 11h.1M16 11h.1",
                    transfer:"M12 3v12m-5-5 5 5 5-5M4 16v2q0 2 2 2h12q2 0 2-2v-2",
                    calendar:"M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2M8 3v4M16 3v4M3 10h18M8 15h3",
                    network:"M2 8q10-8 20 0M5 12q7-6 14 0M8 16q4-4 8 0M12 19h.1",
                    bluetooth:"M5 17 17 7l-5-4v18l5-4L5 7",
                    battery:"M4 7h14q2 0 2 2v6q0 2-2 2H4q-2 0-2-2V9q0-2 2-2M22 11v2M6 11v2M10 11v2",
                    sync:"M4 11a8 8 0 0 1 14-5l2 3M20 4v5h-5M20 13a8 8 0 0 1-14 5l-2-3M4 20v-5h5",
                    privacy:"M12 2 4 5v6q0 7 8 11 8-4 8-11V5zM9 11a3 3 0 1 0 6 0 3 3 0 1 0-6 0",
                    build:"M8 6l-6 6 6 6M16 6l6 6-6 6M14 4l-4 16",
                    files:"M3 6q0-2 2-2h5l3 3h6q2 0 2 2v9q0 2-2 2H5q-2 0-2-2z",
                    github:"M6 5v14M18 9q0 5-6 5H6M3.5 5a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0M15.5 6a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0"
                })[mark.row?.category] || "M5 11q0-8 7-8t7 8v3l2 3H3l2-3zM10 20q2 2 4 0"
            }
        }
    }
}
