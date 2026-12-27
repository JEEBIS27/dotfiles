pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    property alias text: measure.text
    property alias font: measure.font
    property alias color: measure.color
    property alias elide: measure.elide
    property alias wrapMode: measure.wrapMode
    property alias horizontalAlignment: measure.horizontalAlignment
    property alias verticalAlignment: measure.verticalAlignment
    property bool animateChanges: true

    readonly property bool useColumns: animateChanges && /[0-9]/.test(text)
        && !text.includes("\n") && (elide === Text.ElideNone || measure.implicitWidth <= width)

    implicitWidth: measure.implicitWidth
    implicitHeight: measure.implicitHeight
    baselineOffset: measure.baselineOffset
    Accessible.role: Accessible.StaticText
    Accessible.name: text

    function ensureColumns() {
        if (!useColumns)
            return;
        while (columns.count < text.length)
            columns.append({slot: columns.count});
    }

    onTextChanged: ensureColumns()
    onUseColumnsChanged: ensureColumns()
    Component.onCompleted: ensureColumns()

    ListModel { id: columns }

    Text {
        id: measure
        anchors.fill: parent
        visible: !root.useColumns
        font.features: ({tnum: 1})
        textFormat: Text.PlainText
        Accessible.ignored: true
    }

    TextMetrics {
        id: digitMetrics
        font: root.font
        text: "0123456789"
    }

    Text {
        id: baselineProbe
        visible: false
        text: "0"
        font: root.font
        Accessible.ignored: true
    }

    Row {
        anchors.baseline: measure.baseline
        baselineOffset: baselineProbe.baselineOffset
        x: (root.width - implicitWidth) * (root.horizontalAlignment === Text.AlignHCenter
            ? 0.5 : root.horizontalAlignment === Text.AlignRight ? 1 : 0)
        visible: root.useColumns
        layoutDirection: Qt.RightToLeft

        Repeater {
            model: columns

            Item {
                id: cell
                required property int index
                readonly property string glyph: root.text.charAt(root.text.length - 1 - index)
                property string previous: ""
                property string current: ""
                property real progress: 1
                property bool ready: false
                readonly property bool numeric: /^[0-9]$/.test(glyph)

                width: numeric ? digitMetrics.advanceWidth / 10 : glyphMetrics.advanceWidth
                height: measure.implicitHeight
                visible: glyph !== ""
                clip: turn.running

                function settle() {
                    turn.stop();
                    current = glyph;
                    progress = 1;
                }

                onGlyphChanged: {
                    if (!ready || current === glyph)
                        return;
                    const origin = turn.running && progress < 0.5 ? previous : current;
                    if (!visible || !/^[0-9]$/.test(glyph) || !/^[0-9]$/.test(origin) || origin === glyph) {
                        settle();
                        return;
                    }
                    turn.stop();
                    previous = origin;
                    current = glyph;
                    progress = 0;
                    turn.start();
                }
                onVisibleChanged: if (!visible) settle()
                Component.onCompleted: {
                    settle();
                    ready = true;
                }

                TextMetrics {
                    id: glyphMetrics
                    font: root.font
                    text: cell.glyph
                }

                NumberAnimation {
                    id: turn
                    target: cell
                    property: "progress"
                    from: 0
                    to: 1
                    duration: 280
                    easing.type: Easing.OutCubic
                }

                Repeater {
                    model: 2

                    Text {
                        id: face
                        required property int index
                        readonly property bool outgoing: index === 0
                        readonly property real offset: outgoing ? -cell.progress : 1 - cell.progress
                        width: cell.width
                        height: cell.height
                        y: height * offset
                        text: outgoing ? cell.previous : cell.current
                        font: root.font
                        color: root.color
                        horizontalAlignment: Text.AlignHCenter
                        opacity: 1 - Math.abs(offset)
                        visible: opacity > 0
                        Accessible.ignored: true

                        transform: Rotation {
                            origin.x: face.width / 2
                            origin.y: face.height / 2
                            axis.x: 1
                            axis.z: 0
                            angle: 70 * face.offset
                        }
                    }
                }
            }
        }
    }
}
