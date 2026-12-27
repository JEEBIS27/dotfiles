// Broker arrays arrive in priority order. Keep a conversation's slot while
// it temporarily moves to the foreground or is hidden by the overflow count.
function retain(previous, active) {
    const remaining = new Set(active)
    const kept = previous.filter(id => remaining.delete(id))
    return kept.concat(Array.from(remaining))
}

// Move the existing delegate with its key, retaining focus and press state.
// Each snapshot contains at most one row per activity ID.
function reconcile(model, ids) {
    const wanted = new Set(ids)
    for (let i = model.count - 1; i >= 0; --i)
        if (!wanted.has(model.get(i).activityId)) model.remove(i)
    for (let i = 0; i < ids.length; ++i) {
        let j = i
        while (j < model.count && model.get(j).activityId !== ids[i]) ++j
        if (j === model.count) model.insert(i, {activityId: ids[i]})
        else if (j !== i) model.move(j, i, 1)
    }
}
