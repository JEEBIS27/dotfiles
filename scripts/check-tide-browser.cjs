// Exercise the extension code itself against an in-memory Chrome event bus.
const fs = require("node:fs"), path = require("node:path"), vm = require("node:vm");
const assert = require("node:assert/strict");
const root = path.join(__dirname, "../packages/desktop/helium-transfer");
const read = name => fs.readFileSync(path.join(root, name), "utf8");
const event = () => ({addListener(fn) { this.emit = fn; }});
const items = new Map(), results = [], injected = [];
const downloads = {
    onCreated: event(), onChanged: event(), onErased: event(),
    search: async q => q.state ? [] : items.has(q.id) ? [items.get(q.id)] : []
};
const chrome = {
    downloads,
    runtime: {
        onConnect: event(),
        connectNative(name) {
            assert.equal(name, "net.jeebis.tide");
            return {onDisconnect: event(), postMessage: msg => results.push(msg)};
        }
    },
    action: {onClicked: event(), setBadgeText: async () => {}},
    scripting: {executeScript: async args => injected.push(args)}
};
const timers = {
    setInterval: () => 1, clearInterval: () => {}, setTimeout: () => 1, clearTimeout: () => {}
};
const worker = vm.createContext({chrome, ...timers});
vm.runInContext(read("worker.js"), worker);
const turn = () => new Promise(resolve => setImmediate(resolve));
const change = async (id, state, details = {}) => {
    items.set(id, {id, state, ...details});
    downloads.onChanged.emit({id, state: {current: state}});
    await turn();
};
async function main() {
    await turn();
    downloads.onCreated.emit({id: 3, state: "in_progress", incognito: true});
    assert.equal(results.length, 0);
    downloads.onCreated.emit({id: 1, state: "in_progress", url: "secret", filename: "secret",
        bytesReceived: 10, totalBytes: -1});
    assert.equal(results[0].percent, null);
    await change(1, "in_progress", {bytesReceived: 40, totalBytes: 100});
    assert.equal(results.at(-1).percent, 40);
    await change(1, "in_progress", {paused: true});
    assert.equal(results.at(-1).state, "paused");
    await change(1, "in_progress", {bytesReceived: 100, totalBytes: 100});
    assert.equal(results.at(-1).percent, 99);
    await change(1, "complete");
    assert.equal(results.at(-1).state, "complete");
    assert.equal(new Set(results.map(v => v.id)).size, 1);
    await change(2, "in_progress");
    await change(2, "interrupted", {error: "NETWORK_FAILED"});
    assert.equal(results.at(-1).state, "failed");
    await change(2, "in_progress");
    await change(2, "interrupted", {error: "USER_CANCELED"});
    assert.equal(results.at(-1).state, "remove");
    await change(7, "in_progress");
    downloads.onErased.emit(7);
    assert.equal(results.at(-1).state, "remove");
    const tab = {id: 8, url: "https://private.invalid/"};
    await chrome.action.onClicked.emit({...tab, incognito: true});
    await chrome.action.onClicked.emit({...tab, url: "file:///not-a-site"});
    assert.equal(injected.length, 0);
    await chrome.action.onClicked.emit(tab);
    assert.equal(injected[0].target.tabId, 8);
    const base = results.length;
    const meter = {localName: "progress", dataset: {state: "idle"}, attrs: {"data-tide-upload": "", max: 100, value: 0},
        getAttribute(name) {return this.attrs[name] == null ? null : String(this.attrs[name]);},
        hasAttribute(name) {return name in this.attrs;}};
    const nodes = [meter, {...meter, attrs: {"aria-label": "Video position", value: 75, max: 100}}];
    let check;
    const page = vm.createContext({
        ...timers, window: {addEventListener() {}, removeEventListener() {}},
        document: {querySelectorAll: () => nodes},
        MutationObserver: class {observe() {} disconnect() {}},
        setInterval: fn => {check = fn; return 1;},
        chrome: {runtime: {connect({name}) {
            const port = {name, sender: {tab, frameId: 0, url: tab.url},
                onMessage: event(), onDisconnect: event()};
            chrome.runtime.onConnect.emit(port);
            return {onDisconnect: event(), postMessage: msg => port.onMessage.emit(msg),
                disconnect: () => port.onDisconnect.emit()};
        }}}
    });
    vm.runInContext(read("upload.js"), page);
    assert.equal(results.length, base);
    meter.dataset.state = "running";
    meter.attrs.value = 32;
    check();
    assert.equal(results.at(-1).kind, "up");
    assert.equal(results.at(-1).percent, 32);
    meter.attrs.value = 100;
    check();
    assert.equal(results.at(-1).state, "waiting");
    meter.dataset.state = "complete";
    check();
    assert.equal(results.at(-1).state, "complete");
    check();
    assert.equal(results.length, base + 3);
    meter.attrs = {"aria-label": "アップロード中", "aria-valuenow": "52", "aria-valuemax": "100"};
    check();
    assert.equal(results.at(-1).percent, 52);
    vm.runInContext(read("upload.js"), page);
    assert.equal(results.at(-1).state, "remove");
    assert.ok(!JSON.stringify(results).includes("secret"));
    assert.ok(!JSON.stringify(results).includes("private.invalid"));
    for (const msg of results) assert.deepEqual(Object.keys(msg).sort(), ["id", "kind", "percent", "state"]);
    console.log("PASS Helium download lifecycle, private mode, upload opt-in, server wait and teardown");
}
main().catch(err => {console.error(err); process.exitCode = 1;});
