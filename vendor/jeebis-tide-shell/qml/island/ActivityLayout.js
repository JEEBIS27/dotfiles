// Ranking decides what can interrupt the center. Placement only considers
// the role of the remaining activities, never an app name or title.
function ongoing(row) {
    return row && !row.token && row.category !== "privacy" && row.category !== "call"
        && row.mode !== "priority" && row.urgency !== 2
        && (["timer", "music", "working", "progress"].includes(row.kind)
            || (row.kind === "record" && row.phase === "recording"))
}

function foreground(rows, front, provider) {
    if (!ongoing(front)) return front
    // Keep the clock between independent activities. Multiple conversations
    // in a single strip still count as one activity here.
    return rows.some(row => row.id !== front.id && ongoing(row)
        && !(provider(front) && provider(row))) ? null : front
}

// Progress updates re-sort the broker snapshot. An existing job must not
// change sides under the pointer just because it reported another percent.
function firstJob(rows, provider) {
    let first = null
    for (const row of rows) {
        if (provider(row)) continue
        if (!first) first = row
        else if (ongoing(first) && ongoing(row)) {
            const age = (row.started || 0) - (first.started || 0)
            if (age < 0 || (age === 0 && row.id < first.id)) first = row
        }
    }
    return first
}

function lead(rows, provider) {
    return rows.find(row => row.category === "privacy")
        || rows.find(row => row.kind === "auth")
        || rows.find(row => row.kind === "timer")
        || rows.find(row => row.kind === "record")
        || rows.find(row => row.kind === "music")
        || rows.find(row => row.calendarStart)
        || firstJob(rows, provider) || rows[0] || null
}

function peer(rows, first, provider) {
    if (!first || provider(first)) return null
    const agents = rows.filter(provider)
    if (agents.length > 1) return null
    return agents[0] || firstJob(rows.filter(row => row.id !== first.id), provider)
}

function preferredSide(row) {
    return ["timer", "record", "music"].includes(row.kind)
        || row.calendarStart || row.category === "privacy" ? -1 : 1
}

// Hold each extra button in the same slot while independent jobs report
// progress. The two inner controls and the agent strip already have slots.
function extras(rows, first, provider) {
    if (!first) return []
    const other = peer(rows, first, provider)
    return rows.filter(row => row.id !== first.id && row.id !== other?.id && !provider(row))
        .sort((a, b) => (a.started || 0) - (b.started || 0) || a.id.localeCompare(b.id))
}

// Prefer the shorter side, but leave room for later, wider buttons. Only
// revisit a placement when the next button would otherwise be hidden.
function fitAll(left, right, l, r, widths, gap) {
    const end = w => w ? w + gap : 0
    const needed = widths.reduce((sum, width) => sum + width + gap, 0)
    const free = (room, used) => Math.max(0, room - used + (used ? 0 : gap))
    if (needed > free(left, l) + free(right, r)) return null
    const seen = widths.map(() => new Set())
    const slots = []
    function place(i, a, b) {
        if (i === widths.length) return true
        const key = a + "," + b
        if (seen[i].has(key)) return false
        seen[i].add(key)
        const shorter = a < b ? -1 : 1
        for (const side of [shorter, -shorter]) {
            const offset = end(side < 0 ? a : b)
            const edge = offset + widths[i]
            if (edge > (side < 0 ? left : right)) continue
            slots[i] = {side, offset}
            if (place(i + 1, side < 0 ? edge : a, side < 0 ? b : edge)) return true
        }
        return false
    }
    return place(0, l, r) ? slots : null
}

// Try the full row before reserving any width for the list button. When
// space runs out, try reserving the count on each side and keep the most jobs.
function extend(left, right, l, r, widths, hidden, countWidth, gap) {
    if (hidden === widths.length) {
        if (!hidden) return {extras: [], hidden: 0, more: 0, moreOffset: 0}
        const all = fitAll(left, right, l, r, widths, gap)
        if (all) return {extras: all, hidden: 0, more: 0, moreOffset: 0}
    }
    const room = { "-1": left, "1": right }
    let best = null
    for (const reserve of [-1, 1]) {
        const used = { "-1": l, "1": r }
        const end = dir => used[dir] ? used[dir] + gap : 0
        if (end(reserve) + countWidth > room[reserve]) continue
        const slots = []
        let remaining = hidden
        for (const width of widths) {
            const shorter = used[-1] < used[1] ? -1 : 1
            let slot = null
            for (const dir of [shorter, -shorter]) {
                const offset = end(dir)
                if (offset + width + (dir === reserve ? countWidth + gap : 0) > room[dir]) continue
                slot = {side: dir, offset}
                used[dir] = offset + width
                remaining--
                break
            }
            slots.push(slot)
        }
        const moreOffset = end(reserve)
        if (!best || remaining < best.hidden || (remaining === best.hidden && moreOffset < best.moreOffset))
            best = {extras: slots, hidden: remaining, more: reserve, moreOffset}
    }
    return best
}

// Side values are -1 (left), 1 (right), or 0 (not drawn). Measure the
// buttons themselves. Fit both sides before stacking against a screen edge.
function plan(rows, first, provider, slotWidth, left, right, firstWidth, peerWidth, countWidth, gap, extraWidths = []) {
    const empty = {first: 0, peer: 0, group: 0, more: 0, moreOffset: 0, extras: extraWidths.map(() => null), agents: [], hidden: rows.length}
    if (!first || !rows.some(row => row.id === first.id)) return empty
    const agents = rows.filter(provider)
    const grouped = agents.length > 1
    const agentFirst = !!provider(first)
    const other = peer(rows, first, provider)
    const preferred = preferredSide(first)
    // With two jobs, keep the agent strip on the right. A second status
    // (e.g. playback beside a timer) takes the unoccupied side.
    const side = !agentFirst && agents.length ? -1 : preferred

    function fit(showFirst, showPeer, count, groupWidth) {
        const a = showFirst ? firstWidth : 0
        const b = count ? groupWidth : showPeer ? peerWidth : 0
        const hidden = rows.length - Number(showFirst) - Number(showPeer) - count
        const start = showFirst ? side : showPeer ? -preferredSide(other) : -1
        let best = null
        for (const [s, t] of [[start, -start], [-start, start], [start, start], [-start, -start]]) {
            const used = dir => (s === dir ? a : 0) + (t === dir ? b : 0)
                + (a && b && s === t && s === dir ? gap : 0)
            const l = used(-1), r = used(1)
            if (l > Math.max(0, left) || r > Math.max(0, right)) continue
            const outer = extend(left, right, l, r, extraWidths, hidden, countWidth, gap)
            if (!outer || (best && best.hidden <= outer.hidden)) continue
            best = Object.assign(outer, {first: showFirst ? s : 0, peer: showPeer ? t : 0, group: count ? t : 0,
                agents: agents.slice(0, count)})
            if (!best.hidden) break
        }
        return best
    }

    if (grouped) {
        let width = 38 // strip insets and list button
        let best = null, groupOnly = null
        for (let i = 0; i < agents.length; ++i) {
            width += slotWidth(agents[i])
            if (width > Math.max(left, right)) break
            if (i === 0) continue
            best = fit(!agentFirst, false, i + 1, width) || best
            if (!best && !agentFirst) groupOnly = fit(false, false, i + 1, width) || groupOnly
        }
        if (best) return best
        if (groupOnly && firstWidth > Math.max(left, right)) return groupOnly
    }
    return (other && fit(true, true, 0, 0)) || fit(true, false, 0, 0)
        || (other && fit(false, true, 0, 0)) || fit(false, false, 0, 0) || empty
}
