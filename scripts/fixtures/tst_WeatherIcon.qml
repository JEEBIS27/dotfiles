// QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software qmltestrunner -input scripts/fixtures/tst_WeatherIcon.qml
import QtQuick
import QtTest
import "../../vendor/jeebis-tide-shell/qml/island" as Tide

Item {
    width: 100
    height: 100

    Tide.WeatherService { id: source; weatherEnabled: false }
    Tide.WeatherIcon { id: mark; anchors.centerIn: parent }
    TestCase {
        name: "WeatherIcon"
        when: windowShown
        function init() {
            mark.visible = false
            mark.weatherType = "sunny"
            mark.glyph = ""
            mark.iconColor = "#e7eef6"
            mark.iconSize = 52
            mark.animateSky = false
            mark.visible = true
        }

        function test_symbols_data() {
            return [14, 20, 22, 52].map(size => ({ tag: size + "px", size }))
        }
        function test_symbols(data) {
            mark.iconSize = data.size
            const images = []
            for (const code of [113, 116, 119, 143, 200, 323, 296]) {
                const sky = source.parseWeatherCode(code)
                // A newly visible symbol should already have its final shape.
                mark.visible = false
                mark.weatherType = sky.type
                mark.glyph = sky.glyph
                mark.visible = true
                waitForRendering(mark, 250)
                const image = grabImage(mark)
                verify(!images.some(other => image.equals(other)), sky.type + " duplicated another sky")
                images.push(image)
            }
        }

        function test_moon() {
            const today = {date: "2026-12-28", astronomy: [{sunrise: "07:08 AM", sunset: "04:51 PM"}]}
            verify(source.observedAtNight("2026-12-28 05:00 PM", today))
            verify(!source.observedAtNight("2026-12-28 08:00 AM", today))
            tryCompare(mark, "moon", 0)
            waitForRendering(mark, 250)
            const day = grabImage(mark)
            mark.glyph = "☾"
            tryCompare(mark, "moon", 1)
            waitForRendering(mark, 250)
            verify(!grabImage(mark).equals(day))
        }

        function test_forecast_and_transfer() {
            mark.weatherType = "rain"
            tryCompare(mark, "rain", 1)
            verify(!mark.drifting)
            mark.animateSky = true
            if (mark.motion)
                tryVerify(() => mark.phase > 0)
            mark.opacity = 0
            verify(!mark.drifting)
            mark.opacity = 1
            compare(mark.drifting, mark.motion)
        }
    }
}
