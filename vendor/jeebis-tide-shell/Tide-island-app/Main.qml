import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TideIsland
import "common"
import "common/Motion.js" as Motion

ApplicationWindow {
    id: window
    readonly property bool motion: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    property bool pointerSelection: false
    Connections { target: ConfigStore; function onSaved() { savedHint.restart() } }
    Timer { id: savedHint; interval: 1350 }
    property bool showLockSettings: false
    property int section: showLockSettings ? 3 : 0
    readonly property var sections: ["表示時間と操作", "外観", "フォント", "ロック画面"]
    visible: true
    width: 920
    height: 700
    minimumWidth: 580
    minimumHeight: 400
    title: "Jeebis Island 設定"
    color: Theme.totalBgColor
    font.family: Theme.textFontFamily
    palette.window: Theme.totalBgColor
    palette.windowText: Theme.textColor
    palette.base: Theme.inputBgColor
    palette.text: Theme.textColor
    palette.button: Theme.componentBgColor
    palette.buttonText: Theme.textColor
    palette.highlight: Theme.selectedColor
    palette.highlightedText: Theme.buttonTextColor

    Row {
        id: saveStatus
        z: 2
        readonly property bool compact: window.width < 760
        anchors.left: compact ? undefined : parent.left
        anchors.leftMargin: 22
        anchors.right: compact ? parent.right : undefined
        anchors.rightMargin: 12
        y: compact ? Math.round((sectionPicker.height - height) / 2) : parent.height - height - 20
        spacing: 7
        opacity: savedHint.running && !ConfigStore.errorString ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { enabled: window.motion; NumberAnimation { duration: Motion.hover } }
        OperationMark {
            width: 18; height: 18; ink: Theme.selectedColor
            stateName: savedHint.running ? "check" : "arrow"
        }
        Label { text: "保存しました"; color: Theme.textColor; anchors.verticalCenter: parent.verticalCenter }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0
        Frame {
            visible: window.width >= 760
            Layout.fillHeight: true
            Layout.preferredWidth: 210
            padding: 14
            background: Rectangle { color: Theme.componentBgColor }
            Rectangle {
                readonly property Item tab: tabs.count > window.section ? tabs.itemAt(window.section) : null
                visible: !!tab
                x: sectionColumn.x
                y: sectionColumn.y + (tab?.y || 0)
                width: sectionColumn.width
                height: tab?.height || 0
                radius: height / 2
                color: Qt.alpha(Theme.selectedColor, 0.22)
                Behavior on y {
                    enabled: window.motion && window.pointerSelection && visible
                    NumberAnimation { duration: Motion.toggle; easing.type: Easing.OutCubic }
                }
            }
            ColumnLayout {
                id: sectionColumn
                anchors.fill: parent
                spacing: 5
                Label {
                    text: "Jeebis Island"
                    font.pixelSize: 23
                    font.bold: true
                    Layout.topMargin: 12
                    Layout.bottomMargin: 24
                }
                Repeater {
                    id: tabs
                    model: window.sections
                    ItemDelegate {
                        required property string modelData
                        required property int index
                        Layout.fillWidth: true
                        text: modelData
                        highlighted: window.section === index
                        onClicked: {
                            window.pointerSelection = !visualFocus
                            window.section = index
                            Qt.callLater(() => window.pointerSelection = false)
                        }
                        background: Rectangle {
                            radius: height / 2
                            color: Qt.alpha(Theme.textColor, parent.down ? 0.15 : parent.hovered ? 0.07 : 0)
                            border.width: parent.visualFocus ? 2 : 0
                            border.color: Theme.selectedColor
                        }
                        contentItem: Text {
                            text: parent.text; color: Theme.textColor
                            font.weight: parent.highlighted ? Font.DemiBold : Font.Normal
                            verticalAlignment: Text.AlignVCenter
                            leftPadding: 8
                        }
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0
            ComboBox {
                id: sectionPicker
                visible: window.width < 760
                Layout.fillWidth: true
                Layout.rightMargin: saveStatus.implicitWidth + 24
                model: window.sections
                currentIndex: window.section
                onActivated: index => window.section = index
            }
            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: window.section
                TimingSettings {}
                Item { General {} }
                Item { FontSettings {} }
                Item { LockScreenSettings {} }
            }
            Label {
                visible: ConfigStore.errorString.length > 0
                Layout.fillWidth: true
                padding: 12
                wrapMode: Text.Wrap
                color: StyleTokens.error
                text: ConfigStore.errorString
            }
        }
    }
}
