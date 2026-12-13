// anipay "sarang tumbuh" demo — the nest grows (feature 9: Galian + Jejak Teruji).
// Live on Aevum testnet. Scenes:
//   0. Tanah kosong — the nest is empty (fresh deploy).
//   1. Jejak pertama — first payment 0.10 tUSD8 for price-data forms the tunnel
//      (strength still 0: strength comes only from proven use, not payments).
//   2. Pembibitan — the nursery cap is real: a 0.50 payment is REJECTED while
//      the room is still a nursery (cap 0.10). No money moves.
//   3. Bukti pakai — 5 payments x 0.10, each with a receipt + an attestation
//      from a DISTINCT downstream consumer (Analyzer-1..5) proving the output
//      was used. After the 5th, the contract digs the room by itself.
//   4. Gali — the room is Dug: cap rises 0.10 -> 1.00, median price 0.10.
//   5. Cap naik — a 0.50 payment now SUCCEEDS (it was rejected in scene 2).
//   6. Peta hidup — final nest state + balances.
//
// The collapse act is NOT run live (it needs 14 days of evaporation) — it is
// proven on the local fork with a time-warp: forge test --match-path
// 'test/fork/trail-nest.fork.t.sol' --fork-url http://127.0.0.1:8555.
// Same mechanism, only time is sped up.
//
// Usage: node nest-demo.mjs
// Env: AGENT_KEY_FILE, RELAYER_URL (default http://127.0.0.1:8787),
//      SIGNER_URL (default http://127.0.0.1:8788), RPC_URL.
// Writes app/nest-demo-result.json (one level up from this script).
import {
  createPublicClient,
  createWalletClient,
  http,
  defineChain,
  parseAbi,
  keccak256,
  stringToHex,
  encodeAbiParameters,
  parseAbiParameters,
} from "viem";
import { privateKeyToAccount, generatePrivateKey } from "viem/accounts";
import { readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";

const RPC = process.env.RPC_URL ?? "https://rpc-test.qday.info";
const RELAYER = process.env.RELAYER_URL ?? "http://127.0.0.1:8787";
const SIGNER = process.env.SIGNER_URL ?? "http://127.0.0.1:8788";
const ANIPAY = "0x654dBE12Ab5C7f9321dd3CE147bf827E930ee76C";
const TRAIL = "0xf8f8eE7Fbf81D21952660D8b118754Cc629c2d38";
const NEST = "0x0e531663CC2C5A121f6e7793402A646c7b321354";
const MERCHANT = "0xf1f46bA25BF229381E3Aeef8751c9c20bd208646"; // DataHub
const TUSD8 = "0x456569838f1d43009A91ebA4263147Afd7233483";
const EXPLORER = "https://explorer-test.qday.info";
const TASK_LABEL = process.env.TASK_LABEL ?? "price-data";
const TASK = keccak256(stringToHex(TASK_LABEL));
const NURSERY_PAYMENT = 100_000n; // 0.10 tUSD8
const ROOM_PAYMENT = 500_000n; // 0.50 tUSD8
const fmt = (raw) => (Number(raw) / 1e6).toFixed(2) + " tUSD8";

const aevum = defineChain({
  id: 44005,
  name: "Aevum Testnet",
  nativeCurrency: { name: "tQDAY", symbol: "tQDAY", decimals: 18 },
  rpcUrls: { default: { http: [RPC] } },
});

const TRAIL_ABI = parseAbi([
  "function noteSettlement(bytes32 taskType, address merchant, address payer, uint256 amount, bytes32 orderId)",
  "function settlementNoted(bytes32 orderId) view returns (bool)",
  "function recordReceipt(bytes32 taskType, bytes32 orderId, bytes32 outputHash, bytes32 jobId) returns (bytes32 receiptId)",
  "function attestConsumption(address consumer, bytes32 receiptId, bytes32 consumerJob, uint256 nonce, uint256 deadline, uint8 v, bytes32 r, bytes32 s)",
  "function attestationNonce(address consumer) view returns (uint256)",
  "function effectiveStrength(bytes32 taskType, address merchant) view returns (uint256)",
  "function bestMerchant(bytes32 taskType) view returns (address merchant, uint256 strength)",
  "function trailPrice(bytes32 taskType) view returns (uint256)",
]);
const NEST_ABI = parseAbi([
  "function chamberOf(bytes32 taskType) view returns ((bytes32 taskType, address preferredMerchant, uint256 cap, uint256 dailyCap, uint256 priceMedian, uint8 state, uint256 dugAt) chamber, uint256 strength)",
  "function capFor(bytes32 taskType) view returns (uint256, uint256)",
]);
const TOKEN_ABI = parseAbi(["function balanceOf(address account) view returns (uint256)"]);

// viem decodes a struct return as a named object (and a multi-value return
// as an array) — read struct fields by name, falling back to the index.
const field = (obj, name, idx) => (obj && obj[name] !== undefined ? obj[name] : obj[idx]);

const ATTEST_TYPES = {
  ConsumptionAttestation: [
    { name: "consumer", type: "address" },
    { name: "receiptId", type: "bytes32" },
    { name: "consumerJob", type: "bytes32" },
    { name: "nonce", type: "uint256" },
    { name: "deadline", type: "uint256" },
  ],
};

function loadAgent() {
  const file = process.env.AGENT_KEY_FILE ?? `${homedir()}/workspace/agent_wallet/evm_testnet_private.key`;
  let key = readFileSync(file, "utf8").trim();
  if (!key.startsWith("0x")) key = "0x" + key;
  return privateKeyToAccount(key);
}

const result = { scenes: [], payments: [], attestations: [], txs: {} };
function scene(title, lines) {
  console.log(`\n=== ${title} ===`);
  for (const l of lines) console.log("  " + l);
  result.scenes.push({ title, lines });
}

async function main() {
  const agent = loadAgent();
  const publicClient = createPublicClient({ chain: aevum, transport: http(RPC) });
  const wallet = createWalletClient({ account: agent, chain: aevum, transport: http(RPC) });

  const nestState = async () => {
    const r = await fetch(`${RELAYER}/nest`);
    return r.json();
  };
  const trailStrength = async () =>
    publicClient.readContract({ address: TRAIL, abi: TRAIL_ABI, functionName: "effectiveStrength", args: [TASK, MERCHANT] });
  const capFor = async () =>
    publicClient.readContract({ address: NEST, abi: NEST_ABI, functionName: "capFor", args: [TASK] });
  const chamber = async () =>
    publicClient.readContract({ address: NEST, abi: NEST_ABI, functionName: "chamberOf", args: [TASK] });

  // ---- scene 0: the nest as it stands (empty ground for a fresh task) ----
  const n0 = await nestState();
  const [cap0] = await capFor();
  scene(`0. Keadaan sarang — ${TASK_LABEL}`, [
    `chambers on-chain: ${n0.chambers.length}${n0.chambers.length ? ` (${n0.chambers.map((c) => `${c.label}=${c.state}`).join(", ")})` : " — empty ground"}`,
    `cap for ${TASK_LABEL} right now: ${fmt(cap0)} (nursery until its trail is proven)`,
    `queen: dig at ${n0.queen.digThreshold} proven-use points, collapse below ${n0.queen.collapseThreshold}, nursery cap ${fmt(n0.queen.nurseryPerPaymentCap)}, room cap ${fmt(n0.queen.roomPerPaymentCap)}`,
  ]);

  // ---- payment helper: sign via the demo signer, relay with taskType ----
  const pay = async (amount, label) => {
    const auth = await (await fetch(`${SIGNER}/sign?amount=${amount}&merchant=${MERCHANT}`)).json();
    auth.taskType = TASK_LABEL;
    const res = await fetch(`${RELAYER}/relay`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(auth),
    });
    const body = await res.json();
    if (!body.ok) {
      const e = new Error(`${label}: relay rejected (${body.error}): ${body.message || ""}`);
      e.relayBody = body;
      throw e;
    }
    // Wait for the relayer's trail deposit to land (or note it ourselves)
    // BEFORE any attestation — otherwise the attestation would land on a
    // trail that is not yet listed and the auto-dig would miss it.
    if (body.trailNoted && body.trailNoteTx) {
      await publicClient.waitForTransactionReceipt({ hash: body.trailNoteTx });
    } else {
      const h = await wallet.writeContract({
        address: TRAIL, abi: TRAIL_ABI, functionName: "noteSettlement",
        args: [TASK, MERCHANT, agent.address, amount, auth.orderId],
        gas: 300_000n,
      });
      await publicClient.waitForTransactionReceipt({ hash: h });
      result.txs[`noteSettlement-${label}`] = h;
    }
    await publicClient.waitForTransactionReceipt({ hash: body.txHash });
    result.payments.push({ label, amount: amount.toString(), txHash: body.txHash, orderId: auth.orderId });
    return { auth, body };
  };

  // ---- scene 1: first trail ----
  const first = await pay(NURSERY_PAYMENT, "payment-1");
  result.txs["payment-1"] = first.body.txHash;
  const s1 = await trailStrength();
  const [cap1] = await capFor();
  scene("1. Jejak pertama", [
    `paid ${fmt(NURSERY_PAYMENT)} to DataHub — tx ${first.body.txHash}`,
    `explorer: ${EXPLORER}/tx/${first.body.txHash}`,
    `trail noted on-chain (relayer: ${first.body.trailNoted ? "yes" : "no, noted by agent"})`,
    `trail strength: ${s1} pts — a payment alone adds NO strength, only the tunnel`,
    `cap for ${TASK_LABEL}: ${fmt(cap1)} (nursery)`,
  ]);

  // ---- scene 2: nursery cap is real ----
  const authBig = await (await fetch(`${SIGNER}/sign?amount=${ROOM_PAYMENT}&merchant=${MERCHANT}`)).json();
  authBig.taskType = TASK_LABEL;
  const rej = await fetch(`${RELAYER}/relay`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(authBig),
  });
  const rejBody = await rej.json();
  scene("2. Pembibitan — the nursery cap bites", [
    `tried ${fmt(ROOM_PAYMENT)} while ${TASK_LABEL} is still a nursery:`,
    `relayer: ${rej.status} ${rejBody.error} — "${rejBody.message}"`,
    `no money moved; the authorization was never broadcast.`,
  ]);
  if (rejBody.ok) throw new Error("expected the 0.50 payment to be rejected in the nursery");

  // ---- scene 3: proven use (5 distinct consumers) ----
  const analyzers = Array.from({ length: 5 }, () => privateKeyToAccount(generatePrivateKey()));
  for (let i = 0; i < 5; i++) {
    const n = i + 1;
    const p = n === 1 ? first : await pay(NURSERY_PAYMENT, `payment-${n}`);
    if (n > 1) result.txs[`payment-${n}`] = p.body.txHash;
    const orderId = p.auth.orderId;
    const outputHash = keccak256(stringToHex(`nest-demo-output-${n}`));
    const jobId = keccak256(stringToHex(`nest-demo-job-${n}`));
    const receiptId = keccak256(encodeAbiParameters(
      parseAbiParameters("bytes32, address, address, bytes32, bytes32"),
      [TASK, MERCHANT, agent.address, outputHash, jobId],
    ));
    const receiptTx = await wallet.writeContract({
      address: TRAIL, abi: TRAIL_ABI, functionName: "recordReceipt",
      args: [TASK, orderId, outputHash, jobId],
      gas: 300_000n,
    });
    await publicClient.waitForTransactionReceipt({ hash: receiptTx });
    // Analyzer-n signs that it used this output in its own job.
    const consumer = analyzers[i];
    const consumerJob = keccak256(stringToHex(`analyzer-${n}-job`));
    const nonce = await publicClient.readContract({
      address: TRAIL, abi: TRAIL_ABI, functionName: "attestationNonce", args: [consumer.address],
    });
    const deadline = BigInt(Math.floor(Date.now() / 1000) + 3600);
    const signature = await consumer.signTypedData({
      domain: { name: "Trail", version: "1", chainId: 44005, verifyingContract: TRAIL },
      types: ATTEST_TYPES,
      primaryType: "ConsumptionAttestation",
      message: { consumer: consumer.address, receiptId, consumerJob, nonce, deadline },
    });
    // Explicit gas: attestConsumption triggers the Nest dig check in a nested
    // call (try/catch). eth_estimateGas underestimates that — it converges on
    // the cost of the attestation alone, because the outer tx still succeeds
    // when the nested call starves. Without an explicit limit the dig check
    // runs out of gas and the room never digs (found live 27 Nov ~22:50:
    // attest-5's nested checkDig got 4,977 gas, "out of gas", room stayed
    // Nursery until a manual checkDig). 800k covers attestation + dig.
    const attestTx = await wallet.writeContract({
      address: TRAIL, abi: TRAIL_ABI, functionName: "attestConsumption",
      args: [
        consumer.address, receiptId, consumerJob, nonce, deadline,
        Number(`0x${signature.slice(130, 132)}`),
        `0x${signature.slice(2, 66)}`,
        `0x${signature.slice(66, 130)}`,
      ],
      gas: 800_000n,
    });
    await publicClient.waitForTransactionReceipt({ hash: attestTx });
    result.attestations.push({ n, consumer: consumer.address, receiptTx, attestTx });
    result.txs[`receipt-${n}`] = receiptTx;
    result.txs[`attest-${n}`] = attestTx;
    const s = await trailStrength();
    console.log(`  proof ${n}/5: Analyzer-${n} (${consumer.address.slice(0, 10)}…) attested — strength now ${s} pts`);
  }
  scene("3. Bukti pakai — 5 distinct consumers", [
    `5 payments x ${fmt(NURSERY_PAYMENT)} (total ${fmt(NURSERY_PAYMENT * 5n)}) + 5 receipts + 5 attestations`,
    `each attestation is a different downstream consumer proving it used DataHub's output`,
    `strength after 5th attestation: ${await trailStrength()} pts`,
  ]);

  // ---- scene 4: dug ----
  const [ch, strength] = await chamber();
  const stateIdx = Number(field(ch, "state", 5));
  const stateName = ["Nursery", "Dug", "Collapsed"][stateIdx];
  scene("4. Gali — the room dug itself", [
    `chamber ${TASK_LABEL}: ${stateName}`,
    `preferred merchant: ${field(ch, "preferredMerchant", 1)} (DataHub)`,
    `cap: ${fmt(field(ch, "cap", 2))} per payment (was ${fmt(n0.queen.nurseryPerPaymentCap)} in the nursery)`,
    `daily cap: ${fmt(field(ch, "dailyCap", 3))}`,
    `median settlement price: ${fmt(field(ch, "priceMedian", 4))}`,
    `strength: ${strength} pts`,
  ]);
  if (stateName !== "Dug") throw new Error(`expected the room to be Dug, got ${stateName}`);

  // ---- scene 5: the cap really rose ----
  const sixth = await pay(ROOM_PAYMENT, "payment-6");
  result.txs["payment-6"] = sixth.body.txHash;
  scene("5. Cap naik — the same 0.50 now works", [
    `paid ${fmt(ROOM_PAYMENT)} to DataHub — tx ${sixth.body.txHash}`,
    `explorer: ${EXPLORER}/tx/${sixth.body.txHash}`,
    `the payment rejected in scene 2 now succeeds: the room is dug, cap is ${fmt(field(ch, "cap", 2))}`,
  ]);

  // ---- scene 6: final state ----
  const n1 = await nestState();
  const agentBal = await publicClient.readContract({ address: TUSD8, abi: TOKEN_ABI, functionName: "balanceOf", args: [agent.address] });
  const merchantBal = await publicClient.readContract({ address: TUSD8, abi: TOKEN_ABI, functionName: "balanceOf", args: [MERCHANT] });
  const agentGas = await publicClient.getBalance({ address: agent.address });
  scene("6. Peta hidup — final nest state", [
    `chambers: ${n1.chambers.map((c) => `${c.label}=${c.state}(${c.strength} pts, cap ${fmt(c.cap)})`).join(", ")}`,
    `agent tUSD8: ${fmt(agentBal)} · DataHub tUSD8: ${fmt(merchantBal)} · agent tQDAY: ${(Number(agentGas) / 1e18).toFixed(4)}`,
    `dashboard: http://127.0.0.1:8080/ (Nest map card)`,
    `collapse is proven on the fork (forge test), not live — it needs 14 days of evaporation.`,
  ]);
  result.finalNest = n1;
  result.finalBalances = {
    agentTusd8: agentBal.toString(),
    merchantTusd8: merchantBal.toString(),
    agentTqday: agentGas.toString(),
  };
  writeFileSync(new URL("../nest-demo-result.json", import.meta.url), JSON.stringify(result, null, 2));
  console.log("\nDemo complete. Result written to nest-demo-result.json");
}

main().catch((e) => { console.error("demo failed:", e.message ?? e); process.exit(1); });
