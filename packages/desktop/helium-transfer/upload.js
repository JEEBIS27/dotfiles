// This isolated world is created only after the user clicks the extension.
(() => {
    if (globalThis.stopTideUpload) {
        globalThis.stopTideUpload();
        return;
    }
    const watched = new Map();
    const finished = new WeakSet();
    let serial = 0;
    let timer;
    let channel;
    const selector = "progress, [role=progressbar]";
    const send = (meter, state, percent = null) => {
        if (!channel) connect();
        channel.postMessage({meter, state, percent});
    };
    function connect() {
        channel = chrome.runtime.connect({name: "upload"});
        channel.onDisconnect.addListener(() => {
            void chrome.runtime.lastError;
            channel = null;
            watched.clear();
        });
    }
    function inspect(node) {
        // Read the progress element, never form entries, messages or file inputs.
        const label = node.getAttribute("aria-label") || "";
        const explicit = node.hasAttribute("data-tide-upload");
        if (node.hidden || node.getAttribute("aria-hidden") === "true") return null;
        if (!explicit && !/(?:\bupload(?:ing|s)?\b|アップロード|送信中)/i.test(label)) return null;
        const status = node.getAttribute("aria-valuetext") || label;
        const value = node.getAttribute("aria-valuenow") ?? node.getAttribute("value");
        const min = Number(node.getAttribute("aria-valuemin") || 0);
        const max = Number(node.getAttribute("aria-valuemax") ?? node.getAttribute("max")
            ?? (node.localName === "progress" ? 1 : 100));
        const ratio = (Number(value) - min) / (max - min);
        const percent = value !== null && max > min && Number.isFinite(ratio) && ratio >= 0
            ? Math.min(100, Math.floor(ratio * 100)) : null;
        let state = explicit ? node.dataset.state : "";
        if (state === "idle") return null;
        if (!state && /^(upload complete|アップロード完了)$/i.test(status)) state = "complete";
        if (!state && /^(upload failed|アップロード失敗)$/i.test(status)) state = "failed";
        if (state === "cancelled") state = "remove";
        if (!["complete", "failed", "remove", "paused", "waiting"].includes(state))
            state = percent === 100 ? "waiting" : "running";
        return {state, percent};
    }
    function sample() {
        timer = null;
        const present = new Set();
        for (const node of document.querySelectorAll(selector)) {
            const info = inspect(node);
            if (!info) continue;
            present.add(node);
            const old = watched.get(node);
            const {state, percent} = info;
            if (["complete", "failed", "remove"].includes(state)) {
                if (old) send(old.id, state);
                watched.delete(node);
                finished.add(node);
                continue;
            }
            if (state === "running") finished.delete(node);
            if (finished.has(node) || (!old && watched.size >= 32)) continue;
            if (!old || state !== old.state || percent !== old.percent || Date.now() - old.sent > 10000) {
                const id = old?.id || ++serial;
                send(id, state, percent);
                watched.set(node, {id, state, percent, sent: Date.now()});
            }
        }
        for (const [node, old] of watched) {
            if (present.has(node)) continue;
            send(old.id, "remove");
            watched.delete(node);
        }
    }
    const observer = new MutationObserver(() => {
        if (!timer) timer = setTimeout(sample, 250);
    });
    observer.observe(document.documentElement, {
        childList: true, subtree: true, attributes: true,
        attributeFilter: ["role", "max", "value", "hidden", "aria-hidden", "aria-label", "aria-valuetext",
            "aria-valuenow", "aria-valuemin", "aria-valuemax", "data-tide-upload", "data-state"]
    });
    const pulse = setInterval(sample, 11000);
    function stop() {
        observer.disconnect();
        clearInterval(pulse);
        clearTimeout(timer);
        channel?.disconnect();
        window.removeEventListener("pagehide", stop);
        delete globalThis.stopTideUpload;
    }
    window.addEventListener("pagehide", stop);
    globalThis.stopTideUpload = stop;
    connect();
    sample();
})();
