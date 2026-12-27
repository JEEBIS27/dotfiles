// Exercise the same sender matching and labels as the Quickshell components.
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")
const island = path.join(__dirname, "../vendor/jeebis-tide-shell/qml/island")
const { provider, compactTitle, brief, slotWidth } = vm.runInNewContext(
    fs.readFileSync(path.join(island, "AgentIdentity.js"), "utf8") + "\n({provider, compactTitle, brief, slotWidth})"
)
const { foreground, lead, peer, extras, plan } = vm.runInNewContext(
    fs.readFileSync(path.join(island, "ActivityLayout.js"), "utf8") + "\n({foreground, lead, peer, extras, plan})"
)

for (const [app, expected] of [
    ["Codex", "codex"], ["Claude Code", "claude"], ["Gemini CLI", "gemini"],
    ["Antigravity", "antigravity"], ["claude-code", "claude"], ["gemini_cli", "gemini"],
    ["Google Antigravity", "antigravity"], [" OpenAI Codex ", "codex"]
]) {
    for (const kind of ["working", "needs", "progress", "done"]) {
        const row = { kind, source: { app, desktop: "jeebis-agents" }, title: "確認内容" }
        assert.equal(provider(row), expected)
        assert.equal(compactTitle(row), row.title)
        assert.equal(brief(row), false)
    }
}

for (const app of ["Editor", "Codex Notes", "Gemini Browser", "", undefined])
    assert.equal(provider({ kind: "working", source: { app, desktop: "chatgpt" }, title: "Codex" }), "")
assert.equal(provider(null), "")
const job = { kind: "working", source: { app: "Codex" }, title: "Working" }
assert.equal(provider({ ...job, kind: "notification" }), "")
assert.equal(brief(job), true)
assert.equal(compactTitle(job), "作業中")
assert.equal(brief({ ...job, value: 0 }), false)
assert.equal(compactTitle({ ...job, kind: "needs", title: "Needs you", body: "実行しますか？" }), "実行しますか？")
assert.equal(compactTitle({ ...job, kind: "done", title: "Failed" }), "失敗")
assert.equal(compactTitle({ ...job, kind: "done", title: "Completed" }), "完了")

const codex = { ...job, id: "one" }
const claude = { ...job, id: "two", source: { app: "Claude Code" } }
const secondCodex = { ...codex, id: "three" }
const agents = [codex, claude, secondCodex]
const timer = { id: "timer", kind: "timer" }
const recording = { id: "record", kind: "record", phase: "recording" }
const music = { id: "player", kind: "music" }
const editor = { id: "editor", kind: "progress", value: 25, source: { app: "Editor" } }
const build = { ...job, id: "build", source: { app: "codex-build" } }
const pending = { ...claude, kind: "needs" }
const progress = { ...secondCodex, value: 0 }
assert.ok(slotWidth(pending) > slotWidth(codex))
assert.ok(slotWidth(progress) > slotWidth(codex))

const firstWidth = 66, peerWidth = 74, countWidth = 38, gap = 5
const extraRows = rows => extras(rows, lead(rows, provider), provider)
const standardWidths = rows => Array.from(extraRows(rows), () => 74)
const layout = (rows, left = 480, right = 480, widths = standardWidths(rows)) =>
    plan(rows, lead(rows, provider), provider, slotWidth, left, right, firstWidth, peerWidth, countWidth, gap, widths)
const ids = result => Array.from(result.agents, row => row.id)
const groupWidth = rows => rows.reduce((width, row) => width + slotWidth(row), 38)

assert.equal(lead([], provider), null)
const stale = plan(agents, { ...codex, id: "gone" }, provider, slotWidth, 480, 480,
    firstWidth, peerWidth, countWidth, gap, [])
assert.equal(stale.hidden, agents.length)
assert.deepEqual(ids(stale), [])
assert.equal(lead(agents, provider), codex)
assert.equal(lead([codex, build], provider), build)
assert.equal(peer([build, editor, codex], build, provider), codex)
assert.equal(peer([timer, editor], timer, provider), editor)
assert.equal(peer([timer, ...agents], timer, provider), null)
for (const source of [timer, recording, music])
    assert.equal(lead([codex, editor, source], provider), source)
for (const row of [timer, recording, music]) assert.equal(layout([row]).first, -1)
for (const row of [codex, editor, build]) assert.equal(layout([row]).first, 1)

// Separate ongoing activities leave the clock in the center. A single
// agent strip and interruptions that need a response retain the foreground.
assert.equal(foreground(agents, codex, provider), codex)
assert.equal(foreground([pending, timer], pending, provider), pending)
for (const rows of [[codex, timer], [timer, editor], [codex, build], [build, editor]]) {
    assert.equal(foreground(rows, rows[0], provider), null)
    const result = layout(rows)
    assert.equal(result.first, -result.peer)
    if (rows.includes(timer) || rows.includes(codex)) assert.equal(result.first, -1)
    assert.equal(result.hidden, 0)
}

// Two sessions in the same app must still have distinct click targets.
const grouped = layout(agents)
assert.deepEqual(ids(grouped), ["one", "two", "three"])
assert.equal(grouped.first, 0)
assert.equal(grouped.peer, 0)
assert.equal(grouped.group, 1)
const older = { ...editor, id: "older", started: 100 }
const newer = { ...editor, id: "newer", started: 110 }
assert.equal(lead([newer, older], provider), older)
assert.equal(lead([older, newer], provider), older)
assert.equal(peer([timer, newer, older], timer, provider), older)
const urgent = { ...editor, urgency: 2 }
const auth = { id: "auth", kind: "auth", phase: "waiting" }
for (const row of [urgent, auth, { ...recording, phase: "saving" }])
    assert.equal(foreground([row, timer, codex], row, provider), row)
const wideJob = plan([build, ...agents], build, provider, slotWidth, 110, 110, 130, 74, 38, 5, [])
assert.equal(wideJob.group, 1)
assert.equal(wideJob.hidden, 2)
assert.equal(wideJob.more, -1)
const mixed = layout([...agents, music, editor])
assert.equal(mixed.first, -1)
assert.equal(mixed.group, 1)
assert.deepEqual(ids(mixed), ["one", "two", "three"])
assert.equal(mixed.hidden, 0)
assert.equal(mixed.more, 0)
assert.ok(mixed.extras[0])

// New progress reorders the snapshot, but the same buttons stay under the pointer.
const archive = { ...editor, id: "archive", started: 120, source: { app: "Archive" } }
const jobs = [timer, codex, claude, archive, older, newer]
const refreshed = [newer, archive, codex, timer, older, claude].map((row, index) =>
    ({ ...row, updated: 500 - index, value: row.kind === "progress" ? 75 : row.value }))
const extraIds = rows => Array.from(extraRows(rows), row => row.id)
assert.deepEqual(extraIds(jobs), ["older", "newer", "archive"])
assert.deepEqual(extraIds(refreshed), extraIds(jobs))
assert.deepEqual(extraIds([timer, newer, older, archive]), ["newer", "archive"])
assert.deepEqual(extraIds([timer, newer, codex, older]), ["older", "newer"])
const varying = [51, 115, 87]
const full = layout(jobs, 480, 480, varying)
assert.equal(full.hidden, 0)
assert.deepEqual(layout(refreshed, 480, 480, varying).extras, full.extras)

// At one edge, allow both chips on the same side if the gap fits.
const pairWidth = firstWidth + gap + peerWidth
const archiving = [timer, codex, claude, archive]
const stripWidth = groupWidth([codex, claude])
// A greedy split of the two shorter buttons would strand the wide one.
const split = layout(jobs, firstWidth + 110, stripWidth + 110, [50, 50, 105])
assert.equal(split.hidden, 0)
assert.equal(split.extras[0].side, split.extras[1].side)
assert.notEqual(split.extras[0].side, split.extras[2].side)
// Archive used to disappear into "+1" even with room next to the timer.
const exact = layout(archiving, pairWidth, stripWidth)
assert.equal(exact.first, -1)
assert.equal(exact.group, 1)
assert.equal(exact.extras[0].side, -1)
assert.equal(exact.extras[0].offset, firstWidth + gap)
assert.equal(exact.hidden, 0)
assert.equal(exact.more, 0)
const short = layout(archiving, pairWidth - 1, stripWidth)
assert.equal(short.hidden, 1)
assert.equal(short.extras[0], null)
assert.equal(short.more, -1)
assert.equal(short.moreOffset, firstWidth + gap)

const edgeWidth = varying.reduce((width, value) => width + gap + value, firstWidth + gap + stripWidth)
for (const side of [-1, 1]) {
    const pair = layout([timer, codex], side < 0 ? pairWidth : 0, side > 0 ? pairWidth : 0)
    assert.equal(pair.first, side)
    assert.equal(pair.peer, side)
    const onEdge = width => layout(jobs, side < 0 ? width : 0, side > 0 ? width : 0, varying)
    const edge = onEdge(edgeWidth)
    assert.equal(edge.hidden, 0)
    let offset = firstWidth + gap + stripWidth + gap
    for (const [index, width] of varying.entries()) {
        assert.equal(edge.extras[index].side, side)
        assert.equal(edge.extras[index].offset, offset)
        offset += width + gap
    }
    assert.equal(onEdge(edgeWidth - 1).hidden, 1)
}
assert.equal(layout(agents, 0, groupWidth(agents)).group, 1)
// An expanded main panel can extend past the nearer edge of a small output.
assert.equal(layout(jobs, -50, edgeWidth, varying).more, 0)
const many = Array.from({ length: 12 }, (_, id) => ({ ...codex, id: String(id) }))
const partial = layout(many, countWidth, groupWidth(many.slice(0, 2)))
assert.deepEqual(ids(partial), ["0", "1"])
assert.equal(partial.group, 1)
assert.equal(partial.more, -1)
assert.equal(partial.hidden, 10)
const narrow = layout(agents, countWidth, 0)
assert.equal(narrow.hidden, agents.length)
assert.equal(narrow.more, -1)

// Test both side budgets independently, including exact fits and one pixel short.
const budgets = [0, countWidth, firstWidth, peerWidth, firstWidth + gap + countWidth,
    pairWidth, stripWidth, groupWidth(agents), groupWidth([codex, pending, progress]), edgeWidth, 480]
    .flatMap(width => width ? [width - 1, width] : [0])
const downloads = Array.from({ length: 12 }, (_, index) =>
    ({ ...archive, id: "download-" + index, started: index + 1 }))
for (const rows of [[], [timer], [codex], [timer, codex], [build, editor], [timer, build, editor],
    agents, many, [codex, pending, progress, editor], [music, ...agents, editor],
    archiving, jobs, [timer, codex, ...downloads], downloads]) {
    const widths = rows === jobs ? varying : standardWidths(rows)
    for (const left of budgets) for (const right of budgets) {
        const result = layout(rows, left, right, widths)
        const message = JSON.stringify({ rows: rows.map(row => row.id), left, right, result })
        const inner = [[result.first, firstWidth], [result.peer, peerWidth], [result.group, groupWidth(result.agents)]]
        assert.ok(inner.every(([side]) => [-1, 0, 1].includes(side)), message)
        assert.ok([-1, 0, 1].includes(result.more), message)
        assert.ok(Number.isFinite(result.moreOffset) && result.moreOffset >= 0, message)
        assert.equal(result.extras.length, widths.length, message)
        assert.ok(result.extras.every(entry => entry === null || [-1, 1].includes(entry.side)), message)
        for (const [side, space] of [[-1, left], [1, right]]) {
            let used = 0
            const nextOffset = () => used ? used + gap : 0
            for (const [position, width] of inner)
                if (position === side) used = nextOffset() + width
            for (const [index, entry] of result.extras.entries()) {
                if (entry?.side !== side) continue
                assert.equal(entry.offset, nextOffset(), message)
                used = entry.offset + widths[index]
            }
            if (result.more === side) {
                assert.equal(result.moreOffset, nextOffset(), message)
                used = result.moreOffset + countWidth
            }
            assert.ok(used <= space, message)
        }
        assert.equal(!!result.group, result.agents.length > 0, message)
        assert.notEqual(result.agents.length, 1, message)
        assert.ok(result.agents.every(row => rows.includes(row) && provider(row)), message)
        assert.equal(new Set(ids(result)).size, result.agents.length, message)
        assert.ok(!result.group || !result.peer, message)
        assert.ok(!result.first || !result.agents.includes(lead(rows, provider)), message)
        assert.equal(!!result.more, result.hidden > 0 && Math.max(left, right) >= countWidth, message)
        const visible = Number(!!result.first) + Number(!!result.peer)
            + result.agents.length + result.extras.filter(Boolean).length
        assert.equal(visible + result.hidden, rows.length, message)
    }
}
console.log("Tide agent icons, labels, activity ordering, chip offsets and overflow OK")
