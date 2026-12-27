pragma ComponentBehavior: Bound
import QtQuick
import IslandBackend
import "../design"
import "AgentIdentity.js" as Agent
import "ActivityOrder.js" as Order

IslandSurface {
    id: strip
    required property var rows
    required property var capsule
    signal selected(string activityId)
    signal listRequested()
    width: buttons.width + 8
    radius: height / 2
    outsideFrame: true
    visible: rows.length > 0

    property var sessionOrder: []
    ListModel { id: slots }
    function syncSlots() {
        const live = capsule.rows.filter(row => Agent.provider(row)).map(row => row.id)
        sessionOrder = Order.retain(sessionOrder, live)
        const shown = new Set(rows.map(row => row.id))
        Order.reconcile(slots, sessionOrder.filter(id => shown.has(id)))
    }
    onRowsChanged: Qt.callLater(syncSlots)
    Component.onCompleted: syncSlots()

    Row {
        id: buttons
        anchors.centerIn: parent
        IslandButton {
            width: 30
            height: strip.height - 6
            surfaceColor: "transparent"
            description: "すべてのアクティビティ"
            onClicked: strip.listRequested()
            ActivitySignal {
                anchors.centerIn: parent
                width: 19; height: 18
                row: ({kind: "working"})
                visible: strip.rows.some(Agent.plainWork)
            }
            text: strip.rows.some(Agent.plainWork) ? "" : "…"
        }
        Repeater {
            model: slots
            IslandButton {
                required property string activityId
                property string pressedId: ""
                activity: strip.rows.find(row => row.id === activityId) ?? null
                enabled: !!activity
                hideSignal: Agent.plainWork(activity)
                description: strip.capsule.activityDescription(activity)
                surfaceColor: "transparent"
                width: Agent.slotWidth(activity)
                height: strip.height - 6
                onPressed: pressedId = activity?.id || ""
                onCanceled: pressedId = ""
                onClicked: {
                    // A rank change during a press must not open a different job.
                    const id = pressedId || activity?.id
                    pressedId = ""
                    if (id && id === activity?.id) strip.selected(id)
                }
            }
        }
    }
}
