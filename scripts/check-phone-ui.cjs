// CHROME=/path/to/chromium node scripts/check-phone-ui.cjs
// Local smoke test. Chromium talks over private pipes, with a disposable profile
// and a virtual authenticator. It never touches the user's keys or browser.
const assert = require("node:assert/strict");
const {spawn} = require("node:child_process");
const {once} = require("node:events");
const fs = require("node:fs");
const http = require("node:http");
const os = require("node:os");
const path = require("node:path");
const {setTimeout: delay} = require("node:timers/promises");

async function withBrowser(test) {
    const home = fs.mkdtempSync(path.join(os.tmpdir(), "island-passkey-"));
    const browser = spawn(process.env.CHROME || "chromium", [
        "--headless", "--remote-debugging-pipe", "--no-first-run", "--disable-extensions",
        "--no-default-browser-check", "--disable-gpu", "--disable-background-networking",
        "--disable-sync", "--disable-component-update", "--password-store=basic",
        "--user-data-dir=" + path.join(home, "profile"), "about:blank"
    ], {stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"], env: {
        ...process.env, HOME: home, XDG_CONFIG_HOME: home, XDG_DATA_HOME: home,
        XDG_CACHE_HOME: home, XDG_RUNTIME_DIR: home, XDG_STATE_HOME: home,
        DISPLAY: "", WAYLAND_DISPLAY: "", DBUS_SESSION_BUS_ADDRESS: "unix:path=" + home + "/disabled",
        DBUS_SYSTEM_BUS_ADDRESS: "unix:path=" + home + "/system-disabled"
    }});
    const requests = new Map();
    let serial = 0, buffer = "";
    function failAll(error) {
        for (const pending of requests.values()) pending.reject(error);
        requests.clear();
    }
    browser.on("error", failAll);
    browser.on("exit", () => failAll(new Error("Chromium exited. Set CHROME to a Chromium binary.")));
    browser.stdio[3].on("error", failAll);
    browser.stdio[4].setEncoding("utf8").on("data", block => {
        buffer += block;
        const parts = buffer.split("\0");
        buffer = parts.pop();
        for (const part of parts) {
            const {id, result, error} = JSON.parse(part);
            const pending = requests.get(id);
            if (!pending) continue;
            requests.delete(id);
            if (error) pending.reject(new Error(error.message));
            else pending.resolve(result);
        }
    });
    function send(method, params, sessionId) {
        const id = ++serial;
        return new Promise((resolve, reject) => {
            requests.set(id, {resolve, reject});
            setTimeout(() => {
                if (requests.delete(id)) reject(new Error(method + " timed out"));
            }, 15000).unref();
            browser.stdio[3].write(JSON.stringify({id, method, params, sessionId}) + "\0");
        });
    }
    try {
        const {targetId} = await send("Target.createTarget", {url: "about:blank"});
        const {sessionId} = await send("Target.attachToTarget", {targetId, flatten: true});
        const cdp = (method, params = {}) => send(method, params, sessionId);
        async function evaluate(expression) {
            const reply = await cdp("Runtime.evaluate", {expression, returnByValue: true, awaitPromise: true});
            if (reply.exceptionDetails) throw new Error("Page evaluation failed");
            return reply.result.value;
        }
        async function wait(expression) {
            for (let i = 0; i < 160; i++) {
                if (await evaluate(expression)) return;
                await delay(60);
            }
            throw new Error("Timed out waiting for the requested page state");
        }
        async function click(selector) {
            const [x, y] = await evaluate(`(() => {
                const el = document.querySelector(${JSON.stringify(selector)});
                el.scrollIntoView({block:"center"});
                const r = el.getBoundingClientRect();
                return [r.x + r.width / 2, r.y + r.height / 2];
            })()`);
            await cdp("Input.dispatchTouchEvent", {type: "touchStart", touchPoints: [{x, y}]});
            await cdp("Input.dispatchTouchEvent", {type: "touchEnd", touchPoints: []});
        }
        async function open(url) {
            // A new QR link loads a new document, even if the path is unchanged.
            await cdp("Page.navigate", {url: "about:blank"});
            await wait('location.href === "about:blank"');
            const {errorText} = await cdp("Page.navigate", {url});
            if (errorText) throw new Error("Local navigation failed " + errorText);
            await wait('location.href !== "about:blank" && document.readyState === "complete"');
        }
        const viewport = (width, height) => cdp("Emulation.setDeviceMetricsOverride",
            {width, height, deviceScaleFactor: 1, mobile: true});
        await cdp("Page.enable");
        await cdp("Emulation.setTouchEmulationEnabled", {enabled: true});
        await viewport(390, 844);
        await cdp("WebAuthn.enable");
        const {authenticatorId} = await cdp("WebAuthn.addVirtualAuthenticator", {
            options: {protocol: "ctap2", transport: "internal", hasResidentKey: true,
                hasUserVerification: true, isUserVerified: true, automaticPresenceSimulation: true}
        });
        await test({cdp, open, click, wait, evaluate, viewport, authenticatorId});
    } finally {
        if (browser.pid && browser.exitCode === null && browser.signalCode === null) {
            const closed = once(browser, "exit");
            await send("Browser.close", {}).catch(() => {});
            await closed;
        }
        fs.rmSync(home, {recursive: true, force: true, maxRetries: 3});
    }
}

module.exports = {withBrowser, check};

async function check(scenario) {
    const assets = path.resolve(__dirname, "../packages/phone-approval/static");
    const files = {"/": ["index.html", "text/html"], "/app.js": ["app.js", "text/javascript"],
        "/style.css": ["style.css", "text/css"]};
    const headers = {
        "Cache-Control": "no-store", "Referrer-Policy": "no-referrer",
        "Content-Security-Policy": "default-src 'none'; connect-src 'self'; script-src 'self'; style-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"
    };
    const pending = {
        phase: "pending", id: "test-operation", title: "NixOS の切り替えと固定先の同期",
        details: [
            "この構成のコードを管理者権限で実行し、起動先を変更します。",
            "実行前に PC が示すストアパスと照合してください。",
            "現在  /nix/store/b8174bn1v8pdm5qwkvd0kgx0k4pgms3n-nixos-system-demo-26.11.20261224",
            "反映先  /nix/store/5ni1dnnfp9sil9a1cssnkdgphjvffiwv-nixos-system-demo-26.11.20261226",
            "同期する dotfiles  1234567890 → 6c683c302b628ccab4550dd39162fc8c004ad403",
            "/etc/nixos/flake.lock  ←  /nix/store/aqf7j4908192pjid9587j2m3ipdxdp2q-flake.lock"
        ],
        seconds: 125
    };
    const challenge = Buffer.alloc(32, 13).toString("base64url");
    const qr = "demo-only-ticket";
    const calls = [];
    let status, origin, registeredId, broken = false, failure;
    const server = http.createServer(async (req, res) => {
        const reply = (data, code = 200) => {
            res.writeHead(code, {...headers, "Content-Type": "application/json"});
            res.end(JSON.stringify(data));
        };
        try {
            assert.equal(req.headers.referer, undefined);
            assert.ok(!req.url.includes(qr));
            if (files[req.url]) {
                const [file, mime] = files[req.url];
                res.writeHead(200, {...headers, "Content-Type": mime + ";charset=utf-8"});
                return res.end(fs.readFileSync(path.join(assets, file)));
            }
            if (!req.url.startsWith("/api/")) return reply({}, 404);
            calls.push(req.url);
            if (req.headers.authorization) assert.equal(req.headers.authorization, "Bearer " + qr);
            else if (req.headers.cookie !== "paired=demo") return reply({}, 401);
            // Older/temporarily unavailable dashboards must not block approval or push.
            if (req.url === "/api/remote") {
                assert.equal(req.headers.authorization, undefined);
                if (!scenario) return reply({}, 404);
                if (req.method === "GET") return reply(scenario.snapshot());
            }
            if (req.url === "/api/status") {
                assert.equal(req.method, "GET");
                return reply(status);
            }
            if (req.url === "/api/push") {
                assert.equal(req.method, "GET");
                assert.equal(req.headers.authorization, undefined);
                return reply({enabled: false, publicKey: Buffer.alloc(65, 4).toString("base64url")});
            }
            assert.equal(req.headers.origin, origin);
            assert.equal(req.method, "POST");
            assert.equal(req.headers["content-type"], "application/json");
            const body = JSON.parse(await Array.fromAsync(req).then(data => Buffer.concat(data).toString()));
            if (req.url === "/api/remote") {
                const proposal = scenario.propose(body);
                if (!proposal) return reply({}, 409);
                status = proposal;
                return reply(status);
            }
            assert.equal(body.id, status.id);
            const register = status.phase === "register";
            if (req.url === "/api/options") {
                assert.deepEqual(body, {id: status.id});
                if (broken) return reply({}, 409);
                return reply(register ? {
                    rp: {name: "Tide Island", id: "localhost"}, challenge,
                    user: {name: "demo", displayName: "Demo", id: "ZGVtbw"},
                    pubKeyCredParams: [{type: "public-key", alg: -7}],
                    authenticatorSelection: {residentKey: "required", userVerification: "required"}
                } : {
                    rpId: "localhost", challenge, userVerification: "required",
                    allowCredentials: [{type: "public-key", id: registeredId}]
                });
            }
            if (req.url === "/api/deny") {
                assert.deepEqual(body, {id: status.id});
                return reply({id: status.id, phase: "denied"});
            }
            assert.equal(req.url, "/api/finish");
            const {id, rawId, response} = body.credential;
            assert.equal(id, rawId);
            const client = JSON.parse(Buffer.from(response.clientDataJSON, "base64url"));
            assert.equal(client.origin, origin);
            assert.equal(client.challenge, challenge);
            assert.equal(client.type, register ? "webauthn.create" : "webauthn.get");
            if (register) {
                assert.ok(response.attestationObject);
                registeredId = id;
                res.setHeader("Set-Cookie", "paired=demo; Path=/; HttpOnly; SameSite=Strict");
            } else {
                assert.equal(registeredId, id);
                assert.ok(response.signature);
            }
            return reply({id: status.id, phase: "complete"});
        } catch (error) {
            failure = error;
            reply({}, 500);
        }
    });
    server.listen(0, "127.0.0.1");
    await once(server, "listening");
    origin = "http://localhost:" + server.address().port;
    try {
        await withBrowser(async ({open, evaluate, wait, cdp, click, viewport}) => {
            const phase = phase => wait(`document.body.dataset.phase === "${phase}"`);
            async function shot(name) {
                if (!process.env.PHONE_TEST_SHOTS) return;
                await delay(480);
                const {data} = await cdp("Page.captureScreenshot", {format: "png", captureBeyondViewport: false});
                fs.writeFileSync(path.join(process.env.PHONE_TEST_SHOTS, name + ".png"), Buffer.from(data, "base64"));
            }
            await open(origin);
            await phase("error");
            assert.match(await evaluate('document.getElementById("title").textContent'), /QR/);
            await shot("unpaired");
            status = {...pending, phase: "register", title: "このブラウザを登録", details: [
                "Tide Island の操作承認に使うパスキーを作成します。",
                "登録だけでは PC の操作は実行されません。", "https://desktop.example.ts.net"]};
            await open(origin + "/#" + qr);
            await phase("register");
            assert.equal(await evaluate("location.hash + document.cookie"), "");
            assert.equal(await evaluate("localStorage.length + sessionStorage.length"), 0);
            assert.ok(!(await evaluate("document.documentElement.outerHTML")).includes(qr));
            await shot("register");
            await wait("getComputedStyle(document.querySelector('.touch')).opacity === '1'");
            await click("#approve");
            await phase("complete");
            assert.ok(registeredId);
            if (scenario) {
                const idle = () => { status = {phase: "idle"}; };
                idle();
                return scenario.run({open, origin, evaluate, wait, click, viewport, cdp, phase, shot, calls, idle});
            }
            status = pending;
            await open(origin);
            await phase("pending");
            assert.equal(await evaluate("document.cookie"), "");
            assert.deepEqual(await evaluate("Array.from(document.querySelectorAll('li'), node => node.textContent)"), pending.details);
            await shot("approve");
            await evaluate("window.scrollTo(0, document.body.scrollHeight)");
            await shot("approve-end");
            assert.ok(await evaluate("document.querySelector('header').getBoundingClientRect().top >= 0"));
            assert.equal(await evaluate("document.querySelectorAll('li strong').length"), 4);
            await viewport(320, 640);
            await cdp("Emulation.setEmulatedMedia", {features: [
                {name: "prefers-color-scheme", value: "dark"}, {name: "prefers-reduced-motion", value: "reduce"}]});
            await evaluate("window.scrollTo(0, 0)");
            await shot("compact");
            assert.ok(await evaluate("document.documentElement.scrollWidth <= innerWidth"));
            assert.equal(await evaluate("document.getAnimations().length"), 0);
            await click("#approve");
            await phase("complete");
            await shot("approved");
            await wait("getComputedStyle(document.querySelector('.confirmed')).opacity === '1'");
            assert.deepEqual(calls.filter(route => route !== "/api/status"),
                ["/api/options", "/api/finish", "/api/options", "/api/finish"]);
            status = {...pending, title: "<img src=x onerror=alert(1)>", details: ["<svg/onload=alert(1)>", "a\u202eb"]};
            await open(origin);
            await phase("pending");
            assert.ok(await evaluate("!document.querySelector('#title img, #details svg')"));
            assert.equal(await evaluate("document.querySelector('#details li:last-child').textContent"), "a\\u202eb");
            broken = true;
            await click("#approve");
            await wait("document.querySelector('#error').textContent && !document.querySelector('#deny').disabled");
            await click("#deny");
            await phase("denied");
            assert.deepEqual(calls.slice(-2), ["/api/options", "/api/deny"]);
            status = {...pending, seconds: 1};
            await click("#again");
            await phase("expired");
            assert.ok(await evaluate("document.querySelector('#approve').disabled"));
            status = {phase: "idle"};
            await click("#again");
            await phase("idle");
            status = pending;
            await phase("pending");
            assert.equal(calls.at(-1), "/api/status");
        });
    } finally {
        server.close();
        server.closeAllConnections();
        if (failure) throw failure;
    }
    if (!scenario) console.log("PASS Chromium passkey registration, approval, rejection, idle, expiry, privacy, layout");
}

if (require.main === module) check().catch(error => {
    console.error(error);
    process.exitCode = 1;
});
