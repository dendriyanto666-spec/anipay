// DEMO-ONLY local signer server. Serves fresh EIP-3009 authorizations signed by
// the agent key, and the owner-only revoke action, so the dashboard demo can run
// one-click without ever putting a key in the browser.
// NEVER deploy this: the agent key must never leave this machine. The production
// relayer (Cloudflare Worker) holds ONLY the relayer key and never signs for the agent.
// Usage: node signer-server.mjs  (port 8788)
import http from "node:http";
import { readFileSync } from "node:fs";
import { createPublicClient, createWalletClient, http as httpTransport, defineChain, parseAbi, keccak256, stringToHex, toHex } from "viem";
import { privateKeyToAccount } from "viem/accounts";

const CHAIN = defineChain({ id: 44005, name: "Aevum testnet", nativeCurrency: { name: "tQDAY", symbol: "tQDAY", decimals: 18 }, rpcUrls: { default: { http: ["https://rpc-test.qday.info"] } } });
const RPC = "https://rpc-test.qday.info";
const CONTRACT = "0x654dBE12Ab5C7f9321dd3CE147bf827E930ee76C";
const TUSD8 = "0x456569838f1d43009A91ebA4263147Afd7233483";
const ESCROW = "0x1aa1A810335D46210caaEF79e8770554D3F20036";
const QUEUE = "0xfA4A62B945619dd3143A14381701c0a6c76BADd6";
const GUARD = "0x3672439480B6503E69eA5CD87AD5a775BfBb9Cfd";
const SUBS = "0x1CDFBBf1CC4AD79382C9DF3f7f396bCf549E04aD";
const ABI = parseAbi([
  "function authorizationNonce(bytes32) view returns (uint256)",
  "function revoke(address)",
  "function setPolicy(address agent, uint256 perPaymentCap, uint256 dailyCap, uint64 expiresAt)",
  "function setMerchantAllowed(address agent, address merchant, bool allowed)",
]);
const GUARD_ABI = parseAbi(["function pause(address agent, string reason)", "function unpause(address agent)"]);
const QUEUE_ABI = parseAbi(["function approve(uint256 id)", "function reject(uint256 id)"]);
const SUBS_ABI = parseAbi(["function subscribe(uint256 planId)", "function cancel(uint256 subId)"]);
const ESCROW_ABI = parseAbi([
  "function approveMilestone(uint256 id, uint256 idx)",
  "function refundAfterTimeout(uint256 id)",
  "function create(address worker, bytes32 taskType, uint256[] milestones, uint64 deadline) returns (uint256)",
  "function escrowCount() view returns (uint256)",
]);
const TOKEN_ABI = parseAbi(["function approve(address spender, uint256 amount)"]);
const DOMAIN = { name: "tUSD8", version: "2", chainId: 44005, verifyingContract: TUSD8 };
const TYPES = { ReceiveWithAuthorization: [
  { name: "from", type: "address" }, { name: "to", type: "address" }, { name: "value", type: "uint256" },
  { name: "validAfter", type: "uint256" }, { name: "validBefore", type: "uint256" }, { name: "nonce", type: "bytes32" },
] };

let key = readFileSync(process.env.AGENT_KEY_FILE || `${process.env.HOME}/workspace/agent_wallet/evm_testnet_private.key`, "utf8").trim();
if (!key.startsWith("0x")) key = "0x" + key;
const account = privateKeyToAccount(key);
const publicClient = createPublicClient({ chain: CHAIN, transport: httpTransport(RPC) });
const walletClient = createWalletClient({ account, chain: CHAIN, transport: httpTransport(RPC) });

async function signAuth(orderLabel, merchant, amount) {
  const orderKey = keccak256(stringToHex(orderLabel));
  const nonce = await publicClient.readContract({ address: CONTRACT, abi: ABI, functionName: "authorizationNonce", args: [orderKey] });
  // walletClient.signTypedData validates strictly: bytes32 nonce must be a hex string.
  const nonceHex = toHex(nonce, { size: 32 });
  const now = BigInt(Math.floor(Date.now() / 1000));
  const validAfter = now - 5n;
  const validBefore = validAfter + 3600n;
  const message = { from: account.address, to: CONTRACT, value: amount, validAfter, validBefore, nonce: nonceHex };
  const signature = await walletClient.signTypedData({ account, domain: DOMAIN, types: TYPES, primaryType: "ReceiveWithAuthorization", message });
  return {
    orderId: orderKey, orderLabel, from: account.address, merchant, amount: amount.toString(),
    validAfter: validAfter.toString(), validBefore: validBefore.toString(),
    v: Number(`0x${signature.slice(130, 132)}`), r: `0x${signature.slice(2, 66)}`, s: `0x${signature.slice(66, 130)}`,
  };
}

async function readJson(req) {
  const chunks = [];
  for await (const c of req) chunks.push(c);
  const raw = Buffer.concat(chunks).toString("utf8");
  return raw ? JSON.parse(raw) : {};
}

async function writeTx(res, fn) {
  const txHash = await fn();
  await publicClient.waitForTransactionReceipt({ hash: txHash });
  res.writeHead(200, { "content-type": "application/json" });
  res.end(JSON.stringify({ ok: true, txHash, explorer: `https://explorer-test.qday.info/tx/${txHash}` }));
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, "http://127.0.0.1:8788");
  res.setHeader("Access-Control-Allow-Origin", "*");
  try {
    if (url.pathname === "/sign" && req.method === "GET") {
      const amount = BigInt(url.searchParams.get("amount") || "500000");
      const merchant = url.searchParams.get("merchant") || "0xf1f46bA25BF229381E3Aeef8751c9c20bd208646";
      const auth = await signAuth(`order-web-${Date.now()}`, merchant, amount);
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify(auth));
    } else if (url.pathname === "/revoke" && req.method === "POST") {
      const txHash = await walletClient.writeContract({ address: CONTRACT, abi: ABI, functionName: "revoke", args: [account.address] });
      await publicClient.waitForTransactionReceipt({ hash: txHash });
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({ ok: true, txHash, explorer: `https://explorer-test.qday.info/tx/${txHash}` }));
    } else if (url.pathname === "/pause" && req.method === "POST") {
      const body = await readJson(req);
      await writeTx(res, () => walletClient.writeContract({ address: GUARD, abi: GUARD_ABI, functionName: "pause", args: [body.agent || account.address, body.reason || "paused from the dashboard"] }));
    } else if (url.pathname === "/unpause" && req.method === "POST") {
      const body = await readJson(req);
      await writeTx(res, () => walletClient.writeContract({ address: GUARD, abi: GUARD_ABI, functionName: "unpause", args: [body.agent || account.address] }));
    } else if (url.pathname === "/approval-approve" && req.method === "POST") {
      const body = await readJson(req);
      await writeTx(res, () => walletClient.writeContract({ address: QUEUE, abi: QUEUE_ABI, functionName: "approve", args: [BigInt(body.id)] }));
    } else if (url.pathname === "/approval-reject" && req.method === "POST") {
      const body = await readJson(req);
      await writeTx(res, () => walletClient.writeContract({ address: QUEUE, abi: QUEUE_ABI, functionName: "reject", args: [BigInt(body.id)] }));
    } else if (url.pathname === "/set-policy" && req.method === "POST") {
      // Apply one policy pack: caps + allowlist (demo packs all use DataHub).
      const body = await readJson(req);
      const perPaymentCap = BigInt(body.perPaymentCap);
      const dailyCap = BigInt(body.dailyCap);
      const merchants = body.merchants || ["0xf1f46bA25BF229381E3Aeef8751c9c20bd208646"];
      const txHash = await walletClient.writeContract({ address: CONTRACT, abi: ABI, functionName: "setPolicy", args: [account.address, perPaymentCap, dailyCap, 0n] });
      await publicClient.waitForTransactionReceipt({ hash: txHash });
      const txs = [txHash];
      for (const m of merchants) {
        const h = await walletClient.writeContract({ address: CONTRACT, abi: ABI, functionName: "setMerchantAllowed", args: [account.address, m, true] });
        await publicClient.waitForTransactionReceipt({ hash: h });
        txs.push(h);
      }
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({ ok: true, txHash, txHashes: txs, explorer: `https://explorer-test.qday.info/tx/${txHash}` }));
    } else if (url.pathname === "/subscribe" && req.method === "POST") {
      const body = await readJson(req);
      await writeTx(res, () => walletClient.writeContract({ address: SUBS, abi: SUBS_ABI, functionName: "subscribe", args: [BigInt(body.planId)] }));
    } else if (url.pathname === "/cancel-sub" && req.method === "POST") {
      const body = await readJson(req);
      await writeTx(res, () => walletClient.writeContract({ address: SUBS, abi: SUBS_ABI, functionName: "cancel", args: [BigInt(body.subId)] }));
    } else if (url.pathname === "/escrow-create" && req.method === "POST") {
      const body = await readJson(req);
      const milestones = (body.milestones || [100000, 100000]).map((x) => BigInt(x));
      const total = milestones.reduce((a, b) => a + b, 0n);
      const deadline = BigInt(Math.floor(Date.now() / 1000) + (Number(body.deadlineDays || 7) * 86400));
      const before = await publicClient.readContract({ address: ESCROW, abi: ESCROW_ABI, functionName: "escrowCount" });
      const approveTx = await walletClient.writeContract({ address: TUSD8, abi: TOKEN_ABI, functionName: "approve", args: [ESCROW, total] });
      await publicClient.waitForTransactionReceipt({ hash: approveTx });
      // taskType on-chain is keccak256(label), same as the relayer computes it.
      const taskType = keccak256(stringToHex(body.taskType || "price-data"));
      const txHash = await walletClient.writeContract({ address: ESCROW, abi: ESCROW_ABI, functionName: "create", args: [body.worker || "0xf1f46bA25BF229381E3Aeef8751c9c20bd208646", taskType, milestones, deadline] });
      await publicClient.waitForTransactionReceipt({ hash: txHash });
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({ ok: true, id: Number(before), txHash, explorer: `https://explorer-test.qday.info/tx/${txHash}` }));
    } else if (url.pathname === "/escrow-approve" && req.method === "POST") {
      const body = await readJson(req);
      await writeTx(res, () => walletClient.writeContract({ address: ESCROW, abi: ESCROW_ABI, functionName: "approveMilestone", args: [BigInt(body.id), BigInt(body.idx)] }));
    } else if (url.pathname === "/escrow-refund" && req.method === "POST") {
      const body = await readJson(req);
      await writeTx(res, () => walletClient.writeContract({ address: ESCROW, abi: ESCROW_ABI, functionName: "refundAfterTimeout", args: [BigInt(body.id)] }));
    } else {
      res.writeHead(404, { "content-type": "application/json" });
      res.end(JSON.stringify({ ok: false, error: "not_found" }));
    }
  } catch (e) {
    res.writeHead(500, { "content-type": "application/json" });
    res.end(JSON.stringify({ ok: false, error: String(e) }));
  }
});
server.listen(8788, () => console.log("anipay signer (demo-only, local) on http://127.0.0.1:8788"));
