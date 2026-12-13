# anipay — gasless, capped payments for AI agents

**Aevum Builder Challenge #1** · Native AI Assistants track · deadline 11 Dec 2026 15:00 WIB ·
prize $1,500 USDT (1st $800 / 2nd $500 / 3rd $200).

An agent that wants to pay for something today has two bad options: a human approves
every time (the agent is not autonomous), or the agent holds a wallet key with
unbounded balance and gas (one leak or prompt injection and everything is gone).
anipay separates **signing power** from **spending power**:

- The agent holds **only a signing key** — no gas, no full-power key.
- It signs one **EIP-3009** authorization: one order, one merchant, one exact amount.
- The **anipay contract** enforces the policy on-chain: per-payment cap, daily cap,
  merchant allowlist, expiry, instant revoke.
- A **relayer** (Cloudflare Workers, viem only) only delivers the signature — it can
  only submit the exact signed authorization, so it cannot redirect funds.

## Demo story (verified live)

Agent **Slamet** pays mock merchant **DataHub 0.50 tUSD8/call** for API/data.

| Item | Value |
|---|---|
| Contract | `0x654dBE12Ab5C7f9321dd3CE147bf827E930ee76C` (Aevum testnet, chain 44005) |
| tUSD8 | `0x456569838f1d43009A91ebA4263147Afd7233483` (6 decimals, EIP-2612 + EIP-3009) |
| Agent | `0xBC49bB357eC028Ad195821627b2f4c4eF92ac984` |
| Merchant (DataHub) | `0xf1f46bA25BF229381E3Aeef8751c9c20bd208646` |
| Policy | per-payment cap **1 tUSD8** · daily cap **5 tUSD8** · allowlist DataHub only · 1-hour signature window · expires 30 days after deploy |
| Relayer wallet | `0x4183A345392DfC11a904e0A0921ccA36b9bd3AA6` (demo-only, funded 0.05 tQDAY; rotated 27 Nov 2026) |

Verified on-chain (27 Nov 2026): two real payments of 0.50 tUSD8 via the relayer
(tx `0xb27f7be6…`, `0x7c2e9285…`), merchant balance 1.00 tUSD8, agent 4.00 tUSD8,
spent today 1.00/5.00 tUSD8, `Paid` events emitted. All three negative demos verified
rejected: over-cap 2 tUSD8, non-allowlisted merchant, revoke → next authorization fails.

## The weapon — the nest digs itself (feature 9, the main feature)

**Combined "Galian" + "Jejak Teruji"** (user decision 27 Nov 2026 ~22:20 WIB).
Outcome-linked pheromone trails + emergent architecture for merchant discovery in
AI-agent payment networks. Not a new crypto algorithm, not a world-first — the honest
claim is that no payment system has emergent architecture yet.

| Item | Value |
|---|---|
| Trail (Jejak Teruji) | `0xf8f8eE7Fbf81D21952660D8b118754Cc629c2d38` |
| Nest (Galian) | `0x0e531663CC2C5A121f6e7793402A646c7b321354` |
| Deploy tx (Trail) | `0x4e86abf344b1184d04d7552ba1315ca4b3f89483928cf5febbdfb32f71fbc513` |
| Deploy tx (Nest) | `0x516d538174846a95f3ee02a154780579dfa140dda9e9d6822506926447e20ccf` |
| Queen (owner) | agent `0xBC49bB357eC028Ad195821627b2f4c4eF92ac984` |

How it works — a trail is a `(taskType → merchant)` tunnel. Its strength counts
**proven downstream consumption, not raw payment volume**:

1. A payment succeeds → the relayer notes the settlement on Trail (tunnel formed,
   strength still 0; the amount feeds the median settlement price).
2. The merchant's output is recorded (`recordReceipt`, bound to the real settled
   payment via its orderId).
3. A downstream consumer that actually uses that output signs an EIP-712
   `ConsumptionAttestation` (bound to its own identity + job). Each **distinct**
   consumer adds +1 dig point. A merchant can never attest its own output; a
   consumer counts once per trail (wash-trading mitigation). Nonces stop replays.
4. At **5 points** the Nest digs the room by itself (`checkDig`, called
   automatically from the attestation): the taskType's cap rises from the nursery
   **0.10 tUSD8** to the queen max **1 tUSD8** per payment (daily 1 → 5 tUSD8),
   and the preferred merchant + median price are recorded.
5. Strength **evaporates** (halves every 7 days, lazy, from `block.timestamp`).
   Below **2 points** anyone may collapse the room (`collapseIfWeak`); a dispute
   slashes the trail to zero instantly (`slashTrail`, queen only). A collapsed room
   can be dug again if its trail recovers. The queen sets only global params and
   may dig / seal manually.

Verified live (27 Nov 2026, `app/agent/nest-demo.mjs` — two rooms dug):

- **price-data**: 5 payments × 0.10 + 5 receipts + 5 distinct attestations →
  room Dug, cap 0.10 → 1.00, median 0.10. (Its first auto-dig starved on gas —
  see BUILD-LOG §6 — the room was dug by the permissionless `checkDig`,
  tx `0xba9d154d…`.)
- **weather-data**: same arc with the gas fix → the room dug **automatically
  inside the 5th attestation tx** (`0x433693f8…`, `ChamberDug` in the same receipt).
- Nursery cap proven real: a 0.50 payment was **rejected** (`over_task_cap`) while
  each room was a nursery, then the same 0.50 **succeeded** after the dig
  (tx `0x9247d9d4…`).
- Collapse proven on the local fork with a 14-day time-warp (same mechanism, only
  time sped up): strength 5 → 1, room Collapsed, cap back to nursery.
- Dashboard: the nest map (`Nest map — live zones`) renders chambers live from
  `/nest` — rooms appear, grow, shrink and collapse; the explanation sits
  **below** the zone grid. The relayer enforces the nest cap on top of the policy
  cap when a `taskType` is given (`POST /relay` with `taskType: "price-data"`).

Final balances after the demo: agent **2.50 tUSD8** · DataHub **2.50 tUSD8** ·
spent today 2.50/5.00 · agent 0.9432 tQDAY · relayer 0.0459 tQDAY.

Honest limits: **escrow now locks funds** (feature 1) and the collapse sweep is
implemented — `Escrow.collapseSweep` refunds the remaining locked funds to the
payer when the room for that taskType is Collapsed. `taskType` is caller-asserted (it is not part of the anipay payment record);
the payment itself is verified on-chain and the dig gate needs distinct-consumer
proof, so a mislabel can only pollute the registry, never dig a room alone.
**Gas note:** `attestConsumption` triggers a nested `Nest.checkDig` (~150k gas);
callers must set an explicit gas limit (≥600k) — `eth_estimateGas` underestimates
it, because the outer tx still succeeds when the nested call starves (it is caught
by `try/catch`). See BUILD-LOG §6 for the live trace.

## Supporter features — the rooms around the nest (features 6, 1, 2, 3, 4, 5, 8)

Built 27 Nov 2026, live on Aevum testnet (chain 44005). The nest (feature 9) is
the main feature; these are the rooms that make it usable day to day. All five
contracts are Shanghai-safe (no transient storage).

| Contract | Address | Deploy tx |
|---|---|---|
| Escrow (feature 1, Storage) | `0x1aa1A810335D46210caaEF79e8770554D3F20036` | `0x0f5d84b573213829da461ce534d9304ef56b7598ea7b4a834f5de4e91b91ea7c` |
| PayeeRegistry (feature 2, Gatekeeper) | `0x294F51B13A895A249443A8d36616803746f885f4` | `0x39de598501a9020d9e5b99e500028593cf38ce58c98bb7d22f0b6e64475957e4` |
| ApprovalQueue (feature 3, Throne) | `0xfA4A62B945619dd3143A14381701c0a6c76BADd6` | `0xb4c375dbfea7847a4ae515f5dee12a82f99fe9592151748cf04d338429b1316f` |
| PauseGuard (feature 4, Watchtower brake) | `0x3672439480B6503E69eA5CD87AD5a775BfBb9Cfd` | `0xaac30e65f002aa2de9917d4efd5e376fa417b153590d84e8431b8b3395c60758` |
| Subscription (feature 5, Granary) | `0x1CDFBBf1CC4AD79382C9DF3f7f396bCf549E04aD` | `0x0e0fb82d5f6be915b2c02bc35b3fd7b74de123db94dd998734316823cab25659` |

Wiring (same deploy script): `Trail.setEscrow(escrow)`; the queue/guard/subs
relayer set to the **rotated** relayer wallet `0x4183A345392DfC11a904e0A0921ccA36b9bd3AA6`
(tx `0xad4b145c…`, `0xd0905896…`, `0x2f69b9fe…`); `queue.seedSeen(agent, DataHub)`;
registry seeded + verified DataHub (`registerFor` + `verify`).

1. **Escrow** — payer locks tUSD8 via `transferFrom`, milestones release one by
   one on `approveMilestone` (payer, after the worker's `submitDeliverable`).
   Disputes go to the queen (`resolveDispute`); timeouts refund or release to the
   worker after a 1-day grace; `collapseSweep` (queen only, room must be
   Collapsed) refunds the remaining lock to the payer. A completed escrow is
   worth +3 dig points on the trail (best-effort, via `Trail.recordEscrowCompletion`).
2. **PayeeRegistry** — Confirmation of Payee: `register` (self-attestation),
   `registerFor`/`verify`/`flag` (queen), `resolve(name)` + `lookup(address)`.
   The relayer returns the payee's verified/flagged status with every payment —
   a warning, never a block.
3. **ApprovalQueue** — tiered autonomy: a payment needs a human when it is over
   the **0.50 tUSD8** threshold, the merchant has a `requireApproval` flag, or the
   merchant was never paid before. Requests are idempotent per authorization hash;
   the relayer refuses with `approval_required` until the human approves on-chain.
4. **Spending analytics + auto-pause** — `GET /analytics` aggregates `Paid`
   events (last 1,000 blocks, chunked): per-merchant totals, median, burn-rate
   projection (hours until the daily cap). The tripwire: a single payment
   ≥ **0.80 tUSD8** that is **> 1.5× the agent's median recent payment**
   (≥ 3 samples) auto-pauses the agent via `PauseGuard.autoPause` — the
   relayer waits for the pause receipt before answering `403 auto_paused`.
   The relayer can pause but never unpause; only a human (queen) resumes.
5. **Subscription** — metered billing: permissionless plans (`createPlan`),
   `subscribe`, and `recordCall` (relayer-only, idempotent per orderId, lazy
   period rollover). The relayer validates quota + price + merchant + taskType
   **before** the payment and meters the call after it. The subscription never
   holds funds — billing stays pay-per-call through anipay.
6. **Policy-enforced x402 gate** — `GET /x402/:resource` answers **402** with the
   price (0.10 tUSD8 per request, `price-data` / `weather-data`, DataHub) and
   serves the resource on `?orderId=&payer=` after a settled anipay payment.
   Honest claim: the plain 402 gate already exists (x402-aevum + QDay
   facilitator) — the only new part is the policy layer: an x402 purchase obeys
   the same caps, allowlist, nest and approval rules as a direct payment.
8. **Policy packs** — one-click presets applied through the demo signer:
   "Peneliti hati-hati" (0.10/call, 1/day), "Pembeli data berat" (1/call,
   10/day), "Kasir toko" (0.50/call, 5/day), plus "Restore standard"
   (1/call, 5/day). Dashboard card + `POST /set-policy` on the signer.

Verified live (27 Nov 2026, `app/agent/features-demo.mjs`, two full runs —
`app/features-demo-result.json`):

- **x402**: 402 → pay 0.10 (tx `0x16aa8959…`) → 200 with the resource; payee
  returned verified in the relay response.
- **Escrow**: #1 locked 0.20 (2 × 0.10) to a fresh worker, deliverable submitted,
  both milestones approved → Completed, worker paid 0.20. (The worker is a
  fresh address, not a trail merchant, so the +3 dig points did not trigger —
  that path, DataHub as worker, is proven on the fork test.)
- **Payee**: "DataHub" resolves verified; "NotARealMerchant" is unknown.
- **Approval**: a 0.60 payment was refused (`approval_required`), filed
  (request #2), human-approved, then the same authorization succeeded
  (tx `0xf2356c6c…`).
- **Subscription**: plan #1 (5 calls @ 0.10 / 30 days) → subscribed (sub #1) →
  2 calls metered through `/relay`, quota 3 left.
- **Auto-pause** (proven in run 1): an approved 0.80 payment (> 1.5× the 0.10
  median) was refused with `403 auto_paused`, no money moved; the pause landed
  on-chain (pausedBy the relayer wallet); a further 0.10 payment failed `paused`;
  a human unpaused (tx `0x94adc5f3…`). Run 2 skipped the tripwire honestly —
  spent today was already 4.30/5.00, so 0.80 would have exceeded the daily cap.
- **Packs**: "Peneliti hati-hati" applied (`/policy` showed 0.10 / 1.00), then
  the standard policy restored (1.00 / 5.00).

Final balances after the two demo runs: agent **0.30 tUSD8** · agent 0.9290 tQDAY ·
spent today 4.30/5.00 · relayer 0.0459 tQDAY. (The agent needs a faucet top-up
before the next live demo day — daily cap resets, balance does not.)

Tests: **28 unit + 4 fork** for the supporter features (fork vs real tUSD8),
all green; full suite 75 unit + 8 fork. Run the demo with
`cd app/agent && node features-demo.mjs` (needs relayer :8787 + signer :8788).

Honest limits: **the pause is enforced on the relayer/gasless path only** —
the hard on-chain stop remains the anipay revoke. An approved payment bypasses
the anomaly tripwire (the human already looked at it). The escrow worker in the
live demo is a fresh keypair, not DataHub — the trail +3 needs the worker to be
a trail merchant. Feature 7 (budget pool) is ROADMAP ONLY, not built; fiat
on/off-ramp was cancelled outright by the user and is not built either.

## Repo layout

```
contracts/   Foundry project — anipay.sol (extends kit Checkout.sol) + Trail.sol + Nest.sol
             + Escrow.sol + PayeeRegistry.sol + ApprovalQueue.sol + PauseGuard.sol
             + Subscription.sol, 75 unit + 8 fork tests (fork vs real tUSD8)
relayer/     Cloudflare Worker (viem) — /health, /policy, /payment, /state, /nest, POST /relay
             + /x402/:resource, /payee, /approvals, POST /approval/request, /analytics,
             /pause, /subscriptions, POST /plan, /escrows
app/         Dashboard (index.html + app.js + styles.css) + agent CLI (pay.mjs, nest-demo.mjs,
             features-demo.mjs) + demo-only signer
kit/         Aevum starter kit (gitignored, not committed)
workers-verify/  Workerd benchmarks + RPC test (relayer hosting verification)
```

## Run it

```bash
# tests (fork tests need the live RPC)
cd contracts && forge test

# deploy (agent key via env/file only — never printed)
cd contracts && forge script script/Deploy.s.sol --rpc-url https://rpc-test.qday.info --broadcast

# relayer (Cloudflare Workers, free)
cd relayer && npm install && wrangler secret put RELAYER_PRIVATE_KEY && wrangler deploy

# local demo (relayer via Node adapter — see relayer/local-server.mjs)
cd relayer && node local-server.mjs          # :8787
cd app/agent && node signer-server.mjs       # :8788 (demo-only, holds agent key locally)
cd app && python3 -m http.server 8080        # dashboard at http://127.0.0.1:8080

# agent CLI
cd app/agent && node pay.mjs demo            # policy check → sign → relay → receipt
node pay.mjs negative over-cap
node pay.mjs negative bad-merchant
node pay.mjs revoke

# supporter-features demo — live on testnet, needs relayer :8787 + signer :8788
cd app/agent && node features-demo.mjs             # x402, escrow, payee, approval,
                                                  # subscription, auto-pause, policy packs

# weapon demo ("sarang tumbuh") — live on testnet, needs relayer :8787 + signer :8788
cd app/agent && node nest-demo.mjs                    # price-data (default TASK_LABEL)
TASK_LABEL=weather-data node nest-demo.mjs            # a second room, same arc
```

## Known limits (honest)

1. **Relayer is trusted for gas** — anyone can run their own; it cannot redirect funds
   (exact signed authorization only).
2. **Local workerd cannot do HTTPS egress in this VM** (VM routes egress through a proxy
   workerd ignores) — the Worker is tested locally via the Node adapter running the
   identical handler (`relayer/local-server.mjs`); on real Cloudflare edge, fetch works
   normally. Deploy to a Cloudflare account needs the user's go-ahead (not done yet).
3. **tUSD8 is testnet-only** — same contracts deploy to QDay mainnet (Feb 2027).
4. **Faucet is one claim** — 1 tQDAY + 5 tUSD8 covers deploy + demo; heavy testing uses
   a local fork.
5. **Weapon gas note** — see the weapon section above: `attestConsumption` needs an
   explicit gas limit (≥600k) because of the nested dig check.
6. **Pause is relayer-path only** — `PauseGuard` stops payments through the
   relayer; the hard on-chain stop for an agent is still the anipay revoke.
   An approved payment bypasses the anomaly tripwire (the human already
   looked at it).

## Roadmap (post-hackathon / mainnet)

- **Budget pool (multi-agent)** — user decision: NOT built in this hackathon, roadmap only.
- **Weapon (feature 9) — DONE** (combined Galian + Jejak Teruji, 27 Nov 2026). Next:
  features 6, 1, 2, 3, 4, 5, 8 in that order — see FEATURES.md and WEAPON.md.
- Fiat on/off-ramp: **cancelled by the user, not a feature and not on the roadmap.**

## Docs

- `DESIGN.md` — concept · `PRE-BUILD.md` — hosting comparison + demo story + user decisions
- `FEATURES.md` — feature list, build order, judging criteria
- `BUILD-LOG.md` — full build log with tx hashes and test results
- `workers-verify/VERIFICATION-REPORT.md` — Workers bench (median 4 ms full relay path)
