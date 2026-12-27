// Hooks, MCP and Herdr use different IDs and can share the same terminal.
// Match the sending app only. Never infer a provider from the task text.
function provider(row) {
    if (!["working", "progress", "needs", "done"].includes(row?.kind)) return ""
    return iconFor(row.source?.app)
}

function iconFor(name) {
    const app = String(name || "").trim().toLowerCase().replace(/[-_ ]+/g, " ")
    switch (app) {
    case "codex": case "codex cli": case "openai codex": return "codex"
    case "claude": case "claude code": return "claude"
    case "gemini": case "gemini cli": case "google gemini": return "gemini"
    case "antigravity": case "antigravity ide": case "antigravity cli":
    case "google antigravity": return "antigravity"
    default: return ""
    }
}

function brief(row) {
    if (!provider(row)) return false
    return (row.kind === "working" && row.title === "Working" && row.value == null)
        || (row.kind === "done" && (row.title === "Completed" || row.title === "Failed"))
}

function compactTitle(row) {
    if (row.kind === "working" && row.title === "Working") return "作業中"
    if (row.kind === "needs" && row.title === "Needs you") return row.body || "確認待ち"
    if (row.kind === "done" && row.title === "Completed") return "完了"
    if (row.kind === "done" && row.title === "Failed") return "失敗"
    return row.title || ""
}

// A single unmeasured work indicator is shared by neighboring icons.
// Other states retain their own mark beside the icon.
function plainWork(row) {
    return (row?.kind === "working" || row?.kind === "progress") && row.value == null
}

function slotWidth(row) {
    return plainWork(row) ? 32 : 56
}
