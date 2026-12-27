// Invoked by check-phone-integration.py. The disposable URL stays on stdin.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const {withBrowser} = require("./check-phone-ui.cjs");

const enrollment = fs.readFileSync(0, "utf8");
if (!/^http:\/\/localhost:[0-9]+\/#[-_a-zA-Z0-9]+$/.test(enrollment)) {
    throw new Error("A temporary local enrollment is required");
}
const {origin} = new URL(enrollment);
withBrowser(async ({cdp, open, click, evaluate, wait}) => {
    const phase = name => wait(`document.body.dataset.phase === "${name}"`);
    await open(origin);
    await phase("error");
    await open(enrollment);
    await phase("register");
    assert.equal(await evaluate("location.hash.length"), 0);
    await click("#approve");
    await phase("complete");
    const {cookies} = await cdp("Network.getCookies", {urls: [origin]});
    assert.equal(cookies.length, 1);
    const cookie = cookies[0];
    assert.ok(cookie.name === "__Host-tide" && cookie.secure && cookie.httpOnly);
    assert.ok(cookie.path === "/" && cookie.domain === "localhost" && cookie.sameSite === "Strict");
    assert.ok(cookie.expires > Date.now() / 1000);
    assert.equal(await evaluate("document.cookie.length + sessionStorage.length + localStorage.length"), 0);
    // The consumed QR must not silently authorize using a previously set cookie.
    await open(enrollment);
    await phase("error");
    await open(origin);
    await phase("pending");
    await click("#deny");
    await phase("denied");
    await click("#again");
    await phase("pending");
    await click("#approve");
    await phase("complete");
    await open(origin);
    await phase("idle");
    await wait('!document.querySelector("#remote").hidden && !document.querySelector("#unlock").disabled');
    async function confirm(selector) {
        await click(selector);
        await phase("pending");
        await click("#approve");
        await phase("complete");
        await click("#again");
        await phase("idle");
    }
    await confirm("#unlock");
    await wait('document.querySelector("#lock").getClientRects().length && !document.querySelector("#lock").disabled');
    await confirm('#awake-options button[data-minutes="30"]');
    await wait(`document.querySelector('#awake-options button[data-minutes="30"]').getAttribute("aria-pressed") === "true"`);
    await confirm("#lock");
    await wait('document.querySelector("#unlock").getClientRects().length && !document.querySelector("#unlock").disabled');
    console.log("PASS pairing, cookie and QR isolation, denial, WebAuthn verify, timed unlock, awake and relock");
}).catch(error => {
    console.error(error);
    process.exitCode = 1;
});
