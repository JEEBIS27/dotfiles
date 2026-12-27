// Run with node scripts/check-tide-navigation.cjs. QML loads this JS file
// directly, so exercise its actual functions without a second implementation.
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")
const source = path.join(__dirname, "../vendor/jeebis-tide-shell/qml/controlcenter/SpatialSelection.js")
const { next, sliderStep } = vm.runInNewContext(fs.readFileSync(source, "utf8") + "\n({next, sliderStep})")

// Battery profiles form a horizontal selector, not a volume-style meter.
for (const sign of [-1, 1]) {
    assert.equal(sliderStep("profile", true, sign, true, false), sign)
    assert.equal(sliderStep("profile", false, sign, false, false), 0)
    assert.equal(sliderStep("profile", true, sign, false, true), 0)
}

function check(width, gap, brightness, media, wifi, bluetooth) {
    const pitch = (width + gap) / 4
    const size = pitch - gap
    const columns = 2
    const rows = 3
    const items = []
    function add(name, x, y, width, height) {
        items.push({ name, x, y, width, height })
    }
    add("date", width * 0.24, 8, width * 0.25, 32)
    add("settings", width - 80, 8, 32, 32)
    add("power", width - 32, 8, 32, 32)
    const strip = 48 + gap
    add("track", 0, strip, width - 136, 64)
    if (media) {
        add("previous", width - 126, strip + 15, 34, 34)
        add("play", width - 89, strip + 11, 42, 42)
        add("next", width - 44, strip + 15, 34, 34)
    }
    const top = strip + 64 + gap
    // Use the same action hints as the circular buttons in QuickDrawer.
    Array.from("SNATGR", (key, i) =>
        add(key, i % columns * pitch, top + Math.floor(i / columns) * pitch, size, size))
    add("volume", columns * pitch, top, size, rows * pitch - gap)
    // Unavailable brightness still occupies column four but cannot take focus.
    if (brightness) add("brightness", 3 * pitch, top, size, rows * pitch - gap)

    const y = top + rows * pitch
    const routeHeight = 54
    const icon = routeHeight - 16
    function column(x, radio, enabled, output) {
        const inset = enabled ? icon + 10 : 0
        if (enabled) add(radio + "-switch", x + 8, y + 8, icon, icon)
        add(radio, x + inset, y, 2 * pitch - gap - inset, routeHeight)
        add(output, x, y + routeHeight + gap, 2 * pitch - gap, routeHeight)
    }
    column(0, "wifi", wifi, "audio")
    column(2 * pitch, "bt", bluetooth, "display")

    function route(from, steps) {
        let index = items.findIndex(item => item.name === from)
        let lane = null
        for (const [key, target] of steps) {
            const direction = key.split("+").pop()
            const horizontal = direction === "left" || direction === "right"
            const sign = direction === "left" || direction === "up" ? -1 : 1
            const delta = sliderStep(items[index].name, horizontal, sign, key.includes("shift+"), key.includes("ctrl+"))
            assert.equal(delta, typeof target === "number" ? target : 0, items[index].name + " " + key)
            if (delta) continue
            lane = next(items, index, horizontal, sign, lane)
            assert.equal(items[lane.index].name, target, JSON.stringify({
                width, gap, brightness, media, wifi, bluetooth, from: items[index].name, direction, target,
            }))
            index = lane.index
        }
    }
    route("S", [["left", "S"], ["right", "N"], ["down", "T"], ["up", "N"]])
    route("S", [["down", "A"], ["up", "S"], ["up", "track"], ["down", "S"]])
    route("track", [["right", media ? "previous" : "track"]])
    route("R", [["right", "volume"], ["up", 0.05], ["shift+down", -0.01], ["left", "R"]])
    route("R", [["up", "T"], ["down", "R"]])
    route("date", [["left", "date"], ["up", "date"]])
    route("power", [["right", "power"]])
    route("audio", [["left", "audio"], ["down", "audio"], ["right", "display"], ["right", "display"]])
    route("audio", [["up", "wifi"], ["down", "audio"]])
    route("display", [["up", "bt"], ["down", "display"]])
    route("wifi", [["down", "audio"], ["up", "wifi"]])
    route("wifi", [["right", bluetooth ? "bt-switch" : "bt"], ["left", "wifi"]])
    const adjust = [["up", 0.05], ["down", -0.05], ["shift+up", 0.01], ["shift+down", -0.01]]
    // On extra-wide panels the center of the tile is closer to the detail
    // button than to the inset switch. Both routes must reverse to their source.
    const nearSwitch = size / 2 <= icon + 6
    route("volume", [...adjust, ["ctrl+down", bluetooth && nearSwitch ? "bt-switch" : "bt"], ["up", "volume"]])
    route("S", [["down", "A"], ["down", "G"], ["down", wifi && nearSwitch ? "wifi-switch" : "wifi"], ["up", "G"]])
    if (brightness) {
        route("brightness", [...adjust, ["ctrl+down", "bt"], ["up", "brightness"]])
        route("T", [["right", "volume"], ["right", "brightness"], ["left", "volume"], ["left", "T"]])
    } else {
        route("T", [["right", "volume"], ["right", "volume"], ["left", "T"]])
    }
}

// The default 340 px panel has a 16 px margin on each side.
const widths = [280, 300, 308, 324, 360, 388]
const gaps = [7, 12]
for (const width of widths)
    for (const gap of gaps)
        for (let flags = 0; flags < 16; ++flags)
            check(width, gap, !!(flags & 1), !!(flags & 2), !!(flags & 4), !!(flags & 8))
console.log(`Control Center directional navigation passed for ${16 * widths.length * gaps.length} layouts`)
