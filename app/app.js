// anipay dashboard logic. No keys in the browser: the dashboard only calls the
// relayer's read endpoints and POSTs authorizations signed by the agent script
// (app/agent/pay.mjs sign-only). A fresh authorization is fetched from the
// agent-side signer endpoint if available; otherwise the user pastes one.
const RELAYER = window.RELAYER_URL || "http://127.0.0.1:8787";
const SIGNER = window.SIGNER_URL || "http://127.0.0.1:8788"; // demo-only local signer (never deployed)
const CONTRACT = "0x654dBE12Ab5C7f9321dd3CE147bf827E930ee76C";
const TRAIL = "0xf8f8eE7Fbf81D21952660D8b118754Cc629c2d38";
const NEST = "0x0e531663CC2C5A121f6e7793402A646c7b321354";
const AGENT = "0xBC49bB357eC028Ad195821627b2f4c4eF92ac984";
const MERCHANT = "0xf1f46bA25BF229381E3Aeef8751c9c20bd208646";
const EXPLORER = "https://explorer-test.qday.info";
const fmt = (raw) => (Number(raw) / 1e6).toFixed(2) + " tUSD8";
const short = (a) => a.slice(0, 6) + "…" + a.slice(-4);
const $ = (id) => document.getElementById(id);

async function loadState() {
  const r = await fetch(`${RELAYER}/state?agent=${AGENT}&merchant=${MERCHANT}`);
  const s = await r.json();
  if (!s.ok) throw new Error(s.error || "state failed");
  $("contract-badge").textContent = `contract: ${short(s.contract)}`;
  $("contract-addr").textContent = s.contract;
  $("explorer-contract").href = `${EXPLORER}/address/${s.contract}`;
  $("agent-short").textContent = short(s.agent);
  $("cap-pay").textContent = fmt(s.policy.perPaymentCap);
  $("cap-day").textContent = fmt(s.policy.dailyCap);
  $("allowlist").textContent = `DataHub ${short(s.merchant)} only`;
  $("expiry").textContent = Number(s.policy.expiresAt) > 0
    ? new Date(Number(s.policy.expiresAt) * 1000).toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" })
    : "No expiry";
  $("policy-status").textContent = s.policy.revoked ? "REVOKED" : "Active";
  $("policy-status").style.color = s.policy.revoked ? "#b91c1c" : "#047857";
  const spent = Number(s.spentToday), cap = Number(s.policy.dailyCap);
  $("spent-text").textContent = `${fmt(s.spentToday)} of ${fmt(s.policy.dailyCap)}`;
  $("spent-fill").style.width = Math.min(100, (spent / cap) * 100) + "%";
  $("bal-agent").textContent = fmt(s.agentTusd8);
  $("bal-merchant").textContent = fmt(s.merchantTusd8);
  $("bal-relayer").textContent = (Number(s.relayerTqday) / 1e18).toFixed(4) + " tQDAY";
  const feed = $("feed");
  feed.innerHTML = "";
  if (!s.recentPayments || s.recentPayments.length === 0) {
    feed.innerHTML = "<li class='muted'>No payments in the last 1,000 blocks yet.</li>";
  } else {
    for (const p of s.recentPayments) {
      const li = document.createElement("li");
      li.innerHTML = `Paid <strong>${fmt(p.amount)}</strong> → DataHub · <a class="mono" href="${EXPLORER}/tx/${p.txHash}" target="_blank" rel="noopener">${short(p.txHash)}</a> · block ${p.blockNumber}`;
      feed.appendChild(li);
    }
  }
}

async function loadNest() {
  const r = await fetch(`${RELAYER}/nest`);
  const n = await r.json();
  if (!n.ok) throw new Error(n.error || "nest failed");
  const list = $("chamber-list");
  list.innerHTML = "";
  if (!n.chambers || n.chambers.length === 0) {
    list.innerHTML = "<p class='muted'>Empty ground — no chambers yet. The first proven payment digs the first room.</p>";
    $("digging-live").textContent = "no rooms yet — empty ground";
  } else {
    for (const c of n.chambers) {
      const div = document.createElement("div");
      div.className = "chamber";
      const pill = c.state === "Dug" ? "pill dug" : c.state === "Collapsed" ? "pill collapsed" : "pill nursery";
      div.innerHTML =
        `<span class="${pill}">${c.state}</span> ` +
        `<strong>${c.label}</strong> · ${c.strength} pts · ` +
        `cap ${fmt(c.cap)} / day ${fmt(c.dailyCap)} · ` +
        `median ${c.trailPrice === "0" ? "—" : fmt(c.trailPrice)} · ` +
        `best merchant <span class="mono">${short(c.bestMerchant)}</span>` +
        (c.state === "Dug" ? ` · <a class="mono" href="${EXPLORER}/address/${NEST}" target="_blank" rel="noopener">Nest ${short(NEST)}</a>` : "");
      list.appendChild(div);
    }
    const dug = n.chambers.find((c) => c.state === "Dug");
    const first = n.chambers[0];
    $("digging-live").textContent = dug
      ? `${dug.label}: DUG · ${dug.strength} pts · cap ${fmt(dug.cap)}`
      : `${first.label}: nursery · ${first.strength}/${n.queen.digThreshold} pts`;
  }
  $("nest-queen-line").innerHTML =
    `Queen rules (on-chain): dig at ${n.queen.digThreshold} proven-use points · collapse below ${n.queen.collapseThreshold} · ` +
    `nursery cap ${fmt(n.queen.nurseryPerPaymentCap)} · room cap ${fmt(n.queen.roomPerPaymentCap)} · ` +
    `Trail <a class="mono" href="${EXPLORER}/address/${TRAIL}" target="_blank" rel="noopener">${short(TRAIL)}</a> · ` +
    `Nest <a class="mono" href="${EXPLORER}/address/${NEST}" target="_blank" rel="noopener">${short(NEST)}</a>`;
}

function setStep(name, cls) {
  document.querySelectorAll("#steps li").forEach((li) => {
    if (li.dataset.step === name) li.classList.add(cls);
  });
}
function resetSteps() {
  document.querySelectorAll("#steps li").forEach((li) => li.classList.remove("active", "done"));
}

// Fresh authorization: signed by the local demo-only signer server (agent key
// never leaves this machine). Falls back to a pasted authorization.
async function getAuthorization(amount, merchant) {
  try {
    const r = await fetch(`${SIGNER}/sign?amount=${amount}&merchant=${merchant || MERCHANT}`);
    if (r.ok) return await r.json();
  } catch (e) { /* fall through */ }
  const raw = prompt("Paste a fresh authorization JSON (from: node app/agent/pay.mjs sign-only --amount " + amount + "):");
  if (!raw) return null;
  return JSON.parse(raw);
}

async function relay(auth, btn, resultEl) {
  const r = await fetch(`${RELAYER}/relay`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(auth),
  });
  return { status: r.status, body: await r.json() };
}

$("refresh").onclick = () => loadState().catch((e) => alert("Failed to load state: " + e.message));

$("pay-btn").onclick = async () => {
  const btn = $("pay-btn");
  btn.disabled = true;
  $("receipt").classList.add("hidden");
  $("pay-error").classList.add("hidden");
  resetSteps();
  try {
    setStep("check", "active");
    const state = await fetch(`${RELAYER}/state?agent=${AGENT}&merchant=${MERCHANT}`).then((r) => r.json());
    if (state.policy.revoked) throw new Error("Policy is revoked — restore it with the agent script first.");
    setStep("check", "done");
    setStep("sign", "active");
    const auth = await getAuthorization("500000");
    if (!auth) throw new Error("No authorization provided.");
    // The payment is for the price-data task: the nest enforces the
    // taskType cap on top of the policy cap (nursery 0.10 until dug).
    auth.taskType = "price-data";
    setStep("sign", "done");
    setStep("relay", "active");
    const { status, body } = await relay(auth, btn);
    if (!body.ok) throw new Error(body.message || body.error || ("relay failed (" + status + ")"));
    setStep("relay", "done");
    setStep("receipt", "done");
    $("receipt-tx").textContent = body.txHash;
    $("receipt-link").href = body.explorer;
    $("receipt").classList.remove("hidden");
    await loadState();
    await loadNest().catch(() => {});
  } catch (e) {
    const box = $("pay-error");
    box.textContent = "Payment failed: " + e.message;
    box.classList.remove("hidden");
  } finally {
    btn.disabled = false;
  }
};

async function negative(id, amount, merchant, label) {
  const result = $(id + "-result");
  result.textContent = "Signing and submitting…";
  result.className = "neg-result";
  try {
    const auth = await getAuthorization(amount, merchant);
    if (!auth) { result.textContent = "Cancelled."; return; }
    const { body } = await relay(auth);
    if (body.ok) {
      result.textContent = "UNEXPECTED: relay accepted it — tx " + body.txHash;
      result.className = "neg-result bad";
    } else {
      result.textContent = "✓ Rejected as expected: " + (body.message || body.error);
      result.className = "neg-result ok";
    }
  } catch (e) {
    result.textContent = "Error: " + e.message;
    result.className = "neg-result bad";
  }
}

$("neg-cap").onclick = () => negative("neg-cap", "2000000", MERCHANT);
$("neg-merchant").onclick = () => negative("neg-merchant", "500000", "0x0000000000000000000000000000000000000001");
$("neg-revoke").onclick = async () => {
  const result = $("neg-revoke-result");
  result.textContent = "Revoking policy on-chain…";
  result.className = "neg-result";
  try {
    const r = await fetch(`${SIGNER}/revoke`, { method: "POST" });
    const body = await r.json();
    if (!body.ok) throw new Error(body.error || "revoke failed");
    result.innerHTML = `✓ Revoked on-chain — <a class="mono" href="${EXPLORER}/tx/${body.txHash}" target="_blank" rel="noopener">${short(body.txHash)}</a>. Now the next payment must fail:`;
    result.className = "neg-result ok";
    // Immediately try to pay — it must fail.
    const auth = await getAuthorization("500000", MERCHANT);
    if (auth) {
      const res = await relay(auth);
      result.innerHTML += res.body.ok
        ? " <span style='color:#b91c1c'>UNEXPECTED: payment still went through!</span>"
        : " <span style='color:#047857'>Payment after revoke rejected: " + (res.body.message || res.body.error) + "</span>";
    }
    await loadState();
  } catch (e) {
    result.textContent = "Error: " + e.message;
    result.className = "neg-result bad";
  }
};

loadState().catch((e) => {
  $("feed").innerHTML = "<li class='muted'>Could not reach the relayer at " + RELAYER + " — is it running? (" + e.message + ")</li>";
});
loadNest().catch((e) => {
  $("chamber-list").innerHTML = "<p class='muted'>Could not reach the nest at " + RELAYER + "/nest — is the relayer running? (" + e.message + ")</p>";
  $("digging-live").textContent = "nest offline";
});

/* ---- supporter features (6, 1, 2, 3, 4, 5, 8) ---- */
async function refreshEscrows() {
  const list = $("escrow-list");
  try {
    const r = await fetch(`${RELAYER}/escrows`);
    const body = await r.json();
    if (!body.ok) throw new Error(body.error || "escrows failed");
    if (body.escrows.length === 0) { list.innerHTML = "<p class='muted'>No escrows yet — create one.</p>"; return; }
    list.innerHTML = body.escrows.map((e) => {
      const next = e.released.findIndex((x) => !x);
      const approve = e.state === "Delivered" && next >= 0
        ? `<button class="btn ghost" data-escrow-approve="${e.id}:${next}">Approve milestone ${next + 1} (${e.milestones[next]} raw)</button>`
        : "";
      const refund = e.state === "Funded"
        ? `<button class="btn danger" data-escrow-refund="${e.id}">Refund after timeout</button>`
        : "";
      return `<p><b>#${e.id}</b> ${e.label} · ${e.state} · locked ${e.totalLocked} raw · released ${e.releasedTotal} · remaining ${e.remainingLocked}<br>
        <span class="mono small">worker ${short(e.worker)} · deadline ${new Date(e.deadline * 1000).toLocaleDateString()}</span><br>${approve} ${refund}</p>`;
    }).join("");
    list.querySelectorAll("[data-escrow-approve]").forEach((b) => {
      b.onclick = async () => {
        const [id, idx] = b.dataset.escrowApprove.split(":");
        const r = await fetch(`${SIGNER}/escrow-approve`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ id, idx }) });
        const body = await r.json();
        $("escrow-create-result").textContent = body.ok ? `✓ Milestone approved — tx ${short(body.txHash)}` : `Error: ${body.error}`;
        $("escrow-create-result").className = "neg-result " + (body.ok ? "ok" : "bad");
        refreshEscrows();
      };
    });
    list.querySelectorAll("[data-escrow-refund]").forEach((b) => {
      b.onclick = async () => {
        const r = await fetch(`${SIGNER}/escrow-refund`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ id: b.dataset.escrowRefund }) });
        const body = await r.json();
        $("escrow-create-result").textContent = body.ok ? `✓ Refund submitted — tx ${short(body.txHash)}` : `Error: ${body.error}`;
        $("escrow-create-result").className = "neg-result " + (body.ok ? "ok" : "bad");
        refreshEscrows();
      };
    });
  } catch (e) {
    list.innerHTML = `<p class='muted'>Could not load escrows: ${e.message}</p>`;
  }
}

$("escrow-create-btn").onclick = async () => {
  const out = $("escrow-create-result");
  out.textContent = "Creating escrow on-chain…";
  out.className = "neg-result";
  try {
    const milestones = $("escrow-milestones").value.split(",").map((x) => Math.round(parseFloat(x.trim()) * 1e6));
    if (milestones.some((x) => !x || x <= 0)) throw new Error("milestone amounts must be positive numbers");
    const r = await fetch(`${SIGNER}/escrow-create`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ worker: MERCHANT, taskType: "price-data", milestones, deadlineDays: 7 }) });
    const body = await r.json();
    if (!body.ok) throw new Error(body.error || "create failed");
    out.innerHTML = `✓ Escrow #${body.id} created — <a class="mono" href="${EXPLORER}/tx/${body.txHash}" target="_blank" rel="noopener">${short(body.txHash)}</a>. The worker submits the deliverable from its own script, then you approve each milestone here.`;
    out.className = "neg-result ok";
    refreshEscrows();
  } catch (e) {
    out.textContent = "Error: " + e.message;
    out.className = "neg-result bad";
  }
};

async function resolvePayee(query, out) {
  out.textContent = "Resolving…";
  out.className = "neg-result";
  try {
    const r = await fetch(`${RELAYER}/payee?name=${encodeURIComponent(query)}`);
    const body = await r.json();
    if (!body.ok) throw new Error(body.error || "resolve failed");
    if (!body.known) { out.textContent = `✗ "${query}" is not in the payee registry — unknown name. Do not pay it.`; out.className = "neg-result bad"; return; }
    out.innerHTML = `✓ ${body.name} → <span class="mono">${short(body.address)}</span> · ${body.businessType} · ${body.website}<br>Verified: ${body.verified ? "yes" : "NO — registered but unverified"} · Flagged: ${body.flagged ? "YES — " + body.flagReason : "no"}`;
    out.className = "neg-result " + (body.verified && !body.flagged ? "ok" : "bad");
  } catch (e) {
    out.textContent = "Error: " + e.message;
    out.className = "neg-result bad";
  }
}
$("payee-resolve-btn").onclick = () => resolvePayee($("payee-query").value.trim(), $("payee-result"));
$("payee-unknown-btn").onclick = () => resolvePayee("NotARealMerchant", $("payee-unknown-result"));

async function refreshApprovals() {
  const list = $("approval-list");
  try {
    const r = await fetch(`${RELAYER}/approvals`);
    const body = await r.json();
    if (!body.ok) throw new Error(body.error || "approvals failed");
    if (body.pending.length === 0) { list.innerHTML = "<p class='muted'>Queue is empty — nothing waiting for a human.</p>"; return; }
    list.innerHTML = body.pending.map((p) => `<p><b>Request #${p.id}</b> · ${p.amount} raw tUSD8 from <span class="mono">${short(p.from)}</span> to <span class="mono">${short(p.merchant)}</span> · order ${short(p.orderId)}<br>
      <button class="btn primary" data-approve="${p.id}">Approve</button> <button class="btn danger" data-reject="${p.id}">Reject</button></p>`).join("");
    list.querySelectorAll("[data-approve]").forEach((b) => {
      b.onclick = async () => {
        const r = await fetch(`${SIGNER}/approval-approve`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ id: b.dataset.approve }) });
        const body = await r.json();
        refreshApprovals();
        if (!body.ok) alert("Approve failed: " + body.error);
      };
    });
    list.querySelectorAll("[data-reject]").forEach((b) => {
      b.onclick = async () => {
        const r = await fetch(`${SIGNER}/approval-reject`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ id: b.dataset.reject }) });
        const body = await r.json();
        refreshApprovals();
        if (!body.ok) alert("Reject failed: " + body.error);
      };
    });
  } catch (e) {
    list.innerHTML = `<p class='muted'>Could not load approvals: ${e.message}</p>`;
  }
}
$("approval-refresh").onclick = refreshApprovals;

async function refreshAnalytics() {
  const body = $("analytics-body");
  try {
    const r = await fetch(`${RELAYER}/analytics?agent=${AGENT}`);
    const d = await r.json();
    if (!d.ok) throw new Error(d.error || "analytics failed");
    const proj = d.projection && d.projection.hoursUntilDailyCap !== null
      ? `Burn rate ≈ ${d.projection.perHour} raw/hour — daily cap exhausted in ~${d.projection.hoursUntilDailyCap} h at this pace.`
      : "Not enough history for a burn-rate projection.";
    const anom = d.anomalies.length === 0 ? "No anomalies in the window." : d.anomalies.map((a) => `⚠ ${a.amount} raw to ${short(a.merchant)} — ${a.rule}`).join("<br>");
    body.innerHTML = `<div class="kv"><span>Spent today</span><b>${d.spentToday} / ${d.dailyCap} raw tUSD8</b></div>
      <div class="kv"><span>Payments in last 1,000 blocks</span><b>${d.paymentsInWindow} (${d.totalInWindow} raw)</b></div>
      <div class="kv"><span>Median recent payment</span><b>${d.medianRecent} raw</b></div>
      <p class="muted">${proj}</p><p class="${d.anomalies.length ? "" : "muted"}">${anom}</p>
      <p class="muted">Agent paused: <b>${d.paused && d.paused.paused ? "YES — " + (d.paused.reason || "paused") : "no"}</b></p>`;
  } catch (e) {
    body.innerHTML = `<p class='muted'>Could not load analytics: ${e.message}</p>`;
  }
}
$("pause-btn").onclick = async () => {
  const out = $("pause-result");
  out.textContent = "Pausing…";
  try {
    const r = await fetch(`${SIGNER}/pause`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ agent: AGENT, reason: "paused from the dashboard" }) });
    const body = await r.json();
    if (!body.ok) throw new Error(body.error || "pause failed");
    out.innerHTML = `✓ Agent paused — <a class="mono" href="${EXPLORER}/tx/${body.txHash}" target="_blank" rel="noopener">${short(body.txHash)}</a>. Payments through the relayer now fail until a human resumes it.`;
    out.className = "neg-result ok";
    refreshAnalytics();
  } catch (e) { out.textContent = "Error: " + e.message; out.className = "neg-result bad"; }
};
$("unpause-btn").onclick = async () => {
  const out = $("pause-result");
  out.textContent = "Resuming…";
  try {
    const r = await fetch(`${SIGNER}/unpause`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ agent: AGENT }) });
    const body = await r.json();
    if (!body.ok) throw new Error(body.error || "unpause failed");
    out.innerHTML = `✓ Agent resumed — <a class="mono" href="${EXPLORER}/tx/${body.txHash}" target="_blank" rel="noopener">${short(body.txHash)}</a>.`;
    out.className = "neg-result ok";
    refreshAnalytics();
  } catch (e) { out.textContent = "Error: " + e.message; out.className = "neg-result bad"; }
};

async function refreshSubs() {
  const el = $("subs-body");
  try {
    const r = await fetch(`${RELAYER}/subscriptions`);
    const d = await r.json();
    if (!d.ok) throw new Error(d.error || "subscriptions failed");
    const plans = d.plans.length === 0 ? "<p class='muted'>No plans yet.</p>" : d.plans.map((p) => `<p><b>Plan #${p.id}</b> · ${p.pricePerCall} raw/call · ${p.callsPerPeriod} calls / ${p.periodSeconds / 86400} days · <span class="mono">${short(p.merchant)}</span> · ${p.taskType}
      <button class="btn ghost" data-subscribe="${p.id}">Subscribe</button></p>`).join("");
    const subs = d.subscriptions.length === 0 ? "<p class='muted'>No subscriptions yet.</p>" : d.subscriptions.map((s) => `<p><b>Sub #${s.id}</b> (plan #${s.planId}) · ${s.active ? "active" : "cancelled"} · ${s.remainingCalls} calls left · <span class="mono">${short(s.subscriber)}</span>
      ${s.active ? `<button class="btn danger" data-cancel-sub="${s.id}">Cancel</button>` : ""}</p>`).join("");
    el.innerHTML = plans + subs;
    el.querySelectorAll("[data-subscribe]").forEach((b) => {
      b.onclick = async () => {
        const r = await fetch(`${SIGNER}/subscribe`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ planId: b.dataset.subscribe }) });
        const body = await r.json();
        $("plan-result").textContent = body.ok ? `✓ Subscribed — tx ${short(body.txHash)}` : `Error: ${body.error}`;
        $("plan-result").className = "neg-result " + (body.ok ? "ok" : "bad");
        refreshSubs();
      };
    });
    el.querySelectorAll("[data-cancel-sub]").forEach((b) => {
      b.onclick = async () => {
        const r = await fetch(`${SIGNER}/cancel-sub`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ subId: b.dataset.cancelSub }) });
        const body = await r.json();
        $("plan-result").textContent = body.ok ? `✓ Subscription cancelled — tx ${short(body.txHash)}` : `Error: ${body.error}`;
        $("plan-result").className = "neg-result " + (body.ok ? "ok" : "bad");
        refreshSubs();
      };
    });
  } catch (e) {
    el.innerHTML = `<p class='muted'>Could not load subscriptions: ${e.message}</p>`;
  }
}
$("plan-create-btn").onclick = async () => {
  const out = $("plan-result");
  out.textContent = "Publishing plan…";
  try {
    const r = await fetch(`${RELAYER}/plan`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ merchant: MERCHANT, pricePerCall: 100000, callsPerPeriod: 5, periodDays: 30, taskType: "price-data" }) });
    const body = await r.json();
    if (!body.ok) throw new Error(body.error || "plan failed");
    out.innerHTML = `✓ Plan #${body.planId} published — <a class="mono" href="${EXPLORER}/tx/${body.txHash}" target="_blank" rel="noopener">${short(body.txHash)}</a>`;
    out.className = "neg-result ok";
    refreshSubs();
  } catch (e) { out.textContent = "Error: " + e.message; out.className = "neg-result bad"; }
};

$("x402-try-btn").onclick = async () => {
  const out = $("x402-result");
  out.textContent = "Requesting…";
  try {
    const r = await fetch(`${RELAYER}/x402/price-data`);
    const body = await r.json();
    if (r.status === 402) {
      out.innerHTML = `HTTP 402 — payment required: ${body.price} raw tUSD8 to <span class="mono">${short(body.merchant)}</span> (${body.taskType}). Pay with the button below, then fetch again with the order id.`;
      out.className = "neg-result ok";
    } else {
      out.textContent = "Unexpected: " + JSON.stringify(body);
      out.className = "neg-result bad";
    }
  } catch (e) { out.textContent = "Error: " + e.message; out.className = "neg-result bad"; }
};
$("x402-pay-btn").onclick = async () => {
  const out = $("x402-pay-result");
  out.textContent = "Paying 0.10 tUSD8 via anipay…";
  try {
    const auth = await getAuthorization("100000", MERCHANT);
    if (!auth) throw new Error("signer unreachable");
    auth.taskType = "price-data";
    const res = await relay(auth);
    if (!res.body.ok) throw new Error(res.body.message || res.body.error);
    const r = await fetch(`${RELAYER}/x402/price-data?orderId=${res.body.orderId}&payer=${AGENT}`);
    const body = await r.json();
    if (!body.ok) throw new Error("resource still unpaid");
    out.innerHTML = `✓ Paid — tx <a class="mono" href="${EXPLORER}/tx/${res.body.txHash}" target="_blank" rel="noopener">${short(res.body.txHash)}</a>. Resource (HTTP 200): <span class="mono">${JSON.stringify(body.data)}</span>`;
    out.className = "neg-result ok";
  } catch (e) { out.textContent = "Error: " + e.message; out.className = "neg-result bad"; }
};

async function applyPack(name, perPaymentCap, dailyCap) {
  const out = $("pack-result");
  out.textContent = `Applying "${name}"…`;
  try {
    const r = await fetch(`${SIGNER}/set-policy`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ perPaymentCap, dailyCap, merchants: [MERCHANT] }) });
    const body = await r.json();
    if (!body.ok) throw new Error(body.error || "set-policy failed");
    out.innerHTML = `✓ Pack "${name}" applied — ${perPaymentCap} / ${dailyCap} raw tUSD8 per call / per day — <a class="mono" href="${EXPLORER}/tx/${body.txHash}" target="_blank" rel="noopener">${short(body.txHash)}</a>`;
    out.className = "neg-result ok";
    loadState();
  } catch (e) { out.textContent = "Error: " + e.message; out.className = "neg-result bad"; }
}
$("pack-cautious").onclick = () => applyPack("Peneliti hati-hati", 100000, 1000000);
$("pack-heavy").onclick = () => applyPack("Pembeli data berat", 1000000, 10000000);
$("pack-cashier").onclick = () => applyPack("Kasir toko", 500000, 5000000);
$("pack-standard").onclick = () => applyPack("Standard (demo)", 1000000, 5000000);

refreshEscrows();
refreshApprovals();
refreshAnalytics();
refreshSubs();
