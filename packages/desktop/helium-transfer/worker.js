"use strict";

// IDs live only in this worker. Browser IDs, sites and filenames stay here.
let serial = 0;
const transfers = new Map();
let nativePort;
let idle;
let retryAfter = 0;

function publish(id, kind, state, percent = null) {
    const terminal = ["complete", "failed", "remove"].includes(state);
    const previous = transfers.get(id);
    if (terminal) transfers.delete(id);
    else transfers.set(id, {kind, state, percent, sent: previous?.sent || 0});
    const now = Date.now();
    if (previous && previous.state === state && previous.percent === percent
            && now - previous.sent < 10000) return;

    clearTimeout(idle);
    if (!nativePort) {
        if (now < retryAfter) return;
        const port = chrome.runtime.connectNative("net.jeebis.tide");
        nativePort = port;
        port.onDisconnect.addListener(() => {
            // A missing or disabled host must not interrupt downloads.
            void chrome.runtime.lastError;
            if (nativePort !== port) return;
            nativePort = undefined;
            retryAfter = Date.now() + 5000;
            for (const item of transfers.values()) item.sent = 0;
        });
    }
    nativePort.postMessage({id, kind, state, percent});
    if (!terminal) transfers.get(id).sent = now;
    if (!transfers.size) {
        idle = setTimeout(() => {
            nativePort?.disconnect();
            nativePort = undefined;
        }, 3000);
    }
}

const downloads = new Map();
const revisions = new Map();
let poll;
function update(item) {
    if (!item || item.incognito) return;
    const previous = downloads.get(item.id);
    if (!previous && item.state !== "in_progress") return;
    const id = previous || ++serial;
    if (item.state === "in_progress") {
        downloads.set(item.id, id);
        const fraction = item.totalBytes > 0 && item.bytesReceived >= 0
            ? Math.min(99, Math.floor(item.bytesReceived * 100 / item.totalBytes)) : null;
        publish(id, "down", item.paused ? "paused" : "running", fraction);
        if (!poll) poll = setInterval(sample, 750);
    } else {
        const state = item.state === "complete" ? "complete"
            : item.error === "USER_CANCELED" ? "remove" : "failed";
        finish(item.id, state);
    }
}

function finish(downloadId, state) {
    const id = downloads.get(downloadId);
    downloads.delete(downloadId);
    revisions.delete(downloadId);
    if (id) publish(id, "down", state);
    if (!downloads.size) {
        clearInterval(poll);
        poll = undefined;
    }
}

async function refresh(downloadId) {
    const ticket = {};
    revisions.set(downloadId, ticket);
    try {
        const [item] = await chrome.downloads.search({id: downloadId});
        if (revisions.get(downloadId) !== ticket) return;
        if (item) update(item);
        else finish(downloadId, "remove");
    } finally {
        if (revisions.get(downloadId) === ticket) revisions.delete(downloadId);
    }
}

function sample() {
    // onChanged deliberately excludes bytesReceived. Query running jobs only.
    for (const id of downloads.keys()) {
        if (!revisions.has(id)) refresh(id);
    }
}

chrome.downloads.onCreated.addListener(update);
chrome.downloads.onChanged.addListener(delta => {
    if (downloads.has(delta.id) || delta.state?.current === "in_progress")
        refresh(delta.id);
});
chrome.downloads.onErased.addListener(id => finish(id, "remove"));
chrome.downloads.search({state: "in_progress"}).then(items => {
    // Read a fresh snapshot so an already completed job cannot be revived.
    for (const item of items) if (!item.incognito && !downloads.has(item.id)) refresh(item.id);
});

chrome.action.onClicked.addListener(async tab => {
    if (tab.incognito || !tab.id || !/^https?:\/\//.test(tab.url || "")) return;
    try {
        await chrome.scripting.executeScript({target: {tabId: tab.id}, files: ["upload.js"]});
    } catch {
        // A protected document or closed tab cannot be monitored.
        await chrome.action.setBadgeText({tabId: tab.id, text: "!"}).catch(() => {});
    }
});

chrome.runtime.onConnect.addListener(port => {
    const sender = port.sender;
    if (port.name !== "upload" || !sender?.tab?.id || sender.tab.incognito
            || sender.frameId !== 0 || !/^https?:\/\//.test(sender.url || "")) {
        port.disconnect();
        return;
    }
    const tabId = sender.tab.id;
    const meters = new Map();
    chrome.action.setBadgeText({tabId, text: "↑"}).catch(() => {});
    port.onMessage.addListener(({meter, state, percent}) => {
        if (!Number.isSafeInteger(meter) || meter <= 0
                || !["running", "paused", "waiting", "complete", "failed", "remove"].includes(state)
                || (percent !== null && (!Number.isInteger(percent) || percent < 0 || percent > 100))) return;
        if (!meters.has(meter)) {
            if (meters.size >= 32 || ["complete", "failed", "remove"].includes(state)) return;
            meters.set(meter, ++serial);
        }
        publish(meters.get(meter), "up", state, percent);
        if (["complete", "failed", "remove"].includes(state)) meters.delete(meter);
    });
    port.onDisconnect.addListener(() => {
        for (const id of meters.values()) publish(id, "up", "remove");
        chrome.action.setBadgeText({tabId, text: ""}).catch(() => {});
    });
});
