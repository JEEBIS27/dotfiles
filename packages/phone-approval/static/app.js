"use strict";

(() => {
    // Remove the one-time fragment before rendering or making any API request.
    let ticket = location.hash.slice(1);
    history.replaceState(null, "", location.pathname);
    // A second fragment must never silently switch a request under review.
    window.addEventListener("hashchange", () => history.replaceState(null, "", location.pathname));
    const byId = id => document.getElementById(id);
    const actionable = phase => phase === "pending" || phase === "register";
    let request, deadline, counter, poll, controller, closed = false;
    // Make directional controls visible so a path cannot masquerade as another.
    const readable = text => text.replace(/[\u0000-\u0009\u000b-\u001f\u007f\u061c\u200b-\u200f\u202a-\u202e\u2066-\u2069]/gu,
        c => "\\u" + c.codePointAt(0).toString(16).padStart(4, "0"));

    async function api(resource, data) {
        const headers = {Accept: "application/json"};
        if (ticket && resource !== "push" && resource !== "remote") headers.Authorization = "Bearer " + ticket;
        if (data) headers["Content-Type"] = "application/json";
        const response = await fetch("/api/" + resource, {
            method: data ? "POST" : "GET", headers,
            body: data ? JSON.stringify(data) : undefined,
            credentials: "same-origin", mode: "cors", redirect: "error",
            cache: "no-store", referrerPolicy: "no-referrer", signal: AbortSignal.timeout(12000)
        });
        if (!response.ok) throw new Error("Request failed", {cause: response.status});
        return response.json();
    }

    // A browser may read state with its session cookie. An action only
    // creates a request. The normal WebAuthn confirmation still follows.
    let snapshot, received, remoteClock, posting = false, revision = 0;
    const home = () => !closed && !ticket && !request && document.body.dataset.phase === "idle";
    const options = id => byId(id).querySelectorAll("button[data-minutes]");
    const isRemote = kind => ["unlock", "lock", "awake"].includes(kind);
    const duration = seconds => Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");

    function updateClocks() {
        if (!snapshot || !home()) return;
        const elapsed = Math.max(0, Math.floor((Date.now() - received) / 1000));
        const {locked, ready, remaining, awake, awakeSeconds} = snapshot;
        const relocking = !locked && remaining > 0;
        byId("relock").hidden = !relocking;
        byId("remaining").textContent = relocking
            ? (remaining > elapsed ? duration(remaining - elapsed) : "確認中…") : "";
        byId("awake-time").textContent = !ready ? "接続待ち" : awake === -1 ? "解除するまで"
            : awake > 0 ? awakeSeconds > elapsed ? "残り " + duration(awakeSeconds - elapsed) : "確認中…" : "";
    }

    function controls() {
        const {locked, ready, awake} = snapshot || {};
        const unavailable = !ready || posting || typeof locked !== "boolean";
        byId("unlock").disabled = unavailable || !locked;
        byId("lock").disabled = posting || locked !== false;
        for (const option of options("unlock-duration")) option.disabled = unavailable || !locked;
        for (const option of options("awake-options")) {
            const selected = ready && Number(option.dataset.minutes) === awake;
            option.setAttribute("aria-pressed", String(!!selected));
            option.disabled = unavailable || selected;
        }
    }

    function text(tag, value) {
        const node = document.createElement(tag);
        node.textContent = value;
        return node;
    }

    // Share the silhouettes of Tide's AgentIcon.qml. Unknown names stay text-only.
    const agentMarks = {
        Codex: "M6 21C-1 21 -2 11 4 9C5 0 18 0 20 9C26 11 25 21 18 21Z"
            + " M5 10L6.5 8.5L11 13L6.5 17.5L5 16L8 13Z M12 15H18V17H12Z",
        Claude: "M11 0H13L13.4 7L17 1L19 2L16 9L22 5L23 7L17 11L24 11.5V13.5L17 14"
            + "L23 18L22 20L15 16L18 22L16 23L13 17L12 24H10L10 17L6 23L4 22L8 15"
            + "L2 19L1 17L7 13.5L0 13V11L7 10L1 6L2 4L9 8L6 2L8 1L11 7Z",
        Gemini: "M12 0Q13.5 10.5 24 12Q13.5 13.5 12 24Q10.5 13.5 0 12Q10.5 10.5 12 0",
        Antigravity: "M1 20C7 13 6 2 12 2S17 13 23 20Q24 23 21 22C17 19 16 14 12 14S7 19 3 22Q0 23 1 20"
    };

    function agentMark(name) {
        const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
        const path = document.createElementNS(svg.namespaceURI, "path");
        svg.setAttribute("viewBox", "0 0 24 24");
        svg.setAttribute("aria-hidden", "true");
        path.setAttribute("d", agentMarks[name]);
        svg.append(path);
        return svg;
    }

    function renderWork({agents, nix}) {
        const list = byId("agent-list");
        const states = {working: "処理中", needs: "確認待ち", idle: "待機中", error: "エラー"};
        const rows = agents.map(agent => {
            const row = document.createElement("div");
            const count = Number.isSafeInteger(agent.count) && agent.count > 1 ? " × " + agent.count : "";
            const name = text("bdi", readable(agent.name) + count);
            const state = text("span", Object.hasOwn(states, agent.state) ? states[agent.state] : "不明");
            state.dataset.state = agent.state;
            if (Object.hasOwn(agentMarks, agent.name)) name.prepend(agentMark(agent.name));
            row.append(name, state);
            return row;
        });
        list.replaceChildren(...(rows.length ? rows : [text("p", "稼働中のエージェントはありません")]));
        const phases = {idle: "待機中", building: "ビルド中", switching: "切り替え中", complete: "完了", error: "失敗"};
        byId("nix-status").textContent = Object.hasOwn(phases, nix.state) ? phases[nix.state] : "不明";
        byId("nix-status").dataset.state = nix.state;
        const generation = Number.isInteger(nix.generation) && nix.generation > 0 ? "第 " + nix.generation + " 世代" : "";
        const commit = /^[a-f0-9]{7,64}$/i.test(nix.revision) ? nix.revision.slice(0, 7) : "";
        byId("nix-version").textContent = [generation, commit].filter(Boolean).join("  ·  ");
        const reason = byId("nix-reason");
        reason.textContent = nix.state === "error" && typeof nix.message === "string" ? nix.message : "";
        reason.hidden = !reason.textContent;
    }

    function renderRemote(data) {
        const {locked, ready} = data;
        if (![true, false, null].includes(locked) || typeof ready !== "boolean" ||
            !Array.isArray(data.agents) || !data.nix) throw new Error("Invalid state");
        renderWork(data);
        snapshot = data;
        received = Date.now();
        byId("approval").hidden = true;
        byId("remote").hidden = byId("remote-refresh").hidden = false;
        byId("remote").dataset.lock = locked === null ? "unknown" : locked ? "locked" : "open";
        const status = locked === null ? "ロック状態は不明です"
            : locked ? "PC はロック中" : data.remaining > 0 ? "一時解除中" : "ロック解除済み";
        if (byId("lock-status").textContent !== status) byId("lock-status").textContent = status;
        byId("remote-info").textContent = locked === null ? "PC に接続できるか確認してください。"
            : !ready ? "初回は PC でパスワードを入力し、Tide Island の更新を完了してください。"
            : locked ? "一時解除の時間を選択" : data.remaining > 0 ? "" : "ロックすると画面が保護されます。";
        byId("unlock-duration").hidden = byId("unlock").hidden = locked !== true;
        byId("lock").hidden = locked !== false;
        const updated = new Date(received);
        byId("updated").dateTime = updated.toISOString();
        byId("updated").textContent = updated.toLocaleTimeString("ja-JP", {hour12: false});
        controls();
        updateClocks();
        if (!remoteClock) remoteClock = setInterval(updateClocks, 1000);
    }

    async function loadRemote(version) {
        try {
            const data = await api("remote");
            if (home() && revision === version) renderRemote(data);
        } catch {
            if (!home() || revision !== version) return;
            // A failed status query must not leave stale controls available.
            snapshot = undefined;
            controls();
            byId("remote").hidden = byId("remote-refresh").hidden = true;
            byId("approval").hidden = false;
            byId("description").textContent = "PC の状態を取得できません。再接続しています。";
        }
    }

    async function propose(action, minutes) {
        if (!home() || document.hidden || posting || !snapshot) return;
        const version = ++revision;
        posting = byId("remote-refresh").disabled = true;
        clearTimeout(poll);
        controls();
        byId("remote-error").textContent = "";
        try {
            const item = await api("remote", {action, minutes});
            if (!home() || revision !== version) return;
            if (item.phase !== "pending" || item.kind !== action) throw new Error("Unexpected request");
            present(item);
        } catch {
            if (!home() || revision !== version) return;
            byId("remote-error").textContent = "依頼を作成できません。PC の状態を確認して、もう一度お試しください。";
            poll = setTimeout(refresh, 1200);
        } finally {
            posting = byId("remote-refresh").disabled = false;
            controls();
        }
    }

    function bindRemote() {
        for (const option of options("unlock-duration")) {
            option.addEventListener("click", () => {
                for (const choice of options("unlock-duration")) choice.setAttribute("aria-pressed", String(choice === option));
            });
        }
        byId("unlock").addEventListener("click", () => {
            const selected = byId("unlock-duration").querySelector('[aria-pressed="true"]');
            propose("unlock", Number(selected.dataset.minutes));
        });
        byId("lock").addEventListener("click", () => propose("lock", 0));
        for (const option of options("awake-options")) {
            option.addEventListener("click", () => propose("awake", Number(option.dataset.minutes)));
        }
        byId("remote-refresh").addEventListener("click", refresh);
    }

    let preferences, pushBusy = false;

    function pushUI(message = "", error = false) {
        const button = byId("push-toggle");
        const enabled = preferences?.enabled === true;
        const blocked = !enabled && Notification.permission === "denied";
        button.disabled = pushBusy || blocked;
        button.setAttribute("aria-pressed", String(enabled));
        byId("push-label").textContent = !preferences ? "通知設定を再読み込み"
            : enabled ? "通知をオフにする" : "通知をオンにする";
        const status = byId("push-status");
        status.toggleAttribute("data-error", error || blocked);
        status.textContent = blocked
            ? "Chrome のサイト設定で通知を許可し、ページを再読み込みしてください。"
            : message;
    }

    async function loadPush() {
        if (ticket || closed || pushBusy || document.body.dataset.phase !== "idle") return;
        byId("push-settings").hidden = false;
        const button = byId("push-toggle");
        if (!("Notification" in window && "serviceWorker" in navigator && "PushManager" in window)) {
            button.hidden = byId("push-help").hidden = true;
            byId("push-status").textContent = "通知を受け取るには Android の Chrome で開いてください。";
            return;
        }
        pushBusy = button.disabled = true;
        let message = "", error = false;
        try {
            const settings = await api("push");
            if (typeof settings.enabled !== "boolean" || !settings.publicKey) throw new Error();
            preferences = settings;
            if (settings.enabled) {
                const worker = await navigator.serviceWorker.getRegistration();
                const subscription = await worker?.pushManager.getSubscription();
                error = !subscription || Notification.permission !== "granted";
                message = error ? "通知を一度オフにしてから、もう一度オンにしてください。"
                    : "この端末の通知はオンです。";
            }
        } catch {
            preferences = undefined;
            error = true;
            message = "通知設定を取得できません。PC との接続を確認してください。";
        } finally {
            pushBusy = false;
            pushUI(message, error);
        }
    }

    async function enableNotifications() {
        // Keep the permission request inside the user gesture. No permission on page load.
        const granted = Notification.permission === "granted"
            || await Notification.requestPermission() === "granted";
        if (!granted) return false;
        await navigator.serviceWorker.register("/sw.js");
        const worker = await navigator.serviceWorker.ready;
        const key = preferences.publicKey.replace(/-/g, "+").replace(/_/g, "/");
        const applicationServerKey = Uint8Array.from(atob(key), c => c.charCodeAt(0));
        // A re-paired PC can have a different application server key.
        const old = await worker.pushManager.getSubscription();
        if (old?.options?.applicationServerKey) {
            const previous = new Uint8Array(old.options.applicationServerKey);
            if (previous.length !== applicationServerKey.length ||
                previous.some((byte, i) => byte !== applicationServerKey[i])) await old.unsubscribe();
        }
        const subscription = await worker.pushManager.subscribe({userVisibleOnly: true, applicationServerKey});
        // Only the endpoint is required for payload-free notifications.
        const result = await api("push", {endpoint: subscription.endpoint});
        if (result.enabled !== true) throw new Error();
        return true;
    }

    async function togglePush() {
        if (pushBusy || ticket || closed || document.body.dataset.phase !== "idle") return;
        if (!preferences) return loadPush();
        pushBusy = byId("push-toggle").disabled = true;
        byId("push-label").textContent = "設定中…";
        let message, error = false;
        try {
            if (preferences.enabled) {
                const result = await api("push", {endpoint: null});
                if (result.enabled !== false) throw new Error();
                preferences.enabled = false;
                message = "通知をオフにしました。";
                const worker = await navigator.serviceWorker.getRegistration();
                const subscription = await worker?.pushManager.getSubscription();
                await subscription?.unsubscribe();
            } else {
                preferences.enabled = await enableNotifications();
                error = !preferences.enabled;
                message = error ? "通知の許可を見送りました。いつでもオンにできます。"
                    : "通知をオンにしました。ページを閉じても届きます。";
            }
        } catch {
            error = true;
            message = "通知設定を確認できません。接続と Chrome の通知設定を確認して、もう一度お試しください。";
        } finally {
            pushBusy = false;
            pushUI(message, error);
        }
    }

    async function dismissNotices() {
        // Push is optional. An unavailable notification service cannot block approvals.
        try {
            const worker = await navigator.serviceWorker?.getRegistration();
            const notices = await worker?.getNotifications({tag: "tide-approval"});
            for (const item of notices || []) item.close();
        } catch { /* No access to this browser's notifications. */ }
    }

    function show(phase, title, description, details = [], again = false) {
        clearInterval(remoteClock);
        remoteClock = snapshot = undefined;
        byId("remote").hidden = byId("remote-refresh").hidden = true;
        byId("approval").hidden = false;
        byId("remote-error").textContent = "";
        document.body.dataset.phase = phase;
        byId("push-settings").hidden = true;
        if (["idle", "complete", "denied", "expired"].includes(phase)) dismissNotices();
        byId("title").textContent = readable(title);
        byId("description").textContent = description;
        byId("details").replaceChildren(...details.map(text => {
            const li = document.createElement("li");
            const split = text.indexOf("  ");
            if (split > 0 && (text.includes("/nix/store/") || text.startsWith("同期する dotfiles  "))) {
                const label = document.createElement("strong");
                const value = document.createElement("code");
                const start = split + (text.startsWith("  ←  ", split) ? 5 : 2);
                label.textContent = readable(text.slice(0, start));
                value.textContent = readable(text.slice(start));
                li.append(label, value);
            } else {
                li.textContent = readable(text);
                if (text.startsWith("/") || text.startsWith("https://")) li.className = "path";
            }
            return li;
        }));
        byId("details").hidden = !details.length;
        byId("again").hidden = !again;
        byId("again").textContent = "次の依頼を確認";
        byId("error").textContent = "";
        const active = actionable(phase);
        byId("actions").hidden = !active;
        byId("timer").hidden = !active;
        byId("approve").disabled = byId("deny").disabled = !active;
    }

    function stop() {
        clearInterval(counter);
        clearTimeout(poll);
        controller?.abort();
        controller = request = undefined;
        ticket = "";
    }

    function outcome(phase, registered = false) {
        const remote = isRemote(request?.kind);
        stop();
        if (closed) return;
        const labels = {
            complete: registered
                ? ["パスキーを登録しました", "次回はこのページを開くと、PC からの依頼を確認できます。"]
                : remote ? ["承認しました", "PC の状態に戻って、反映を確認してください。"]
                    : ["承認しました", "実行結果は PC で確認してください。"],
            denied: ["拒否しました", "この依頼は承認されませんでした。"],
            expired: ["期限が切れました", "必要な場合は、もう一度依頼してください。"],
            error: ["結果を確認できません", "PC で依頼の状態を確認してください。"]
        };
        show(phase, ...labels[phase], [], true);
        if (remote) byId("again").textContent = "PC の状態に戻る";
    }

    function tick() {
        const seconds = Math.ceil((deadline - Date.now()) / 1000);
        if (seconds <= 0) {
            outcome("expired");
            return false;
        }
        byId("time").textContent = Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");
        byId("timer").classList.toggle("short", seconds <= 20);
        byId("timer").setAttribute("aria-label", "残り " + seconds + " 秒");
        return true;
    }

    function present(item) {
        if (!item.id || typeof item.id !== "string" || typeof item.title !== "string" || !item.title.trim()
            || !Array.isArray(item.details) || !item.details.every(d => typeof d === "string")
            || !Number.isSafeInteger(item.seconds)) throw new Error("Invalid request");
        const register = item.phase === "register";
        request = item;
        deadline = Date.now() + item.seconds * 1000;
        byId("notice").textContent = "指紋・顔・PIN などで本人確認します。";
        const approval = {unlock: "認証して解除", lock: "認証してロック", awake: "認証して変更"};
        byId("approve").textContent = register ? "パスキーを登録"
            : isRemote(item.kind) ? approval[item.kind] : "認証して承認";
        byId("deny").textContent = register ? "中止" : "拒否";
        show(item.phase, item.title, register
            ? "ご自身の PC で登録を始めましたか？"
            : item.kind === "unlock" ? "PC の周囲と解除時間を確認してください。"
                : "操作と対象は依頼どおりですか？", item.details);
        byId("title").focus({preventScroll: true});
        window.scrollTo(0, 0);
        if (tick()) counter = setInterval(tick, 1000);
    }

    async function refresh() {
        clearTimeout(poll);
        if (request || closed || posting || document.hidden || byId("again").disabled) return;
        const version = ++revision;
        byId("again").disabled = byId("remote-refresh").disabled = true;
        try {
            const item = await api("status");
            if (closed || version !== revision) return;
            if (actionable(item.phase)) {
                present(item);
            } else if (item.phase === "idle") {
                if (document.body.dataset.phase !== "idle") {
                    show("idle", "依頼を待っています", "PC からの依頼をここに表示します。");
                    loadPush();
                }
                if (home()) await loadRemote(version);
                if (!document.hidden && revision === version) poll = setTimeout(refresh, 3000);
            } else if (["complete", "denied", "expired", "error"].includes(item.phase)) {
                outcome(item.phase);
            } else throw new Error("Unknown phase");
        } catch (error) {
            if (closed || version !== revision) return;
            if ([401, 403].includes(error.cause)) {
                stop();
                show("error", "PC で QR コードを表示", "初回や接続の有効期限が切れたときは、PC の QR コードをこの端末で読み取ってください。");
            } else {
                show("error", "PC に接続できません", "Tailscale と PC の接続を確認してください。", [], true);
                byId("again").textContent = "もう一度確認";
            }
        } finally {
            byId("again").disabled = false;
            if (!posting) byId("remote-refresh").disabled = false;
        }
    }

    async function authorize(item, signal) {
        const options = await api("options", {id: item.id});
        if (signal.aborted || !tick()) return;
        const register = item.phase === "register";
        let key;
        if (register) {
            const publicKey = PublicKeyCredential.parseCreationOptionsFromJSON(options);
            publicKey.authenticatorSelection = {...publicKey.authenticatorSelection, userVerification: "required"};
            key = await navigator.credentials.create({publicKey, signal});
        } else {
            const publicKey = PublicKeyCredential.parseRequestOptionsFromJSON(options);
            publicKey.userVerification = "required";
            key = await navigator.credentials.get({publicKey, signal});
        }
        return key.toJSON();
    }

    async function decide(approve) {
        if (!request || controller || !tick()) return;
        const item = request;
        controller = new AbortController();
        const {signal} = controller;
        const primary = byId("approve");
        byId("deny").disabled = primary.disabled = true;
        document.body.dataset.phase = "busy";
        byId("error").textContent = "";
        const previous = primary.textContent;
        if (approve) primary.textContent = "本人確認中…";
        let sent = false;
        try {
            const credential = approve ? await authorize(item, signal) : undefined;
            if (signal.aborted || !tick()) return;
            clearInterval(counter);
            byId("timer").hidden = true;
            byId(approve ? "approve" : "deny").textContent = "送信中…";
            sent = true;
            const result = await api(approve ? "finish" : "deny", {id: item.id, credential});
            if (signal.aborted) return;
            if (result.phase === (approve ? "complete" : "denied") || result.phase === "expired") {
                outcome(result.phase, item.phase === "register");
            } else outcome("error");
        } catch (error) {
            if (signal.aborted) return;
            if (sent) return outcome("error");
            if (!tick()) return;
            document.body.dataset.phase = item.phase;
            primary.textContent = previous;
            byId("deny").disabled = primary.disabled = false;
            controller = undefined;
            byId("error").textContent = error.name === "NotAllowedError"
                ? "本人確認が中断されました。内容を確認して、もう一度お試しください。"
                : "本人確認を開始できません。PC の依頼と接続を確認してください。";
            primary.focus({preventScroll: true});
        }
    }

    document.addEventListener("DOMContentLoaded", () => {
        if (!window.isSecureContext || window.top !== window || !window.PublicKeyCredential
            || !PublicKeyCredential.parseCreationOptionsFromJSON || !PublicKeyCredential.parseRequestOptionsFromJSON
            || !PublicKeyCredential.prototype.toJSON
            || (ticket && !/^[A-Za-z0-9_~+./-]{1,512}={0,2}$/.test(ticket))) {
            stop();
            show("error", "本人確認を利用できません", "最新の Chrome で PC の QR コードを開いてください。");
            return;
        }
        bindRemote();
        byId("approve").addEventListener("click", () => decide(true));
        byId("deny").addEventListener("click", () => decide(false));
        byId("again").addEventListener("click", refresh);
        byId("push-toggle").addEventListener("click", togglePush);
        document.addEventListener("visibilitychange", () => {
            if (document.hidden) clearTimeout(poll);
            else if (["idle", "loading"].includes(document.body.dataset.phase)) refresh();
        });
        window.addEventListener("pagehide", () => {
            closed = true;
            revision++;
            stop();
            show("loading", "確認画面を閉じました", "再読み込みして依頼を確認してください。");
        });
        window.addEventListener("pageshow", event => {
            if (event.persisted) {
                closed = false;
                refresh();
            }
        });
        refresh();
    });
})();
