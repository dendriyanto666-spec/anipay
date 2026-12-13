// anipay agent CLI — headless, no browser.
// The agent holds ONLY a signing key (no gas, no tQDAY). It checks its
// on-chain policy first, signs an EIP-3009 ReceiveWithAuthorization off-chain,
// and hands it to the relayer. The relayer submits it.
//
// Usage:
//   node pay.mjs pay --order <id> --amount <raw tUSD8 units, 6 decimals>
//   node pay.mjs check                         # show policy + spent today
//   node pay.mjs demo                          # full demo: check + pay 0.50 tUSD8
//   node pay.mjs negative over-cap             # sign 2 tUSD8 (relayer must reject)
//   node pay.mjs negative bad-merchant         # sign to a non-allowlisted merchant
//   node pay.mjs revoke                        # owner revokes the agent policy
//   node pay.mjs sign-only --order <id> --amount <n> [--merchant 0x..]
//     -> prints the signed authorization JSON (for the dashboard demo buttons)
//
// Env:
//   AGENT_KEY_FILE  path to agent private key (default: ~/workspace/agent_wallet/evm_testnet_private.key)
//   RELAYER_URL     default http://127.0.0.1:8787
//   ANIPAY_CONTRACT default 0x654dBE12Ab5C7f9321dd3CE147bf827E930ee76C
//   MERCHANT        default DataHub 0xf1f46bA25BF229381E3Aeef8751c9c20bd208646
//   RPC_URL         default https://rpc-test.qday.info
import { createPublicClient, createWalletClient, http, defineChain, parseAbi, keccak256, stringToHex } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";

const RPC = process.env.RPC_URL ?? "https://rpc-test.qday.info";
const RELAYER = process.env.RELAYER_URL ?? "http://127.0.0.1:8787";
const CONTRACT = process.env.ANIPAY_CONTRACT ?? "0x654dBE12Ab5C7f9321dd3CE147bf827E930ee76C";
const MERCHANT = process.env.MERCHANT ?? "0xf1f46bA25BF229381E3Aeef8751c9c20bd208646";
const EXPLORER = "https://explorer-test.qday.info";
const TUSD8 = "0x456569838f1d43009A91ebA4263147Afd7233483";

const aevum = defineChain({
  id: 44005,
  name: "Aevum Testnet",
  nativeCurrency: { name: "tQDAY", symbol: "tQDAY", decimals: 18 },
  rpcUrls: { default: { http: [RPC] } },
});

const ABI = parseAbi([
  "function policyOf(address agent) view returns (uint256 perPaymentCap, uint256 dailyCap, uint64 expiresAt, bool revoked, bool exists)",
  "function merchantAllowed(address agent, address merchant) view returns (bool)",
  "function spentToday(address agent) view returns (uint256)",
  "function isPaid(bytes32 orderId, address payer) view returns (bool)",
  "function authorizationNonce(bytes32 orderId) view returns (bytes32)",
  "function revoke(address agent)",
]);

const EIP3009_TYPES = {
  ReceiveWithAuthorization: [
    { name: "from", type: "address" },
    { name: "to", type: "address" },
    { name: "value", type: "uint256" },
    { name: "validAfter", type: "uint256" },
    { name: "validBefore", type: "uint256" },
    { name: "nonce", type: "bytes32" },
  ],
};

function loadAgent() {
  const file = process.env.AGENT_KEY_FILE ?? `${homedir()}/workspace/agent_wallet/evm_testnet_private.key`;
  let key = readFileSync(file, "utf8").trim();
  if (!key.startsWith("0x")) key = "0x" + key;
  return privateKeyToAccount(key);
}

function arg(name, def) {
  const i = process.argv.indexOf(name);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : def;
}

async function main() {
  const cmd = process.argv[2] ?? "demo";
  const agent = loadAgent();
  const publicClient = createPublicClient({ chain: aevum, transport: http(RPC) });

  const policy = async () => {
    const [p, spent] = await Promise.all([
      publicClient.readContract({ address: CONTRACT, abi: ABI, functionName: "policyOf", args: [agent.address] }),
      publicClient.readContract({ address: CONTRACT, abi: ABI, functionName: "spentToday", args: [agent.address] }),
    ]);
    return { perPaymentCap: p[0], dailyCap: p[1], expiresAt: p[2], revoked: p[3], exists: p[4], spent };
  };

  if (cmd === "check") {
    const p = await policy();
    console.log(JSON.stringify({
      agent: agent.address,
      perPaymentCap: p.perPaymentCap.toString(),
      dailyCap: p.dailyCap.toString(),
      expiresAt: Number(p.expiresAt),
      revoked: p.revoked,
      exists: p.exists,
      spentToday: p.spent.toString(),
    }, null, 2));
    return;
  }

  if (cmd === "revoke") {
    // Owner-only: the agent wallet is also the contract owner in this demo.
    const wallet = createWalletClient({ account: agent, chain: aevum, transport: http(RPC) });
    const hash = await wallet.writeContract({
      address: CONTRACT, abi: ABI, functionName: "revoke", args: [agent.address],
    });
    console.log(JSON.stringify({ ok: true, revoked: agent.address, txHash: hash, explorer: `${EXPLORER}/tx/${hash}` }, null, 2));
    return;
  }

  const signAuth = async (orderId, merchant, amount) => {
    const orderKey = keccak256(stringToHex(orderId));
    const nonce = await publicClient.readContract({
      address: CONTRACT, abi: ABI, functionName: "authorizationNonce", args: [orderKey],
    });
    // Real FiatTokenV2 requires block.timestamp > validAfter (strict): start 5s in the past.
    const validAfter = BigInt(Math.floor(Date.now() / 1000) - 5);
    const validBefore = validAfter + 3600n;
    const signature = await agent.signTypedData({
      domain: { name: "tUSD8", version: "2", chainId: 44005, verifyingContract: TUSD8 },
      types: EIP3009_TYPES,
      primaryType: "ReceiveWithAuthorization",
      message: { from: agent.address, to: CONTRACT, value: amount, validAfter, validBefore, nonce },
    });
    const r = `0x${signature.slice(2, 66)}`;
    const s = `0x${signature.slice(66, 130)}`;
    const v = Number(`0x${signature.slice(130, 132)}`);
    return { orderId: orderKey, orderLabel: orderId, from: agent.address, merchant, amount: amount.toString(), validAfter: validAfter.toString(), validBefore: validBefore.toString(), v, r, s };
  };

  const relay = async (auth) => {
    const res = await fetch(`${RELAYER}/relay`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(auth),
    });
    const body = await res.json();
    return { status: res.status, body };
  };

  if (cmd === "sign-only") {
    const orderId = arg("--order", `order-${Date.now()}`);
    const amount = BigInt(arg("--amount", "500000"));
    const merchant = arg("--merchant", MERCHANT);
    const auth = await signAuth(orderId, merchant, amount);
    console.log(JSON.stringify(auth));
    return;
  }

  if (cmd === "negative") {
    const kind = process.argv[3];
    if (kind === "over-cap") {
      const auth = await signAuth(`order-neg-cap-${Date.now()}`, MERCHANT, 2000000n);
      console.log(JSON.stringify(await relay(auth), null, 2));
    } else if (kind === "bad-merchant") {
      const auth = await signAuth(`order-neg-merchant-${Date.now()}`, "0x0000000000000000000000000000000000000001", 500000n);
      console.log(JSON.stringify(await relay(auth), null, 2));
    } else {
      console.error("unknown negative demo: use over-cap | bad-merchant");
      process.exit(1);
    }
    return;
  }

  // pay / demo
  const orderId = arg("--order", `order-${Date.now()}`);
  const amount = BigInt(arg("--amount", "500000")); // 0.50 tUSD8
  const p = await policy();
  if (!p.exists) throw new Error("no policy for this agent");
  if (p.revoked) throw new Error("policy revoked — payment refused before signing");
  if (p.expiresAt !== 0n && BigInt(Math.floor(Date.now() / 1000)) > p.expiresAt) {
    throw new Error("policy expired — payment refused before signing");
  }
  const allowed = await publicClient.readContract({
    address: CONTRACT, abi: ABI, functionName: "merchantAllowed", args: [agent.address, MERCHANT],
  });
  if (!allowed) throw new Error("merchant not on allowlist — payment refused before signing");
  if (amount > p.perPaymentCap) throw new Error(`amount exceeds per-payment cap ${p.perPaymentCap}`);
  if (p.spent + amount > p.dailyCap) throw new Error(`daily cap ${p.dailyCap} would be exceeded`);
  const already = await publicClient.readContract({
    address: CONTRACT, abi: ABI, functionName: "isPaid", args: [keccak256(stringToHex(orderId)), agent.address],
  });
  if (already) throw new Error("order already paid");
  console.log(`policy ok: ${amount} <= cap ${p.perPaymentCap}, spent today ${p.spent}/${p.dailyCap}`);
  const auth = await signAuth(orderId, MERCHANT, amount);
  console.log("signed EIP-3009 authorization (no gas used by agent)");
  const result = await relay(auth);
  console.log(JSON.stringify(result, null, 2));
  if (result.body?.ok) {
    console.log(`PAID: ${amount} raw tUSD8 -> DataHub, tx ${result.body.txHash}`);
  }
}

main().catch((e) => { console.error("error:", e.message ?? e); process.exit(1); });
