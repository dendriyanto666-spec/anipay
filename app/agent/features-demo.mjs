// anipay supporter-features demo — features 6, 1, 2, 3, 4, 5, 8, live.
// Live on Aevum testnet. Scenes:
//   0. Pre-flight — balances + daily budget check (demo spends ~1.10 tUSD8).
//   1. x402 (feature 6) — 402 -> pay 0.10 via /relay -> 200 with the resource.
//   2. Escrow (feature 1) — lock 0.20 (2 x 0.10 milestones) to a worker,
//      worker submits a deliverable, payer releases both milestones.
//      NOTE: the worker is a fresh local keypair, not a trail merchant, so
//      this escrow completes WITHOUT the +3 trail dig points — the +3 path
//      (DataHub as worker) is proven on the fork:
//      forge test --match-path 'test/fork/features.fork.t.sol'.
//   3. Payee (feature 2) — resolve DataHub (verified) and a fake name (unknown).
//   4. Approval queue (feature 3) — a 0.60 payment is stopped, filed,
//      human-approved, then succeeds.
//   5. Subscriptions (feature 5) — plan 5 calls @ 0.10, subscribe, 2 calls
//      metered through /relay, quota 3 left.
//   6. Analytics + auto-pause (feature 4) — an anomalous 0.80 payment
//      (approved, but > 1.5x the median recent payment) auto-pauses the
//      agent; a further payment fails `paused`; a human unpauses.
//   7. Policy packs (feature 8) — "Peneliti hati-hati" applied, verified,
//      then the standard policy restored.
//   8. Final balances.
//
// Usage: node features-demo.mjs
// Env: AGENT_KEY_FILE, RELAYER_URL (default http://127.0.0.1:8787),
//      SIGNER_URL (default http://127.0.0.1:8788), RPC_URL.
// Writes app/features-demo-result.json (one level up from this script).
import {
  createPublicClient,
  createWalletClient,
  http,
  defineChain,
  parseAbi,
  keccak256,
  stringToHex,
} from "viem";
import { privateKeyToAccount, generatePrivateKey } from "viem/accounts";
import { readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";

const RPC = process.env.RPC_URL ?? "https://rpc-test.qday.info";
const RELAYER = process.env.RELAYER_URL ?? "http://127.0.0.1:8787";
const SIGNER = process.env.SIGNER_URL ?? "http://127.0.0.1:8788";
const ANIPAY = "0x654dBE12Ab5C7f9321dd3CE147bf827E930ee76C";
const ESCROW = "0x1aa1A810335D46210caaEF79e8770554D3F20036";
const MERCHANT = "0xf1f46bA25BF229381E3Aeef8751c9c20bd208646"; // DataHub
const TUSD8 = "0x456569838f1d43009A91ebA4263147Afd7233483";
const EXPLORER = "https://explorer-test.qday.info";
const fmt = (raw) => (Number(raw) / 1e6).toFixed(2) + " tUSD8";

const aevum = defineChain({
  id: 44005,
  name: "Aevum Testnet",
  nativeCurrency: { name: "tQDAY", symbol: "tQDAY", decimals: 18 },
  rpcUrls: { default: { http: [RPC] } },
});

const TOKEN_ABI = parseAbi(["function balanceOf(address account) view returns (uint256)"]);
const ESCROW_ABI = parseAbi([
  "function submitDeliverable(uint256 id, bytes32 outputHash)",
  "function escrowOf(uint256 id) view returns ((address payer, address worker, bytes32 taskType, uint256[] milestones, bool[] released, uint256 totalLocked, uint256 releasedTotal, uint64 deadline, bytes32 deliverableHash, uint64 deliveredAt, string disputeReason, uint8 state))",
]);

function loadAgent() {
  const file = process.env.AGENT_KEY_FILE ?? `${homedir()}/workspace/agent_wallet/evm_testnet_private.key`;
  let key = readFileSync(file, "utf8").trim();
  if (!key.startsWith("0x")) key = "0x" + key;
  return privateKeyToAccount(key);
}

const result = { scenes: [], payments: [], txs: {} };
function scene(title, lines) {
  console.log(`\n=== ${title} ===`);
  for (const l of lines) console.log("  " + l);
  result.scenes.push({ title, lines });
}
async function postJson(url, body) {
  const r = await fetch(url, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
  return { status: r.status, body: await r.json() };
}
async function getJson(url) {
  const r = await fetch(url);
  return { status: r.status, body: await r.json() };
}

async function main() {
  const agent = loadAgent();
  const publicClient = createPublicClient({ chain: aevum, transport: http(RPC) });
  const wallet = createWalletClient({ account: agent, chain: aevum, transport: http(RPC) });

  const state = async () => (await getJson(`${RELAYER}/state?agent=${agent.address}&merchant=${MERCHANT}`)).body;
  const sign = async (amount, merchant = MERCHANT) =>
    (await getJson(`${SIGNER}/sign?amount=${amount}&merchant=${merchant}`)).body;
  const relay = async (auth) => {
    const { status, body } = await postJson(`${RELAYER}/relay`, auth);
    return { status, body };
  };
  // Pay via the relayer; if the payment needs a human, file + approve it,
  // then retry with the SAME authorization (the approval is keyed by it).
  const payWithApproval = async (amount, label, extra = {}) => {
    const auth = await sign(amount);
    auth.taskType = "price-data";
    Object.assign(auth, extra);
    let res = await relay(auth);
    if (!res.body.ok && res.body.error === "approval_required") {
      console.log(`  ${label}: stopped for approval — filing request…`);
      const req = await postJson(`${RELAYER}/approval/request`, {
        orderId: auth.orderId, from: auth.from, merchant: auth.merchant,
        amount: auth.amount, validAfter: auth.validAfter, validBefore: auth.validBefore,
        v: auth.v, r: auth.r, s: auth.s,
      });
      if (!req.body.ok) throw new Error(`${label}: approval request failed: ${req.body.error}`);
      result.txs[`${label}-approval-request`] = req.body.txHash;
      const ok = await postJson(`${SIGNER}/approval-approve`, { id: req.body.requestId });
      if (!ok.body.ok) throw new Error(`${label}: approval failed: ${ok.body.error}`);
      result.txs[`${label}-approval-approve`] = ok.body.txHash;
      console.log(`  ${label}: approved by a human (request #${req.body.requestId}) — retrying…`);
      res = await relay(auth);
    }
    if (!res.body.ok) {
      const e = new Error(`${label}: relay rejected (${res.body.error}): ${res.body.message || ""}`);
      e.relayBody = res.body;
      throw e;
    }
    await publicClient.waitForTransactionReceipt({ hash: res.body.txHash });
    result.payments.push({ label, amount: amount.toString(), txHash: res.body.txHash, orderId: auth.orderId });
    result.txs[label] = res.body.txHash;
    return { auth, res: res.body };
  };

  // ---- scene 0: pre-flight ----
  const st0 = await state();
  const bal0 = await publicClient.readContract({ address: TUSD8, abi: TOKEN_ABI, functionName: "balanceOf", args: [agent.address] });
  const gas0 = await publicClient.getBalance({ address: agent.address });
  scene("0. Pre-flight", [
    `agent tUSD8: ${fmt(bal0)} · agent tQDAY: ${(Number(gas0) / 1e18).toFixed(4)}`,
    `spent today: ${fmt(st0.spentToday)} / ${fmt(st0.policy.dailyCap)} — remaining ${fmt(BigInt(st0.policy.dailyCap) - BigInt(st0.spentToday))}`,
    `demo budget: ~1.10 tUSD8 (0.10 x402 + 0.20 escrow + 0.60 approval + 0.20 subscription)`,
  ]);
  if (BigInt(st0.policy.dailyCap) - BigInt(st0.spentToday) < 1_100_000n) {
    throw new Error("daily budget does not fit the demo — aborting before spending anything");
  }

  // ---- scene 1: x402 ----
  const gate = await getJson(`${RELAYER}/x402/price-data`);
  scene("1. x402 gate — 402, then pay, then 200", [
    `GET /x402/price-data without proof: HTTP ${gate.status} — "${gate.body.message}" (${gate.body.price} raw tUSD8)`,
  ]);
  if (gate.status !== 402) throw new Error("expected HTTP 402 from the x402 gate");
  const x402 = await payWithApproval(100_000n, "x402-price-data");
  const served = await getJson(`${RELAYER}/x402/price-data?orderId=${x402.auth.orderId}&payer=${agent.address}`);
  scene("1. x402 gate — 402, then pay, then 200", [
    `paid ${fmt(100_000n)} via anipay — tx ${x402.res.txHash}`,
    `re-GET with orderId+payer: HTTP ${served.status} — resource: ${JSON.stringify(served.body.data)}`,
    `payee in the relay response: ${JSON.stringify(x402.res.payee)}${x402.res.payeeWarning ? ` (warning: ${x402.res.payeeWarning})` : ""}`,
  ]);
  if (served.status !== 200) throw new Error("expected HTTP 200 after paying for the x402 resource");

  // ---- scene 2: escrow ----
  const worker = privateKeyToAccount(generatePrivateKey());
  const workerWallet = createWalletClient({ account: worker, chain: aevum, transport: http(RPC) });
  const fundTx = await wallet.sendTransaction({ to: worker.address, value: 1_000_000_000_000_000n }); // 0.001 tQDAY for the worker's gas
  await publicClient.waitForTransactionReceipt({ hash: fundTx });
  result.txs["escrow-fund-worker"] = fundTx;
  const created = await postJson(`${SIGNER}/escrow-create`, {
    worker: worker.address, taskType: "price-data", milestones: [100000, 100000], deadlineDays: 7,
  });
  if (!created.body.ok) throw new Error(`escrow create failed: ${created.body.error}`);
  const escrowId = created.body.id;
  result.txs["escrow-create"] = created.body.txHash;
  const outputHash = keccak256(stringToHex("features-demo-deliverable-price-data"));
  const deliverTx = await workerWallet.writeContract({
    address: ESCROW, abi: ESCROW_ABI, functionName: "submitDeliverable",
    args: [BigInt(escrowId), outputHash], gas: 300_000n,
  });
  await publicClient.waitForTransactionReceipt({ hash: deliverTx });
  result.txs["escrow-deliver"] = deliverTx;
  const approve1 = await postJson(`${SIGNER}/escrow-approve`, { id: escrowId, idx: 0 });
  if (!approve1.body.ok) throw new Error(`milestone 1 approve failed: ${approve1.body.error}`);
  result.txs["escrow-approve-1"] = approve1.body.txHash;
  const approve2 = await postJson(`${SIGNER}/escrow-approve`, { id: escrowId, idx: 1 });
  if (!approve2.body.ok) throw new Error(`milestone 2 approve failed: ${approve2.body.error}`);
  result.txs["escrow-approve-2"] = approve2.body.txHash;
  const escrowAfter = (await getJson(`${RELAYER}/escrows`)).body.escrows.find((e) => e.id === escrowId);
  const workerBal = await publicClient.readContract({ address: TUSD8, abi: TOKEN_ABI, functionName: "balanceOf", args: [worker.address] });
  scene("2. Escrow — lock, deliver, release per milestone", [
    `escrow #${escrowId} created: 0.20 tUSD8 locked (2 x 0.10) to worker ${worker.address.slice(0, 10)}… — tx ${created.body.txHash}`,
    `worker submitted the deliverable (output ${outputHash.slice(0, 18)}…) — tx ${deliverTx}`,
    `payer approved milestone 1 (0.10) — tx ${approve1.body.txHash}`,
    `payer approved milestone 2 (0.10) — tx ${approve2.body.txHash}`,
    `escrow state now: ${escrowAfter.state} · released ${escrowAfter.releasedTotal} raw · worker balance ${fmt(workerBal)}`,
    `trail +3 NOT triggered: the worker is a fresh address, not a trail merchant (the +3 path with DataHub as worker is proven on the fork test).`,
  ]);
  if (escrowAfter.state !== "Completed") throw new Error(`expected escrow Completed, got ${escrowAfter.state}`);

  // ---- scene 3: payee registry ----
  const known = await getJson(`${RELAYER}/payee?name=DataHub`);
  const unknown = await getJson(`${RELAYER}/payee?name=NotARealMerchant`);
  scene("3. Payee registry — known vs unknown", [
    `resolve "DataHub": ${known.body.known ? `✓ ${known.body.name} → ${known.body.address.slice(0, 10)}… · verified=${known.body.verified} · ${known.body.businessType}` : "✗ not found"}`,
    `resolve "NotARealMerchant": ${unknown.body.known ? "✗ unexpectedly known" : "✗ not in the registry — a payment there would carry a payee warning"}`,
  ]);
  if (!known.body.known || !known.body.verified) throw new Error("expected DataHub to resolve as verified");

  // ---- scene 4: approval queue ----
  const big = await payWithApproval(600_000n, "approval-0.60");
  scene("4. Approval queue — a big payment waits for a human", [
    `0.60 tUSD8 is over the 0.50 threshold: the relayer refused it first (approval_required), the request was filed on-chain and approved by a human, then the same authorization succeeded — tx ${big.res.txHash}`,
    `payee in the relay response: ${JSON.stringify(big.res.payee)}`,
  ]);

  // ---- scene 5: subscriptions ----
  const plan = await postJson(`${RELAYER}/plan`, { merchant: MERCHANT, pricePerCall: 100000, callsPerPeriod: 5, periodDays: 30, taskType: "price-data" });
  if (!plan.body.ok) throw new Error(`plan creation failed: ${plan.body.error}`);
  result.txs["plan-create"] = plan.body.txHash;
  const sub = await postJson(`${SIGNER}/subscribe`, { planId: plan.body.planId });
  if (!sub.body.ok) throw new Error(`subscribe failed: ${sub.body.error}`);
  result.txs["subscribe"] = sub.body.txHash;
  const subsList = (await getJson(`${RELAYER}/subscriptions`)).body.subscriptions;
  const mySub = subsList.find((s) => s.planId === plan.body.planId && s.subscriber.toLowerCase() === agent.address.toLowerCase());
  if (!mySub) throw new Error("subscription not found after subscribing");
  const subId = mySub.id;
  const call1 = await payWithApproval(100_000n, "sub-call-1", { subscriptionId: subId });
  const call2 = await payWithApproval(100_000n, "sub-call-2", { subscriptionId: subId });
  const subsAfter = (await getJson(`${RELAYER}/subscriptions`)).body.subscriptions.find((s) => s.id === subId);
  scene("5. Subscriptions — metered billing, quota counts down", [
    `plan #${plan.body.planId} published (DataHub, 0.10/call, 5 calls / 30 days, price-data) — tx ${plan.body.txHash}`,
    `subscribed (sub #${subId}) — tx ${sub.body.txHash}`,
    `call 1: paid 0.10 via /relay with subscriptionId — tx ${call1.res.txHash} (metered: ${call1.res.subscriptionRecorded})`,
    `call 2: paid 0.10 via /relay with subscriptionId — tx ${call2.res.txHash} (metered: ${call2.res.subscriptionRecorded})`,
    `quota left: ${subsAfter.remainingCalls} of 5 calls`,
  ]);
  if (subsAfter.remainingCalls !== "3") throw new Error(`expected 3 calls left, got ${subsAfter.remainingCalls}`);

  // ---- scene 6: analytics + auto-pause ----
  const analytics = (await getJson(`${RELAYER}/analytics?agent=${agent.address}`)).body;
  const median = BigInt(analytics.medianRecent);
  const anomalyAmt = median * 2n > 800_000n ? median * 2n : 800_000n;
  scene("6. Analytics — the numbers", [
    `payments in the last 1,000 blocks: ${analytics.paymentsInWindow} · median recent payment: ${fmt(median)} · spent today ${fmt(analytics.spentToday)} / ${fmt(analytics.dailyCap)}`,
    `anomaly rule: a single payment >= 0.80 tUSD8 AND > 1.5x the median recent payment auto-pauses the agent`,
    `anomaly amount for this run: ${fmt(anomalyAmt)}`,
  ]);
  if (anomalyAmt > 1_000_000n || BigInt(analytics.spentToday) + anomalyAmt > BigInt(analytics.dailyCap)) {
    scene("6. Auto-pause — SKIPPED", [
      `cannot trigger the anomaly within the 1.00 per-payment cap and the remaining daily budget — the tripwire is live in code and proven on the fork, but the numbers do not fit this run.`,
    ]);
  } else {
    const auth = await sign(anomalyAmt);
    auth.taskType = "price-data";
    let res = await relay(auth);
    if (res.body.ok === false && res.body.error === "approval_required") {
      const req = await postJson(`${RELAYER}/approval/request`, {
        orderId: auth.orderId, from: auth.from, merchant: auth.merchant,
        amount: auth.amount, validAfter: auth.validAfter, validBefore: auth.validBefore,
        v: auth.v, r: auth.r, s: auth.s,
      });
      const ok = await postJson(`${SIGNER}/approval-approve`, { id: req.body.requestId });
      result.txs["anomaly-approval-request"] = req.body.txHash;
      result.txs["anomaly-approval-approve"] = ok.body.txHash;
      console.log(`  anomaly payment: approved by a human (request #${req.body.requestId}) — retrying, the tripwire should fire…`);
      res = await relay(auth);
    }
    scene("6. Auto-pause — the tripwire fires", [
      `anomalous ${fmt(anomalyAmt)} payment (approved by a human, but ${fmt(anomalyAmt)} > 1.5x median ${fmt(median)}): relayer answered ${res.status} ${res.body.error} — "${res.body.message || ""}"`,
      `no money moved: the authorization was never broadcast.`,
    ]);
    if (res.body.error !== "auto_paused") throw new Error(`expected auto_paused, got ${res.body.error}`);
    // The relayer waits for the pause receipt, but poll anyway — the pause
    // must be visible on-chain before asserting it.
    let pauseState = null;
    for (let i = 0; i < 15; i++) {
      pauseState = (await getJson(`${RELAYER}/pause?agent=${agent.address}`)).body;
      if (pauseState.paused) break;
      await new Promise((r) => setTimeout(r, 2000));
    }
    const blocked = await relay({ ...(await sign(100_000n)), taskType: "price-data" });
    scene("6. Auto-pause — paused, then resumed", [
      `pause state: paused=${pauseState.paused} · reason: "${pauseState.reason}"`,
      `a further 0.10 payment while paused: ${blocked.status} ${blocked.body.error} — "${blocked.body.message || ""}"`,
    ]);
    if (!pauseState.paused) throw new Error("expected the agent to be paused after the anomaly");
    if (blocked.body.error !== "paused") throw new Error(`expected a paused payment to fail with "paused", got ${blocked.body.error}`);
    const unpause = await postJson(`${SIGNER}/unpause`, { agent: agent.address });
    if (!unpause.body.ok) throw new Error(`unpause failed: ${unpause.body.error}`);
    result.txs["unpause"] = unpause.body.txHash;
    const pauseAfter = (await getJson(`${RELAYER}/pause?agent=${agent.address}`)).body;
    scene("6. Auto-pause — human unpaused", [
      `human unpaused the agent — tx ${unpause.body.txHash} · paused now: ${pauseAfter.paused}`,
    ]);
    if (pauseAfter.paused) throw new Error("expected the agent to be unpaused");
  }

  // ---- scene 7: policy packs ----
  const pack = await postJson(`${SIGNER}/set-policy`, { perPaymentCap: 100000, dailyCap: 1000000, merchants: [MERCHANT] });
  if (!pack.body.ok) throw new Error(`set-policy failed: ${pack.body.error}`);
  result.txs["pack-cautious"] = pack.body.txHash;
  const pol1 = (await getJson(`${RELAYER}/policy?agent=${agent.address}`)).body;
  const restore = await postJson(`${SIGNER}/set-policy`, { perPaymentCap: 1000000, dailyCap: 5000000, merchants: [MERCHANT] });
  if (!restore.body.ok) throw new Error(`policy restore failed: ${restore.body.error}`);
  result.txs["pack-standard"] = restore.body.txHash;
  const pol2 = (await getJson(`${RELAYER}/policy?agent=${agent.address}`)).body;
  scene("7. Policy packs — one click, verified, restored", [
    `applied "Peneliti hati-hati" (0.10/call, 1/day) — tx ${pack.body.txHash} · /policy now shows ${fmt(pol1.perPaymentCap)} / ${fmt(pol1.dailyCap)}`,
    `restored the standard demo policy (1/call, 5/day) — tx ${restore.body.txHash} · /policy now shows ${fmt(pol2.perPaymentCap)} / ${fmt(pol2.dailyCap)}`,
  ]);
  if (pol1.perPaymentCap !== "100000" || pol1.dailyCap !== "1000000") throw new Error("pack did not apply");
  if (pol2.perPaymentCap !== "1000000" || pol2.dailyCap !== "5000000") throw new Error("standard policy did not restore");

  // ---- scene 8: final balances ----
  const bal1 = await publicClient.readContract({ address: TUSD8, abi: TOKEN_ABI, functionName: "balanceOf", args: [agent.address] });
  const gas1 = await publicClient.getBalance({ address: agent.address });
  const st1 = await state();
  const relayerGas = await publicClient.getBalance({ address: "0x4183A345392DfC11a904e0A0921ccA36b9bd3AA6" });
  scene("8. Final balances", [
    `agent tUSD8: ${fmt(bal0)} -> ${fmt(bal1)} (spent ${fmt(bal0 - bal1)} — demo plan was ~1.10)`,
    `agent tQDAY: ${(Number(gas0) / 1e18).toFixed(4)} -> ${(Number(gas1) / 1e18).toFixed(4)}`,
    `spent today: ${fmt(st1.spentToday)} / ${fmt(st1.policy.dailyCap)}`,
    `relayer wallet tQDAY: ${(Number(relayerGas) / 1e18).toFixed(4)}`,
  ]);
  result.finalBalances = {
    agentTusd8Before: bal0.toString(), agentTusd8After: bal1.toString(),
    agentTqdayBefore: gas0.toString(), agentTqdayAfter: gas1.toString(),
    spentToday: st1.spentToday, dailyCap: st1.policy.dailyCap,
    relayerTqday: relayerGas.toString(),
  };
  writeFileSync(new URL("../features-demo-result.json", import.meta.url), JSON.stringify(result, null, 2));
  console.log("\nDemo complete. Result written to features-demo-result.json");
}

main().catch((e) => { console.error("demo failed:", e.message ?? e); process.exit(1); });
