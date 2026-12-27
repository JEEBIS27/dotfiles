// QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software qmltestrunner -input scripts/fixtures/tst_IslandMotion.qml
import QtQuick
import QtTest
import "../../vendor/jeebis-tide-shell/qml/island" as Tide

Item {
    id: stage
    width: 520
    height: 300
    property string page: "clock"
    readonly property bool edge: page === "history" || page === "controls"
    readonly property var work: ({id: "task", kind: "working", updated: 1})

    Tide.ActivityHandoff {
        id: handoff
        foreground: null
        secondary: null
        animate: true
    }
    Rectangle {
        id: panel
        x: stage.edge ? 0 : (stage.width - width) / 2
        width: stage.edge ? 410 : 160
        height: stage.edge ? 240 : 38
        radius: 19
        color: "#152031"
        Tide.IslandContentTransition {
            id: content
            anchors.fill: parent
            presentation: stage.page
            edgePanel: stage.edge ? stage.page : ""
            edgeExit: 0
            animate: !handoff.moving
            Text { anchors.centerIn: parent; text: stage.page; color: "white" }
        }
    }
    Tide.LiquidCapsule {
        id: liquid
        visible: false
        main: panel
        satelliteWidth: 144
        satelliteHeight: 38
        satelliteX: panel.x + panel.width - 19 + (19 + 7 + satelliteWidth / 2) * separation
        stroke: 1
        fillTint: panel.color
        edgeTint: "white"
    }

    TestCase {
        name: "IslandMotion"
        when: windowShown
        SignalSpy { id: presentations; target: handoff; signalName: "merging" }
        function init() {
            stage.page = "clock"
            handoff.animate = false
            handoff.foreground = stage.work
            handoff.secondary = null
            handoff.reconcile()
            presentations.clear()
            handoff.animate = true
        }
        function split() {
            handoff.foreground = null
            handoff.secondary = stage.work
            handoff.reconcile()
            compare(handoff.direction, "split")
            tryVerify(() => handoff.separation > 0.35)
            compare(handoff.main, null)
        }
        function test_clockAndProgress() {
            split()
            handoff.secondary = {id: "task", kind: "working", updated: 2, value: 71}
            handoff.reconcile()
            compare(handoff.chip.value, 71)
            tryCompare(handoff, "moving", false)
            compare(handoff.chip.value, 71)
            compare(handoff.mainOpacity, 1)
        }
        function test_completionDuringSplit() {
            split()
            const position = handoff.travelProgress
            handoff.foreground = {id: "task", kind: "done", updated: 3}
            handoff.secondary = null
            handoff.reconcile()
            compare(handoff.direction, "merge")
            compare(handoff.travelProgress, position)
            tryCompare(handoff, "moving", false)
            compare(handoff.main.kind, "done")
            compare(handoff.chip, null)
            compare(presentations.count, 2)
            compare(presentations.signalArguments[1][0].updated, 3)
            compare(presentations.signalArguments[1][1], true)
        }
        function test_dismissDuringSplit() {
            split()
            handoff.secondary = null
            handoff.reconcile()
            compare(handoff.moving, false)
            compare(handoff.chip, null)
            compare(handoff.main, null)
        }
        function test_namedActivityFitsDock() {
            liquid.separation = 0
            compare(liquid.satelliteX + liquid.contourWidth / 2, panel.x + panel.width)
            compare(liquid.satelliteSurface.width, liquid.satelliteHeight)
            compare(liquid.x + liquid.satelliteSurface.x + liquid.satelliteSurface.width, panel.x + panel.width)
            verify(liquid.tension < 0.01)
            liquid.separation = 0.5
            verify(liquid.tension > 1)
            liquid.separation = 1
            compare(liquid.contourWidth, liquid.satelliteWidth)
            compare(liquid.satelliteSurface.width, liquid.satelliteWidth)
            compare(liquid.satelliteX - liquid.contourWidth / 2, panel.x + panel.width + 7)
            verify(liquid.tension < 0.01)
        }
        function test_edgeChangeNeverReplaysPreviousPanel() {
            for (const page of ["history", "controls", "clock"]) {
                stage.page = page
                tryCompare(content, "renderedPresentation", page)
                compare(content.renderedEdge, stage.edge ? page : "")
                verify(!content.showingPrevious)
                tryCompare(content, "blend", 1)
            }
        }
        function test_interruptNotificationExpansion() {
            stage.page = "notification"
            tryCompare(content, "renderedPresentation", "notification")
            stage.page = "expanded"
            stage.page = "clock"
            tryCompare(content, "renderedPresentation", "clock")
            tryCompare(content, "blend", 1)
            verify(!content.showingPrevious)
            compare(content.defocus, 0)
        }
    }
}
