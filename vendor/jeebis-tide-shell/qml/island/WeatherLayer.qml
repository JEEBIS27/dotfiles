pragma ComponentBehavior: Bound

import QtQuick
import "../common"
import "../common/Motion.js" as Motion
import QtQuick.Layouts
import IslandBackend

FocusScope {
    id: root

    signal closeRequested()
    readonly property alias weatherItem: heroIcon
    readonly property alias temperatureItem: heroTemperature
    property bool transferringWeather: false
    readonly property bool motion: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion

    property bool showCondition: false
    property var weatherService: null
    property string iconFontFamily: ""
    property string textFontFamily: ""
    property string heroFontFamily: ""

    focus: root.showCondition
    activeFocusOnTab: true
    anchors.fill: parent
    clip: true

    opacity: root.showCondition ? 1 : 0
    Behavior on opacity {
        enabled: root.motion
        NumberAnimation {
            duration: root.showCondition ? Motion.enter : Motion.exit
            easing.type: Easing.InOutQuad
        }
    }

    Keys.onEscapePressed: function(event) {
        root.closeRequested();
        event.accepted = true;
    }

    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
            root.closeRequested();
            event.accepted = true;
        }
    }

    onShowConditionChanged: {
        if (root.showCondition) {
            root.forceActiveFocus();
            if (root.weatherService && !root.weatherService.hasData && root.weatherService.weatherEnabled) {
                root.weatherService.refresh();
            }
        }
    }

    // Background container layout
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        // 1. TOP HEADER BAR
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            spacing: 8

            // Location pin icon
            Text {
                text: "\uf041" // nf-fa-map_marker
                color: StyleTokens.accent
                font.family: root.iconFontFamily && root.iconFontFamily.length > 0 ? root.iconFontFamily : "JetBrainsMono Nerd Font"
                font.pixelSize: 13
                Layout.alignment: Qt.AlignVCenter
            }

            // Location text
            Text {
                text: (root.weatherService && root.weatherService.displayLocation.length > 0)
                    ? root.weatherService.displayLocation
                    : "天気"
                color: StyleTokens.textPrimaryBright
                font.family: root.textFontFamily
                font.pixelSize: 14
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
            }

            // Status / Last updated
            Text {
                text: {
                    if (!root.weatherService) return "";
                    if (root.weatherService.loading) return "更新中…";
                    if (root.weatherService.isStale) return "前回の情報";
                    if (root.weatherService.lastUpdated) {
                        return Qt.formatTime(root.weatherService.lastUpdated, "HH:mm") + " 更新";
                    }
                    return "";
                }
                color: StyleTokens.textMuted
                font.family: root.textFontFamily
                font.pixelSize: 11
                Layout.alignment: Qt.AlignVCenter
                visible: text.length > 0 && (refreshMouse.containsMouse || root.weatherService?.isStale || root.weatherService?.loading || refreshButton.activeFocus)
            }

            // Refresh Button
            Rectangle {
                id: refreshButton
                activeFocusOnTab: true
                border.width: activeFocus ? 2 : 0
                border.color: StyleTokens.accent
                Accessible.role: Accessible.Button
                Accessible.name: "天気を更新"
                function refresh() {
                    if (root.weatherService && !root.weatherService.loading) root.weatherService.refresh()
                }
                Accessible.onPressAction: refresh()
                Keys.onSpacePressed: refresh()
                Keys.onReturnPressed: refresh()
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                radius: 13
                color: Qt.alpha(StyleTokens.textPrimary, refreshMouse.containsMouse ? 0.18 : 0.10)

                Text {
                    id: refreshIcon
                    anchors.centerIn: parent
                    text: "\uf021" // nf-fa-refresh
                    color: refreshMouse.containsMouse ? StyleTokens.textPrimaryBright : StyleTokens.textSecondary
                    font.family: root.iconFontFamily && root.iconFontFamily.length > 0 ? root.iconFontFamily : "JetBrainsMono Nerd Font"
                    font.pixelSize: 12

                    RotationAnimation {
                        id: spinAnim
                        target: refreshIcon
                        property: "rotation"
                        from: 0
                        to: 360
                        duration: 800
                        loops: Animation.Infinite
                        running: root.visible && !!root.weatherService?.loading && root.motion
                    }
                }

                MouseArea {
                    id: refreshMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        refreshButton.refresh();
                    }
                }
            }
        }

        // 2. MAIN CONTENT (HERO + METRICS + FORECAST)
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Loading / Error state when no data
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 12
                visible: root.weatherService ? (!root.weatherService.hasData && (root.weatherService.loading || root.weatherService.isError)) : true

                Text {
                    text: (root.weatherService && root.weatherService.isError) ? "\uf071" : "\ue30d"
                    color: (root.weatherService && root.weatherService.isError) ? StyleTokens.warning : StyleTokens.accent
                    font.family: root.iconFontFamily && root.iconFontFamily.length > 0 ? root.iconFontFamily : "JetBrainsMono Nerd Font"
                    font.pixelSize: 36
                    Layout.alignment: Qt.AlignHCenter
                }

                Text {
                    text: (root.weatherService && root.weatherService.isError)
                        ? (root.weatherService.errorMessage.length > 0 ? root.weatherService.errorMessage : "Failed to load weather")
                        : "Fetching weather information..."
                    color: StyleTokens.textSecondary
                    font.family: root.textFontFamily
                    font.pixelSize: 13
                    Layout.alignment: Qt.AlignHCenter
                }

                Rectangle {
                    visible: root.weatherService ? root.weatherService.isError : false
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 84
                    Layout.preferredHeight: 28
                    radius: 14
                    color: retryHover.containsMouse ? StyleTokens.accentPressed : StyleTokens.accent

                    Text {
                        anchors.centerIn: parent
                        text: "再試行"
                        color: StyleTokens.onAccent
                        font.family: root.textFontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }

                    MouseArea {
                        id: retryHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.weatherService) root.weatherService.refresh();
                        }
                    }
                }
            }

            // Normal Loaded Content
            ColumnLayout {
                anchors.fill: parent
                spacing: 8
                visible: root.weatherService ? root.weatherService.hasData : false

                // HERO CARD
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 82
                    radius: 16
                    color: Qt.alpha(StyleTokens.textPrimary, 0.10)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: 12

                        // Left: Temperature & Condition
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 1

                            RowLayout {
                                spacing: 10

                                RollingNumber {
                                    id: heroTemperature
                                    text: root.weatherService ? root.weatherService.tempString : "--"
                                    color: StyleTokens.textPrimaryBright
                                    font.family: root.heroFontFamily
                                    font.pixelSize: 34
                                    font.weight: Font.Bold
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                RollingNumber {
                                    text: root.weatherService ? root.weatherService.rangeString : ""
                                    color: StyleTokens.textMuted
                                    font.family: root.textFontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    Layout.alignment: Qt.AlignVCenter
                                    visible: text.length > 0
                                }
                            }

                            Text {
                                text: root.weatherService ? root.weatherService.condition : ""
                                color: StyleTokens.textSecondary
                                font.family: root.textFontFamily
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        // Right: Big Weather Icon
                        WeatherIcon {
                            id: heroIcon
                            opacity: root.transferringWeather ? 0 : 1
                            Layout.preferredWidth: 52
                            Layout.preferredHeight: 52
                            Layout.alignment: Qt.AlignVCenter
                            weatherType: root.weatherService ? root.weatherService.weatherType : "sunny"
                            iconColor: root.weatherService ? root.weatherService.iconColor : "#f4c542"
                            foreground: StyleTokens.textPrimary
                            glyph: root.weatherService ? root.weatherService.iconGlyph : "\ue30d"
                            iconFontFamily: root.iconFontFamily
                            iconSize: 52
                        }
                    }
                }

                // 4 METRICS TILES
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 56
                    spacing: 8

                    Repeater {
                        id: metrics
                        readonly property var values: [
                            ["\uf2c9", "体感温度", root.weatherService?.feelsLikeString || "—"],
                            ["\uf043", "湿度", root.weatherService ? root.weatherService.humidity + "%" : "—"],
                            ["\ue321", "風速", root.weatherService?.windSpeedString || "—"],
                            ["\ue30d", "UV 指数", root.weatherService ? "UV " + root.weatherService.uvIndex : "—"]
                        ]
                        // Keep delegates alive so changed digits roll in place on refresh.
                        model: values.length
                        delegate: Rectangle {
                            id: metric
                            required property int index
                            readonly property var modelData: metrics.values[index]
                            Layout.fillWidth: true
                            Layout.preferredHeight: 56
                            radius: 16
                            activeFocusOnTab: true
                            Accessible.role: Accessible.StaticText
                            Accessible.name: modelData[1] + " " + modelData[2]
                            color: Qt.alpha(StyleTokens.textPrimary, metricHover.hovered ? 0.18 : 0.10)
                            border.color: StyleTokens.accent
                            border.width: activeFocus ? 2 : 0
                            HoverHandler { id: metricHover }
                            Column {
                                anchors.centerIn: parent
                                spacing: 3
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: metric.modelData[0]
                                    color: StyleTokens.accent
                                    font.family: root.iconFontFamily
                                    font.pixelSize: 17
                                }
                                RollingNumber {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: metric.modelData[2]
                                    color: StyleTokens.textPrimary
                                    font.family: root.textFontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                            }
                            IslandHint {
                                text: metric.modelData[1]
                                requested: metricHover.hovered || immediate
                                immediate: metric.activeFocus
                            }
                        }
                    }
                }

                // BOTTOM SECTION: SUNRISE / SUNSET & 3-DAY FORECAST
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 8

                    // Sunrise & Sunset card
                    Rectangle {
                        Layout.preferredWidth: 120
                        Layout.fillHeight: true
                        radius: 12
                        color: Qt.alpha(StyleTokens.textPrimary, 0.10)

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 6

                            RowLayout {
                                spacing: 6
                                Text {
                                    text: "\ue30c" // wi-sunrise
                                    color: StyleTokens.warning
                                    font.family: root.iconFontFamily && root.iconFontFamily.length > 0 ? root.iconFontFamily : "JetBrainsMono Nerd Font"
                                    font.pixelSize: 14
                                }
                                RollingNumber {
                                    text: (root.weatherService && root.weatherService.sunrise.length > 0) ? root.weatherService.sunrise : "--"
                                    color: StyleTokens.textSecondary
                                    font.family: root.textFontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                            }

                            RowLayout {
                                spacing: 6
                                Text {
                                    text: "\ue301" // wi-sunset
                                    color: StyleTokens.accent
                                    font.family: root.iconFontFamily && root.iconFontFamily.length > 0 ? root.iconFontFamily : "JetBrainsMono Nerd Font"
                                    font.pixelSize: 14
                                }
                                RollingNumber {
                                    text: (root.weatherService && root.weatherService.sunset.length > 0) ? root.weatherService.sunset : "--"
                                    color: StyleTokens.textSecondary
                                    font.family: root.textFontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                            }
                        }
                    }

                    // 3-Day Forecast cards
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        Repeater {
                            model: root.weatherService ? root.weatherService.forecast.length : 0

                            delegate: Rectangle {
                                id: forecastCard
                                required property int index
                                readonly property var modelData: root.weatherService?.forecast[index] || ({})
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 12
                                color: Qt.alpha(StyleTokens.textPrimary, 0.10)

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 3

                                    Text {
                                        text: forecastCard.modelData.dayLabel
                                        color: StyleTokens.textMuted
                                        font.family: root.textFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Medium
                                        Layout.alignment: Qt.AlignHCenter
                                    }

                                    WeatherIcon {
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 22
                                        Layout.alignment: Qt.AlignHCenter
                                        weatherType: forecastCard.modelData.weatherType
                                        animateSky: false
                                        iconColor: forecastCard.modelData.iconColor
                                        foreground: StyleTokens.textPrimary
                                        glyph: forecastCard.modelData.iconGlyph
                                        iconFontFamily: root.iconFontFamily
                                        iconSize: 22
                                    }

                                    RollingNumber {
                                        text: Math.round(forecastCard.modelData.maxTemp) + "° / " + Math.round(forecastCard.modelData.minTemp) + "°"
                                        color: StyleTokens.textSecondary
                                        font.family: root.textFontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        Layout.alignment: Qt.AlignHCenter
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
