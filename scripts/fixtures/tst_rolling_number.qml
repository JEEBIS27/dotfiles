import QtQuick
import QtTest
import "../../vendor/jeebis-tide-shell/qml/common"

Item {
    width: 600
    height: 210

    RollingNumber {
        id: digits
        anchors.centerIn: parent
        text: "12:08"
        font.pixelSize: 48
        color: "white"
    }

    TestCase {
        name: "RollingNumber"
        when: windowShown

        function cells() {
            return digits.children.filter(item => item.layoutDirection === Qt.RightToLeft)[0]
                .children.filter(cell => cell.progress !== undefined);
        }

        function test_rollsOnlyChangedPlaces() {
            digits.text = "12:08";
            wait(320);
            compare(cells().length, 5);
            cells().forEach(cell => compare(cell.progress, 1));
            const width = digits.implicitWidth;
            digits.text = "12:09";
            compare(cells()[0].progress, 0);
            compare(cells()[0].previous, "8");
            compare(cells()[0].current, "9");
            cells().slice(1).forEach(cell => compare(cell.progress, 1));
            verify(Math.abs(width - digits.implicitWidth) < 0.01);
            wait(320);
            compare(cells()[0].progress, 1);
        }

        function test_widthChangeInterruptionAndPlaceholder() {
            digits.text = "99%";
            wait(320);
            digits.text = "100%";
            compare(cells().filter(cell => cell.visible).length, 4);
            compare(cells()[0].current, "%");
            compare(cells()[2].progress, 0);
            compare(cells()[3].current, "1");
            digits.text = "101%";
            wait(320);
            compare(cells()[1].current, "1");
            compare(cells()[1].progress, 1);
            digits.text = "--";
            verify(!digits.useColumns);
            digits.text = "-4°";
            verify(digits.useColumns);
            cells().filter(cell => cell.visible).forEach(cell => compare(cell.progress, 1));
        }

        function test_hiddenUpdateSettles() {
            digits.visible = false;
            digits.text = "8°";
            digits.visible = true;
            cells().filter(cell => cell.visible).forEach(cell => compare(cell.progress, 1));
        }
    }
}
