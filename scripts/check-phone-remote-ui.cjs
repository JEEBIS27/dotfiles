// CHROME=/path/to/chromium node scripts/check-phone-remote-ui.cjs
// Private HTTP fixture and virtual authenticator. No desktop or production API.
const assert = require("node:assert/strict");
const {check} = require("./check-phone-ui.cjs");

const remote = {
    ready: true, locked: true, remaining: 0, awake: 0, awakeSeconds: 0,
    agents: [
        {name: "Codex", count: 2, state: "working"},
        {name: "Claude", count: 1, state: "needs"},
        {name: "Gemini", count: 1, state: "idle"}
    ],
    nix: {generation: 39, revision: "f1606cf05396b0784a251d089d90433d999b7930", state: "building"}
};
const requests = [];
let seconds = 30, reject = false;
const scenario = {
    snapshot: () => remote,
    propose(body) {
        assert.deepEqual(Object.keys(body).sort(), ["action", "minutes"]);
        const {action, minutes} = body;
        assert.ok({lock: [0], unlock: [5, 15, 30], awake: [0, 30, 60, -1]}[action].includes(minutes));
        requests.push(body);
        if (reject) return null;
        const title = {unlock: "PC の画面ロックを一時解除", lock: "PC をロック", awake: "点灯維持を変更"}[action];
        const details = action === "unlock"
            ? [minutes + " 分間、PC の前にいる人が操作できます。", "時間が来ると操作中でも再ロックします。"]
            : [action === "lock" ? "この PC をロックします。" : "点灯維持を " + minutes + " 分に設定します。"];
        return {phase: "pending", id: "demo-" + requests.length, title, details, seconds, kind: action};
    },
    async run({open, origin, evaluate, wait, click, viewport, cdp, phase, shot, calls, idle}) {
        const $ = selector => "document.querySelector(" + JSON.stringify(selector) + ")";
        const lock = "#lock", unlock = "#unlock";
        const option = (id, minutes) => "#" + id + " button[data-minutes='" + minutes + "']";
        const duration = minutes => option("unlock-duration", minutes);
        const awake = minutes => option("awake-options", minutes);
        const pressed = selector => $(selector) + '.getAttribute("aria-pressed") === "true"';
        const disabled = selector => $(selector) + '.matches(":disabled")';
        const text = selector => evaluate($(selector) + ".textContent");
        const shown = selector => "(" + $(selector) + ".getClientRects().length > 0)";
        const dashboard = async () => {
            await phase("idle");
            await wait(shown("#remote") + " && " + $("#lock-status") + ".textContent.length > 1");
            assert.ok(await evaluate("document.documentElement.scrollWidth <= innerWidth"));
        };
        const again = async () => {
            idle();
            await click("#again");
            await dashboard();
        };
        const approved = async () => {
            await phase("pending");
            assert.equal(await evaluate(shown("#remote")), false);
            await click("#approve");
            await phase("complete");
            assert.deepEqual(calls.filter(url => url === "/api/options" || url === "/api/finish").slice(-2),
                ["/api/options", "/api/finish"]);
        };

        await open(origin);
        await dashboard();
        await wait(pressed(duration(5)) + " && !" + disabled(unlock));
        assert.match(await text("#lock-status"), /ロック/);
        for (const name of ["Codex", "Claude", "Gemini"]) assert.ok((await text("#agent-list")).includes(name));
        assert.match(await text("#nix-version"), /39/);
        assert.match(await text("#nix-version"), /f1606cf/);
        await shot("remote-locked");

        await click(duration(15));
        await wait(pressed(duration(15)));
        assert.equal(requests.length, 0);
        await click(unlock);
        await phase("pending");
        assert.deepEqual(requests.at(-1), {action: "unlock", minutes: 15});
        assert.match(await text("#details"), /15.*操作/);
        await shot("remote-confirm");
        const finishes = () => calls.filter(route => route === "/api/finish").length;
        const before = finishes();
        await click("#deny");
        await phase("denied");
        assert.equal(finishes(), before);
        await again();

        seconds = 1;
        await click(duration(30));
        await click(unlock);
        await phase("expired");
        assert.deepEqual(requests.at(-1), {action: "unlock", minutes: 30});
        assert.ok(await evaluate(disabled("#approve")));
        assert.equal(finishes(), before);
        seconds = 30;
        await again();
        await click(duration(5));
        await click(unlock);
        await approved();
        Object.assign(remote, {locked: false, remaining: 298});
        remote.nix.state = "switching";
        await again();
        await wait(shown(lock) + " && " + shown("#remaining"));
        assert.match(await text("#remaining"), /4:5/);
        await shot("remote-unlocked");

        await click(awake(30));
        await approved();
        assert.deepEqual(requests.at(-1), {action: "awake", minutes: 30});
        Object.assign(remote, {awake: 30, awakeSeconds: 1798});
        await again();
        await wait(pressed(awake(30)));
        await click(lock);
        await approved();
        assert.deepEqual(requests.at(-1), {action: "lock", minutes: 0});
        assert.equal(finishes(), before + 3);
        Object.assign(remote, {locked: true, remaining: 0, ready: false});
        await again();
        await wait(disabled(unlock) + " && " + disabled(awake(60)));
        assert.ok((await text("#remote-info")).trim());
        await shot("remote-upgrade");

        // An older shell can still be locked safely. It cannot receive a
        // temporary unlock or an idle-inhibitor request until it is updated.
        remote.locked = false;
        await click("#remote-refresh");
        await wait(shown(lock) + " && !" + disabled(lock));
        assert.ok(await evaluate(disabled(awake(30))));
        assert.equal(requests.length, 5);

        await viewport(320, 640);
        await cdp("Emulation.setEmulatedMedia", {features: [
            {name: "prefers-color-scheme", value: "dark"}, {name: "prefers-reduced-motion", value: "reduce"}]});
        Object.assign(remote, {locked: false, ready: true, remaining: 63});
        await open(origin);
        await dashboard();
        await wait(shown(lock) + " && !" + disabled(lock));
        await shot("remote-compact");
        reject = true;
        await click(lock);
        await wait("!" + disabled(lock) + " && " + $("#remote-error") + ".textContent.trim().length > 0");
        assert.equal(finishes(), before + 3);
        assert.ok(await evaluate("document.documentElement.scrollWidth <= innerWidth"));
        reject = false;
        Object.assign(remote, {locked: null, ready: false, remaining: 0, agents: []});
        await open(origin);
        await dashboard();
        await wait(disabled(awake(30)));
        assert.ok(await evaluate("!document.querySelector('#agent-list svg')"));
        assert.ok(await evaluate("!" + shown(lock) + " || " + disabled(lock)));
        assert.ok(await evaluate("!" + shown(unlock) + " || " + disabled(unlock)));
        await shot("remote-unknown");
        assert.equal(await evaluate("document.cookie.length + localStorage.length + sessionStorage.length"), 0);
        console.log("PASS remote lock, timed unlock, awake, agents, NixOS, denial, expiry, error and unavailable desktop");
    }
};

check(scenario).catch(error => {
    console.error(error);
    process.exitCode = 1;
});
