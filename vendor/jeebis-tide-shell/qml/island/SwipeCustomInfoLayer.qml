import QtQuick
import QtQuick.Layouts
import "../common"
import IslandBackend
import Quickshell.Widgets

Item {
    id: root

    readonly property var userConfig: UserConfig
    readonly property bool reducedMotion: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion

    property var items: []
    property var cavaLevels: []
    property string timeText: ""
    property var configSource: null
    readonly property var activeConfig: configSource || userConfig
    property string iconFontFamily: activeConfig.iconFontFamily
    property string textFontFamily: activeConfig.textFontFamily
    property string timeFontFamily: activeConfig.timeFontFamily
    property bool showCondition: false
    property bool showSecondaryText: true
    property bool recordingActive: false
    property var cachedTerminals: []
    property real transitionProgress: 0
    property real minimumWidth: 220
    property real maximumWidth: minimumWidth
    property real horizontalPadding: 14
    property real hiddenLeftPadding: 18
    property real hiddenRightPadding: 18
    property real groupSpacing: 16
    property real iconSpacing: 8
    property int textPixelSize: userConfig.bodyFontSize
    property int iconPixelSize: userConfig.iconFontSize
    property int iconBoxSize: 18
    property int albumCoverSize: 28
    property int albumCoverRadius: 7
    property int maximumMediaTextWidth: 180
    property int batteryIconWidth: 37
    property int batteryIconHeight: 17
    property int batteryFontSize: 13
    property int batteryFontSizeCharging: 12
    property int batteryBoltSize: 10
    property int batteryTipWidth: 2
    property int batteryTipHeight: 5
    property int batteryOuterRadius: 6
    property int batteryInnerRadius: 3
    property real iconVerticalOffset: 1
    property real batteryChargingXOffset: 0
    property real batteryChargingYOffset: 0
    readonly property string chargingIconGlyph: "\uf0e7"

    readonly property real clampedProgress: Math.max(0, Math.min(1, -transitionProgress))
    readonly property real textWidth: Math.max(0, width - horizontalPadding * 2)
    readonly property real centeredTimeX: horizontalPadding
    readonly property real centeredItemsX: (width - contentRow.width) / 2
    readonly property real timeHiddenLeftX: -textWidth - hiddenLeftPadding
    readonly property real itemsHiddenRightX: width + hiddenRightPadding
    readonly property real timeExitDistance: Math.max(0, centeredTimeX - timeHiddenLeftX)
    readonly property real itemsEntryDistance: Math.max(0, itemsHiddenRightX - centeredItemsX)
    readonly property real dragDistance: Math.max(timeExitDistance, itemsEntryDistance)
    readonly property real itemsX: centeredItemsX + (1 - clampedProgress) * dragDistance
    readonly property real timeX: centeredTimeX - clampedProgress * dragDistance
    readonly property real preferredWidth: Math.max(
        minimumWidth,
        Math.min(Math.max(minimumWidth, maximumWidth), Math.ceil(contentRow.implicitWidth) + horizontalPadding * 2)
    )

    anchors.fill: parent
    clip: true
    opacity: showCondition ? 1 : 0

    Behavior on opacity {
        enabled: !root.reducedMotion
        NumberAnimation {
            duration: showCondition ? 220 : 140
            easing.type: Easing.InOutQuad
        }
    }

    RowLayout {
        id: contentRow
        x: itemsX
        width: Math.min(implicitWidth, root.textWidth)
        height: parent.height
        anchors.verticalCenter: parent.verticalCenter
        opacity: clampedProgress
        spacing: Math.min(groupSpacing, Math.max(8, Math.floor(root.maximumWidth / 32)))

        Repeater {
            model: root.items.length

            delegate: Item {
                id: entry
                required property int index
                readonly property var modelData: root.items[index] || ({})
                readonly property bool hasIcon: modelData.icon !== ""
                readonly property bool isLevel: ["volume", "mute", "brightness"].includes(modelData.kind)
                readonly property bool isCava: modelData.kind === "cava"
                readonly property bool isBattery: modelData.kind === "battery"
                readonly property bool isAlbumArt: modelData.kind === "albumArt"
                readonly property bool isMediaText: modelData.kind === "trackName"
                readonly property bool isWeather: modelData.kind === "weather"
                readonly property bool hasLeadingVisual: hasIcon || isLevel || isBattery || isWeather
                // Abbreviating a value must not change the measured width and undo itself.
                TextMetrics {
                    id: fullLabel
                    font: valueText.font
                    text: entry.modelData.compactText ? entry.modelData.text : ""
                }
                TextMetrics {
                    id: shortLabel
                    font: valueText.font
                    text: entry.modelData.compactText || ""
                }
                readonly property real boundedTextWidth: modelData.compactText
                    ? Math.ceil(fullLabel.advanceWidth) : isMediaText
                    ? Math.min(valueText.implicitWidth, root.maximumMediaTextWidth)
                    : valueText.implicitWidth
                implicitWidth: isCava
                    ? cavaBars.implicitWidth
                    : isAlbumArt
                      ? root.albumCoverSize
                    : isBattery
                      ? root.batteryIconWidth
                      : leadingVisual.width + (hasLeadingVisual ? root.iconSpacing : 0) + boundedTextWidth
                implicitHeight: root.height
                Layout.fillWidth: !isCava && !isAlbumArt && !isBattery && modelData.id !== "time"
                Layout.minimumWidth: !Layout.fillWidth ? implicitWidth : modelData.compactText
                    ? Math.ceil(shortLabel.advanceWidth)
                    : leadingVisual.width + (hasLeadingVisual ? root.iconSpacing : 0)

                SwipeCavaBars {
                    id: cavaBars
                    visible: parent.isCava
                    anchors.centerIn: parent
                    levels: root.cavaLevels
                }

                Item {
                    visible: parent.isAlbumArt
                    anchors.centerIn: parent
                    width: root.albumCoverSize
                    height: root.albumCoverSize

                    ClippingRectangle {
                        anchors.fill: parent
                        radius: root.albumCoverRadius
                        color: Qt.alpha(StyleTokens.textPrimary, 0.10)
                        antialiasing: true

                        Image {
                            anchors.fill: parent
                            source: modelData.artUrl || ""
                            fillMode: Image.PreserveAspectCrop
                            visible: source.toString() !== ""
                            sourceSize: Qt.size(root.albumCoverSize * 2, root.albumCoverSize * 2)
                            smooth: true
                        }

                        Rectangle {
                            visible: String(modelData.artUrl || "") === ""
                            width: 9
                            height: 2
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 5
                            anchors.bottomMargin: 5
                            radius: 1
                            color: StyleTokens.accent
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: root.albumCoverRadius
                            color: "transparent"
                            border.width: 1
                            border.color: StyleTokens.surfaceBorder
                        }
                    }
                }

                Item {
                    id: leadingVisual
                    visible: !parent.isCava && !parent.isAlbumArt && parent.hasLeadingVisual
                    width: parent.isBattery ? root.batteryIconWidth : (parent.isWeather ? 16 : (parent.hasLeadingVisual ? root.iconBoxSize : 0))
                    height: parent.isBattery ? Math.max(root.batteryIconHeight, valueText.implicitHeight) : (parent.isWeather ? 16 : root.iconBoxSize)
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: root.iconVerticalOffset
                        visible: parent.parent.hasIcon && !parent.parent.isBattery && !parent.parent.isWeather
                        text: modelData.icon || ""
                        color: StyleTokens.textPrimary
                        font.pixelSize: root.iconPixelSize
                        font.family: root.iconFontFamily
                    }

                    LevelStatusIcon {
                        anchors.fill: parent
                        visible: parent.parent.isLevel
                        kind: modelData.kind || ""
                        value: modelData.level ?? 0
                        ink: StyleTokens.textPrimary
                        Accessible.role: Accessible.StaticText
                        Accessible.name: ({"brightness":"明るさ", "volume":"音量", "mute":"ミュート"})[kind] || ""
                    }

                    WeatherIcon {
                        anchors.centerIn: parent
                        visible: parent.parent.isWeather
                        weatherType: modelData.weatherType || "sunny"
                        foreground: StyleTokens.textPrimary
                        animateSky: false
                        iconColor: modelData.iconColor || StyleTokens.accent
                        glyph: modelData.iconGlyph || "\ue30d"
                        iconFontFamily: root.iconFontFamily
                        iconSize: 14
                    }

                    Item {
                        id: batteryShape
                        visible: parent.parent.isBattery
                        width: root.batteryIconWidth
                        height: root.batteryIconHeight
                        anchors.verticalCenter: parent.verticalCenter

                        readonly property real level: Math.max(0, Math.min(100, Number(modelData.level || 0)))
                        readonly property bool charging: modelData.isCharging || false
                        readonly property bool showValue: batteryHover.hovered || activeFocus || level <= 20
                        activeFocusOnTab: visible && root.clampedProgress > 0.98
                        Accessible.role: Accessible.StaticText
                        Accessible.name: (charging ? "充電中 " : "バッテリー ") + level + "%"
                        HoverHandler { id: batteryHover }
                        readonly property bool roundedEnd: level >= 85
                        readonly property color bodyColor: !charging && level <= 20 ? StyleTokens.error : StyleTokens.buttonFill
                        readonly property color emptyColor: Qt.alpha(StyleTokens.buttonFill, 0.74)

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -3
                            radius: root.batteryOuterRadius + 3
                            visible: batteryShape.activeFocus
                            color: "transparent"
                            border.color: StyleTokens.accent
                            border.width: 2
                        }

                        Rectangle {
                            id: batteryBody
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - root.batteryTipWidth - 1
                            height: parent.height
                            radius: root.batteryOuterRadius
                            color: batteryShape.emptyColor
                            border.width: 0
                            clip: true

                            Rectangle {
                                id: batteryFill
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                radius: 0
                                topLeftRadius: root.batteryOuterRadius
                                bottomLeftRadius: root.batteryOuterRadius
                                topRightRadius: batteryShape.roundedEnd ? root.batteryOuterRadius : 0
                                bottomRightRadius: batteryShape.roundedEnd ? root.batteryOuterRadius : 0
                                width: Math.max(root.batteryOuterRadius * 2, parent.width * (batteryShape.level / 100.0))
                                color: batteryShape.bodyColor

                                Behavior on width {
                                    enabled: !root.reducedMotion
                                    NumberAnimation {
                                        duration: 300
                                        easing.type: Easing.OutCubic
                                    }
                                }
                                Behavior on color {
                                    ColorAnimation { duration: 300 }
                                }
                            }

                            Row {
                                visible: batteryShape.charging
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: root.batteryChargingXOffset
                                anchors.verticalCenterOffset: root.batteryChargingYOffset
                                spacing: 2
                                z: 2

                                RollingNumber {
                                    visible: batteryShape.showValue
                                    text: batteryShape.level + ""
                                    color: StyleTokens.onButtonFill
                                    animateChanges: !root.reducedMotion
                                    font.pixelSize: root.batteryFontSizeCharging
                                    font.family: root.textFontFamily
                                    font.weight: Font.DemiBold
                                    verticalAlignment: Text.AlignVCenter
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Text {
                                    text: root.chargingIconGlyph
                                    color: StyleTokens.onButtonFill
                                    font.pixelSize: root.batteryBoltSize
                                    font.family: root.iconFontFamily
                                    verticalAlignment: Text.AlignVCenter
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            RollingNumber {
                                visible: !batteryShape.charging && batteryShape.showValue
                                anchors.centerIn: parent
                                text: batteryShape.level + ""
                                color: StyleTokens.onButtonFill
                                animateChanges: !root.reducedMotion
                                font.pixelSize: root.batteryFontSize
                                font.family: root.textFontFamily
                                font.weight: batteryShape.level <= 20 ? Font.Bold : Font.DemiBold
                                verticalAlignment: Text.AlignVCenter
                                horizontalAlignment: Text.AlignHCenter
                                z: 2
                            }
                        }

                        Rectangle {
                            width: root.batteryTipWidth
                            height: root.batteryTipHeight
                            radius: Math.round(root.batteryTipWidth / 2)
                            color: batteryShape.level >= 100 ? batteryShape.bodyColor : batteryShape.emptyColor
                            anchors.left: batteryBody.right
                            anchors.leftMargin: 1
                            anchors.verticalCenter: parent.verticalCenter

                            Behavior on color {
                                ColorAnimation { duration: 300 }
                            }
                        }
                    }
                }

                RollingNumber {
                    id: valueText
                    animateChanges: !parent.isMediaText && !root.reducedMotion
                    visible: !parent.isCava && !parent.isBattery && !parent.isAlbumArt
                    anchors.left: leadingVisual.right
                    anchors.leftMargin: parent.hasLeadingVisual && !parent.isBattery ? root.iconSpacing : 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - x)
                    text: modelData.compactText && width < entry.boundedTextWidth
                        ? modelData.compactText : modelData.text || ""
                    Accessible.name: modelData.text || ""
                    horizontalAlignment: modelData.compactText ? Text.AlignHCenter : Text.AlignLeft
                    color: StyleTokens.textPrimary
                    font.pixelSize: root.textPixelSize
                    font.family: root.textFontFamily
                    font.weight: Font.Bold
                    font.letterSpacing: -0.15
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
            }
        }
    }

    SwipeClockRow {
        x: root.timeX
        width: root.textWidth
        height: parent.height
        visible: root.timeText !== "" && root.showSecondaryText && root.clampedProgress < 1
        opacity: 1 - root.clampedProgress
        timeText: root.timeText
        timeFontFamily: root.timeFontFamily
        textPixelSize: root.textPixelSize + 1
        recordingActive: root.recordingActive
        cachedTerminals: root.cachedTerminals
    }
}
