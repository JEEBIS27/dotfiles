// CHROME=/path/to/chromium node scripts/check-phone-push-ui.cjs
// Localhost only. Register the real worker, fake the subscription and never
// ask the browser to show a notification or connect to a push service.
const assert = require("node:assert/strict");
const {once} = require("node:events");
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const {setTimeout: delay} = require("node:timers/promises");
const vm = require("node:vm");
const {withBrowser} = require("./check-phone-ui.cjs");

const assets = path.resolve(__dirname, "../packages/phone-approval/static");
const publicKey = Buffer.alloc(65, 4).toString("base64url");
const endpoint = "https://fcm.googleapis.com/wp/mock-ui-only";

async function checkWorker() {
    const events = {}, shown = [], opened = [];
    const home = "https://desktop.example.ts.net/";
    const self = {
        location: new URL(home + "sw.js"),
        addEventListener(type, handler) { events[type] = handler; },
        registration: {async showNotification(title, options) { shown.push({title, options}); }},
        clients: {async openWindow(url) { opened.push(url); }}
    };
    vm.runInNewContext(fs.readFileSync(path.join(assets, "sw.js"), "utf8"), {self, URL});
    async function dispatch(type, data) {
        const tasks = [];
        events[type]({...data, waitUntil(task) { tasks.push(task); }});
        assert.ok(tasks.length);
        await Promise.all(tasks);
    }
    await dispatch("push", {data: null});
    await dispatch("push", {data: {text: () => "private operation"}});
    assert.equal(shown.length, 2);
    assert.deepEqual(shown[0], shown[1]);
    const {title, options} = shown[0];
    assert.equal(title, "Jeebis Remote");
    assert.equal(options.body, "PC で承認待ちの操作があります。");
    assert.ok(options.tag && options.renotify);
    assert.equal(options.actions, undefined);
    assert.equal(options.data, undefined);
    assert.deepEqual(opened, []);
    let closed = false;
    await dispatch("notificationclick", {
        notification: {data: {url: "https://ignored.invalid/#ticket"}, close() { closed = true; }}
    });
    assert.ok(closed);
    assert.deepEqual(opened, [home]);
}

// Installed by CDP before the application runs, inside a disposable profile.
function mockPush(endpoint) {
    const state = window.mock = {permission: "default", decision: "granted",
        prompts: 0, subscribed: 0, removed: 0};
    Object.defineProperty(Notification, "permission", {get: () => state.permission});
    Notification.requestPermission = async () => {
        state.prompts++;
        state.userInitiated = navigator.userActivation.isActive;
        return state.permission = state.decision;
    };
    let current;
    PushManager.prototype.getSubscription = async () => current || null;
    PushManager.prototype.subscribe = async options => {
        state.subscribed++;
        state.visibleOnly = options.userVisibleOnly;
        state.vapid = [...new Uint8Array(options.applicationServerKey)];
        current = {
            endpoint, options,
            async unsubscribe() {
                state.removed++;
                current = null;
                return true;
            }
        };
        return current;
    };
}

async function checkUI() {
    const files = {"/": ["index.html", "text/html"], "/app.js": ["app.js", "text/javascript"],
        "/style.css": ["style.css", "text/css"], "/sw.js": ["sw.js", "text/javascript"]};
    const posts = [];
    let origin, failure, enabled = false, status = {phase: "idle"};
    const server = http.createServer(async (req, res) => {
        const reply = (data, code = 200) => {
            res.writeHead(code, {"Content-Type": "application/json"});
            res.end(JSON.stringify(data));
        };
        try {
            res.setHeader("Cache-Control", "no-store");
            res.setHeader("Content-Security-Policy",
                "default-src 'none'; connect-src 'self'; script-src 'self'; style-src 'self'; worker-src 'self'");
            if (Object.hasOwn(files, req.url)) {
                const [file, mime] = files[req.url];
                res.writeHead(200, {"Content-Type": mime + ";charset=utf-8"});
                return res.end(fs.readFileSync(path.join(assets, file)));
            }
            if (!req.url.startsWith("/api/")) return reply({}, 404);
            assert.equal(req.headers.authorization, undefined);
            if (req.headers.cookie !== "paired=demo") return reply({}, 403);
            // Older/temporarily unavailable dashboards must not block approval or push.
            if (req.url === "/api/remote" && req.method === "GET") return reply({}, 404);
            if (req.url === "/api/status") return reply(status);
            assert.equal(req.url, "/api/push");
            if (req.method === "GET") return reply({enabled, publicKey});
            assert.equal(req.method, "POST");
            assert.equal(req.headers.origin, origin);
            assert.equal(req.headers["content-type"], "application/json");
            const body = JSON.parse(Buffer.concat(await Array.fromAsync(req)).toString());
            assert.deepEqual(body, {endpoint: enabled ? null : endpoint});
            posts.push(body);
            enabled = body.endpoint !== null;
            reply({enabled});
        } catch (error) {
            failure = error;
            reply({}, 500);
        }
    });
    server.listen(0, "127.0.0.1");
    await once(server, "listening");
    origin = "http://localhost:" + server.address().port;
    try {
        await withBrowser(async ({cdp, open, evaluate, wait, click, viewport}) => {
            const button = 'document.querySelector("#push-toggle")';
            const hidden = 'document.querySelector("#push-settings").hidden';
            const ready = "!" + hidden + " && !" + button + ".disabled";
            async function shot(name) {
                if (!process.env.PHONE_TEST_SHOTS) return;
                await delay(450);
                const {data} = await cdp("Page.captureScreenshot", {format: "png", captureBeyondViewport: false});
                fs.writeFileSync(path.join(process.env.PHONE_TEST_SHOTS, "push-" + name + ".png"), Buffer.from(data, "base64"));
            }
            await cdp("Page.addScriptToEvaluateOnNewDocument", {
                source: "(" + mockPush.toString() + ")(" + JSON.stringify(endpoint) + ")"
            });
            await open(origin);
            await wait('document.body.dataset.phase === "error"');
            assert.ok(await evaluate(hidden));
            await cdp("Network.setCookie", {url: origin, name: "paired", value: "demo", httpOnly: true, sameSite: "Strict"});
            await open(origin);
            await wait(ready);
            assert.equal(await evaluate("mock.prompts + mock.subscribed"), 0);
            assert.equal(await evaluate(button + '.getAttribute("aria-pressed")'), "false");
            await shot("idle");
            await click("#push-toggle");
            await wait(ready + " && " + button + '.getAttribute("aria-pressed") === "true"');
            assert.equal(await evaluate("mock.prompts"), 1);
            assert.ok(await evaluate("mock.userInitiated && mock.visibleOnly && mock.subscribed === 1"));
            assert.deepEqual(await evaluate("mock.vapid"), [...Buffer.from(publicKey, "base64url")]);
            assert.equal(await evaluate("(async () => (await navigator.serviceWorker.ready).active.scriptURL)()"), origin + "/sw.js");
            assert.deepEqual(posts, [{endpoint}]);
            assert.ok(!await evaluate('document.body.innerText.includes("fcm.googleapis.com")'));
            await shot("enabled");
            await click("#push-toggle");
            await wait(ready + " && " + button + '.getAttribute("aria-pressed") === "false"');
            assert.equal(await evaluate("mock.removed"), 1);
            assert.deepEqual(posts, [{endpoint}, {endpoint: null}]);

            await viewport(320, 640);
            await cdp("Emulation.setEmulatedMedia", {features: [
                {name: "prefers-color-scheme", value: "dark"}, {name: "prefers-reduced-motion", value: "reduce"}]});
            await open(origin);
            await wait(ready);
            await evaluate('mock.decision = "denied"');
            await click("#push-toggle");
            await wait('mock.prompts === 1 && document.querySelector("#push-toggle").disabled');
            assert.match(await evaluate('document.querySelector("#push-status").textContent'), /Chrome.*許可/);
            assert.equal(await evaluate("mock.subscribed"), 0);
            assert.equal(posts.length, 2);
            assert.ok(await evaluate("document.documentElement.scrollWidth <= innerWidth"));
            await shot("denied");
            status = {phase: "pending", title: "動作確認", details: ["テスト"], id: "mock", seconds: 90};
            await open(origin);
            await wait('document.body.dataset.phase === "pending"');
            assert.ok(await evaluate(hidden));
            assert.ok(await evaluate('!document.querySelector("#approve").disabled'));
        });
    } finally {
        server.close();
        server.closeAllConnections();
        if (failure) throw failure;
    }
}

checkWorker().then(checkUI).then(() => {
    console.log("PASS private notification, click destination, Chrome opt-in, unsubscribe and denied permission");
}).catch(error => {
    console.error(error);
    process.exitCode = 1;
});
