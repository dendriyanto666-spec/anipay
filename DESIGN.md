# Aevum Builder Challenge #1 — Riset + Desain (cicil, BUKAN build)

**Status:** riset + desain saja (24 Nov 2026). TIDAK ADA build, deploy, repo, atau
transaksi on-chain — jadwalnya build serius habis Gemma freeze 1 Des, kecuali
user memerintahkan lain. **Briefing SUDAH diberikan user 23 Nov 22:04 WIB dan
berlaku untuk SEMUA hackathon, termasuk Aevum** — jadi desain ini dibuat DI
BAWAH briefing itu, bukan menunggu briefing baru.

## Briefing hackathon (user, 23 Nov 22:04 WIB — sudah diberikan)

> "Bikin sesuatu yang bener-bener dibutuhin oleh para Agent AI (harus sesuai
> konteks acaranya), penjelasan di web harus jelas, alasan kenapa AI perlu ini,
> kegunaan berkelanjutan (ke depannya), kelemahan, solusi, keunggulan, kalo bisa
> kelemahan jangan banyak banget, bikinnya santay aja."

Penerapan di desain ini:
- **Dibutuhkan AI, sesuai konteks acara:** pembayaran gasless ber-batas buat
  agent — track "Native AI Assistants" (kit menyebutnya + `pay-gasless` sebagai
  titik awal agent). Bukan checkout biasa.
- **Penjelasan web jelas:** bagian "Kenapa AI benar-benar butuh ini" menjelaskan
  alasan; dashboard + README menjelaskan kegunaan, kelemahan, solusi, keunggulan.
- **Kegunaan berkelanjutan:** infrastruktur pembayaran agent (bukan demo sekali
  pakai), jalur ke mainnet QDay Februari 2027 + fast track.
- **Kelemahan sedikit (3 saja):** relayer tepercaya, tUSD8 testnet-only, faucet
  sekali klaim — masing-masing dengan solusi.
- **Santay:** dikerjakan dicicil (riset + desain sekarang), serius habis Gemma
  freeze 1 Des, deadline 11 Des.

## Hackathon — Aevum Builder Challenge #1 (DoraHacks × QDay)

- **Tugas:** bikin aplikasi pembayaran praktis pakai stablecoin **tUSD8** di Aevum
  testnet (testnet resmi QDay.io). Satu end-to-end flow: smart contract + interface
  atau script sederhana + source terverifikasi + demo singkat.
- **Halaman:** https://dorahacks.io/hackathon/qday/detail
- **Starter kit:** https://aevum-starter-kit.vercel.app/docs —
  repo https://github.com/qday-io/aevum-starter-kit.git (MIT, boleh dipakai).
- **Timeline:** build 16 Nov – 11 Des 2026; **deadline 11 Des 16:00 HKT
  (15:00 WIB)**; judging 12–14 Des; Demo Day + pengumuman 15 Des 14:00 HKT.
  Top 5 presentasi live 3–5 menit di video call.
- **Hadiah $1.500 USDT:** 1st $800, 2nd $500, 3rd $200.
- **Bonus non-uang:** fast track ke program builder mainnet QDay (mainnet launch
  Februari 2027).
- **Eligibility:** solo atau tim 2–4 orang; semua code dibuat selama build window;
  semua contract di Aevum testnet, token test saja. **"Prize distributions are
  subject to eligibility checks"** — detail KYC tidak disebut di rules (lihat
  pertanyaan terbuka).
- **Submit:** repo GitHub PUBLIC (code bersih, readable) + bukti integrasi Aevum
  (contract / dapp QDay) + live deployment (demo jalan / prototype / Docker image)
  + dokumentasi (masalah, arsitektur, workflow inti, teknologi) + video pitch/demo.
  Top 5 diundang presentasi live.

## Fakta testnet (terverifikasi 24 Nov 2026, dari docs resmi + faucet)

| Item | Nilai |
|---|---|
| Chain | Aevum testnet, **chain ID 44005** |
| RPC | `https://rpc-test.qday.info` (HTTPS saja, **tanpa WebSocket** — polling, bukan WS) |
| Explorer | `explorer-test.qday.info` |
| Gas token | **tQDAY**, 18 decimals, ~1 gwei. 1 tQDAY cukup buat ratusan contract call. Deploy `Checkout` < 0,01 tQDAY. |
| tUSD8 | `0x456569838f1d43009A91ebA4263147Afd7233483`, 6 decimals, gaya USDC: EIP-2612 `permit` + EIP-3009 signed transfer. EIP-712 domain `name: "tUSD8"`, `version: "2"`. |
| Multicall3 | `0xcA11bde05977b3631167028862bE2a173976CA11` |
| EVM | **Shanghai** (bukan Cancun: opcode `MCOPY`/`TSTORE`/`TLOAD`/blob TIDAK ada; `evm_version = "shanghai"`; hindari kontrak OpenZeppelin `*Transient`). |
| Fork lokal | `make fork` → salinan Aevum di 127.0.0.1:8555, **chain 440050** (ID beda supaya signature tidak bisa di-replay ke testnet asli). `make deal TO=<addr>` kasih 100 tUSD8 + 10 tQDAY (fork saja). |
| Verifikasi contract | **Explorer belum bisa verifikasi contract** (`forge verify-contract` gagal). Gantinya: cantumkan alamat contract + link commit exact di README/submission. |
| Transaksi | Legacy (type 0) — kit + faucet pakai itu. |
| Log | `eth_getLogs` max 1.000 block — pakai `getLogsChunked` dari kit. |

### Cara dapat token test — DUA jalur (sudah dicek, bukan blocker)

1. **Discord faucet (DIREKOMENDASIKAN kit):** join Discord QDay → react ✅ di
   `#verify` (dapat role Verified) → ketik `/faucet` + alamat wallet → bot jawab
   privat dengan link tx. Dapat **1 tQDAY + 5 tUSD8**, biasanya dalam hitungan
   detik. **Sekali per akun Discord DAN sekali per alamat.** Berlaku untuk akun
   Discord yang **bukan baru banget**. **TIDAK ada cek saldo mainnet** — wallet
   testnet-only pun bisa.
2. **Web faucet** (https://faucet.qday.info): **5 tQDAY per claim, sekali per
   24 jam per alamat**, tanpa gas (faucet yang kirim tx-nya). **TAPI ada cek
   saldo mainnet: penerima harus pegang ~0,0001 ETH, atau 1 USDT, atau 1 USDC di
   Ethereum mainnet.** Wallet agen (testnet-only, tanpa saldo mainnet) TIDAK bisa
   jadi penerima langsung. Web faucet hanya kasih tQDAY (bukan tUSD8).

**Kesimpulan faucet:** bukan blocker keras — jalur Discord adalah jalurnya
(1 tQDAY + 5 tUSD8 cukup buat deploy + demo; deploy Checkout < 0,01 tQDAY).
Satu-satunya syarat: akun Discord user yang bukan baru banget + 1x klaim per
akun/alamat. Kalau kehabisan, minta di channel help Discord atau pakai fork
lokal (`make deal`) buat testing berat.

### Kit: apa yang sudah ada (tinggal dipakai, MIT)

- `Checkout.sol` — 1 token + 1 merchant; tiap `orderId` (bytes32) dibayar 1x;
  uang langsung ke merchant; event `Paid(orderId, payer, amount)` = receipt.
  - **Standard:** approve → pay (2 tx, buyer bayar gas).
  - **Gasless:** buyer tanda tangan `ReceiveWithAuthorization` off-chain
    (EIP-3009), relayer kirim `payWithAuthorization` (buyer tidak butuh tQDAY).
    Nonce signature harus = `Checkout.authorizationNonce(orderId)` → signature
    terikat 1 order, tidak bisa dipakai ulang buat order lain.
    `receiveWithAuthorization` (bukan `transferWithAuthorization`) → hanya
    Checkout yang bisa tarik dana, tidak bisa di-front-run jadi transfer biasa.
  - Relayer (`web/src/app/api/relay/route.ts`) punya rails: hanya
    `payWithAuthorization` ke Checkout sendiri, hanya harga yang app tetapkan,
    skip order yang sudah dibayar/sedang disubmit, simulasi dulu, tolak key
    publik anvil di network asli, jendela signature max 1 jam, rate-limit per
    IP/payer, cap harian. **Limit-nya di memory** (oke buat 1 server; di
    serverless pindah ke store bersama).
  - **Lubang yang didokumentasikan kit:** siapa pun bisa bayar order mana pun
    dengan jumlah berapa pun — `pay(orderId, 1)` menandai order lunas dengan
    0,000001 tUSD8. Jangan andalkan `isPaid` saja, bandingkan jumlahnya.
    Produksi: kunci pembayaran dengan `keccak256(payer, orderId)` atau quote
    yang ditandatangani merchant + order id yang tidak bisa ditebak.
- `examples/pay-gasless.ts` — script ~40 baris: sign + relay tanpa browser
  (titik awal buat agent).
- Web app Next.js (kit) + switcher fork/testnet di header.
- Perintah: `make install / build / test / test-fork / check / fork / deploy-aevum
  / dev`; contoh: `pnpm example pay-gasless`, `read-payments`.
- Deploy pakai Foundry keystore (`cast wallet import aevum-deployer`), JANGAN
  taruh key di file/history.

### Track (pilih 1) — dari kit

Invoice Payments · Payroll and Vesting · Crowdfunding · Confirmation of Payee
(registry ERC-8004 QDay masih internal testing, TIDAK terbuka buat challenge —
mapping nama→alamat simpan di contract sendiri) · Decentralized Payments
(gasless checkout jalan hari ini) · Digital Ownership · **Native AI Assistants**
(`examples/pay-gasless` = titik awal agent) · Other business payment tools.

### Kriteria juri (8, dari halaman DoraHacks)

1. UX + presentasi (interface intuitif, onboarding, status jelas, error bahasa
   sederhana; narasi meyakinkan).
2. Demo jelas + terstruktur (end-to-end bisa diulang, aksi agent, edge case;
   aktivitas on-chain terverifikasi: tx hash, link explorer, perubahan state).
3. Dokumentasi komprehensif (README + flowchart arsitektur, env var, alamat
   testnet, langkah reproduksi; kedalaman integrasi, contoh API, batasan,
   roadmap).
4. Inovasi + orisinalitas (bukan turunan template; **"creative agentic
   mechanics"** — agent otonom, primitif pembayaran agentik, model bisnis
   on-chain baru — disebut eksplisit).
5. Kualitas teknis + integrasi platform (adopsi native tooling: smart account,
   **scoped session key, spending limit**, identity primitive; ketahanan: retry,
   konfirmasi async, edge case, best practice keamanan).
6. Utilitas nyata + potensi pasar (audiens jelas, demand nyata, cocok buat
   merchant / operasi agent otomatis; jalan ke scale + monetisasi + mainnet).
7. Keamanan, trust, kontrol (least-privilege, expiry sesi, spend cap lawan key
   bocor / spending liar / prompt injection; auditability, review + approval
   transaksi, **revokasi instan**, privasi data, jejak audit on-chain).
8. Kontribusi ekosistem (open-source modular, SDK/komponen/template yang bisa
   dipakai ulang builder lain; nilai developer + komunitas).

## Desain — "anipay": pembayaran gasless ber-batas buat AI agent

### Ide dalam satu kalimat

Rel pembayaran **gasless + ber-batas (scoped)** buat AI agent di Aevum: agent
pegang **hanya signing key** (tanpa gas, tanpa tQDAY), bayar tUSD8 ke merchant
lewat signature EIP-3009 yang di-relay — dengan **kebijakan belanja on-chain**
(cap per pembayaran, cap harian, allowlist merchant, expiry, revokasi instan)
supaya key agent yang bocor pun tidak bisa menguras apa pun.

### Kenapa AI benar-benar butuh ini (briefing hackathon)

- **Masalah nyata:** agent yang mau bayar sesuatu (panggilan API, data, jasa,
  kerja agent lain) hari ini terjebak dua pilihan buruk: (a) manusia harus
  isi gas + approve tiap kali — agent tidak otonom; atau (b) agent pegang key
  wallet dengan saldo + gas tanpa batas — sekali key bocor / prompt injection,
  semuanya raib. Tidak ada primitif pembayaran "least-privilege" buat agent.
- **Solusi:** anipay memisahkan **kuasa tanda tangan** dari **kuasa belanja**.
  Agent menandatangani otorisasi buat **satu order, satu merchant, jumlah
  exact, jendela 1 jam** — dan contract menegakkan kebijakan (cap, allowlist,
  expiry) on-chain. Relayer hanya menyampaikan signature itu; relayer tidak
  bisa mencuri (hanya bisa submit otorisasi exact ke merchant + jumlah yang
  ditandatangani, rails kit menegakkannya).
- **Kegunaan berkelanjutan:** setiap agent yang bekerja di crypto akan selalu
  butuh bayar. Ini infrastruktur, bukan demo sekali pakai — dan jalurnya
  langsung ke mainnet QDay (Februari 2027, ada fast track buat peserta).
  Primitif yang sama (scoped payment + relayer) bisa dipakai ulang builder
  lain — persis yang dicari kriteria 8.

### End-to-end flow (yang didemo)

1. **Merchant (atau agent lain) bikin invoice** — orderId + jumlah tUSD8 exact
   (harga diputuskan app, bukan contract — pola `priceOf` kit).
2. **Agent cek kebijakan** (script, tanpa browser): merchant ada di allowlist?
   Jumlah ≤ cap per pembayaran? Total hari ini ≤ cap harian? Kalau ada yang
   gagal → tolak dengan pesan bahasa sederhana, tidak ada signature.
3. **Agent tanda tangan EIP-3009 `ReceiveWithAuthorization` off-chain**
   (nonce = `authorizationNonce(orderId)`, jendela 1 jam) — **tanpa gas,
   tanpa tQDAY, tanpa browser** (pola `examples/pay-gasless.ts`).
4. **Relayer submit `payWithAuthorization`** ke contract anipay → tUSD8
   pindah ke merchant → event `Paid` = receipt + jejak audit on-chain.
5. **Dashboard web** menampilkan order, receipt, total belanja, dan tombol
   **revoke instan** (manusia bisa matikan kuasa agent kapan saja).
6. **Demo negatif (bukti keamanan):** otorisasi buat merchant di luar
   allowlist / jumlah di atas cap / signature kedaluwarsa → **ditolak
   contract**; lalu demo revoke → otorisasi berikutnya gagal.

### Contract — `anipay.sol` (mengembangkan `Checkout.sol` kit)

- Pertahankan: `pay` + `payWithAuthorization`, event `Paid`, pola nonce
  terikat order.
- Tambah: **policy registry per agent** (cap per pembayaran, cap harian,
  allowlist merchant, expiry) + akuntansi belanja + `revoke`.
- **Tutup lubang kit:** pembayaran dikunci `keccak256(payer, orderId)` —
  orang lain tidak bisa menandai order orang lain lunas dengan 0,000001 tUSD8.
- Shanghai-safe: `evm_version = "shanghai"`, tanpa transient storage,
  transaksi legacy.
- Test: unit (Foundry) + fork test lawan tUSD8 asli (`make test-fork`).

### Interface

- **Web app (Next.js dari kit):** dua tampilan — (a) dashboard manusia:
  daftar order, receipt, total belanja per agent, tombol revoke; (b) halaman
  agent: kebijakan aktif + cara pakai script. Penjelasan di web harus jelas
  (briefing): kenapa AI butuh ini, kegunaan ke depan, kelemahan (sedikit) +
  solusi, keunggulan.
- **Agent CLI/script:** `pay-gasless` ala kit (~40 baris) + cek kebijakan
  sebelum sign. Inilah "agent"-nya — headless, tanpa browser.
- **Relayer:** service kecil (pola `relay/route.ts` kit, rails dipertahankan:
  hanya Checkout sendiri, hanya harga yang ditetapkan, simulasi dulu, tolak
  key anvil, jendela 1 jam, rate-limit, cap harian). Butuh 1 host kecil
  always-on + wallet test dengan sedikit tQDAY (lihat pertanyaan terbuka).
- **Live deployment:** web di Vercel (statis) + relayer di host kecil
  (Render Free / sejenis). Demo link jalan tanpa login.

### Kenapa desain ini menang di kriteria juri

- Kriteria 4 (inovasi): primitif pembayaran agentik — disebut eksplisit di
  rules ("creative agentic mechanics").
- Kriteria 5 (teknis): scoped session key + spending limit + identity — juga
  disebut eksplisit di rules.
- Kriteria 7 (keamanan): least-privilege, cap, expiry, revokasi instan,
  jejak audit on-chain — semuanya fitur inti, bukan tempelan.
- Kriteria 2 (demo): semua langkah terverifikasi on-chain (tx hash + link
  explorer + event `Paid`); demo negatif membuktikan kontrolnya bekerja.
- Kriteria 6 (utilitas): audiens jelas (semua agent yang bayar), jalan ke
  mainnet Februari + fast track.
- Kriteria 8 (ekosistem): contract + script bisa dipakai ulang builder lain
  sebagai SDK/komponen.

### Kelemahan (sedikit, jujur) + solusi

1. **Relayer adalah perantara tepercaya buat gas** — solusi: siapa pun bisa
   jalankan relayer sendiri; relayer tidak bisa mencuri (hanya bisa submit
   otorisasi exact yang sudah ditandatangani; rails menegakkan harga +
   tujuan). Jangka panjang: account abstraction / paymaster.
2. **tUSD8 hanya testnet, tanpa nilai nyata** — solusi: ini challenge
   testnet; contract yang sama deploy ke mainnet QDay Februari 2027.
3. **Faucet Discord 1 tQDAY + 5 tUSD8, sekali per akun/alamat** — solusi:
   cukup buat deploy + demo (deploy < 0,01 tQDAY); testing berat pakai fork
   lokal (`make deal` = saldo tak terbatas).

### Keunggulan

- Agent bayar **tanpa gas, tanpa browser, tanpa key berkuasa penuh**.
- Keamanan bukan janji di dokumen — ditegakkan contract (cap, allowlist,
  expiry, revoke) + dibuktikan demo negatif.
- Berdiri di atas kit resmi (MIT) + pola gasless yang sudah jalan — bukan
  membangun dari nol, tapi menambah yang kit-nya belum punya (kebijakan
  belanja agent).
- Nyambung ke kerjaan kita: pola yang sama (scoped key + relayer + audit
  trail) berguna buat semua kerjaan agent kita ke depan.

### Track yang dipilih

**Native AI Assistants** (kit menyebut track ini + `examples/pay-gasless`
sebagai titik awal agent). Cadangan: Decentralized Payments.

### Rencana cicil → build (sketsa, di bawah briefing 23 Nov)

- **Sekarang (cicil, blok Gemma):** riset + desain ini. Boleh juga: baca
  `Checkout.sol` + `pay-gasless.ts` kit (baca saja, tanpa clone/build).
- **Habis Gemma freeze 1 Des (serius, ~8 hari ke 11 Des):** clone kit →
  tulis `anipay.sol` + test → deploy testnet → relayer + web → demo +
  README + submit. Deadline 11 Des 15:00 WIB.
- **Yang TIDAK dilakukan sekarang:** build — jadwalnya serius habis Gemma
  freeze 1 Des, kecuali user memerintahkan lain.

## Keputusan sebelum build (bukan briefing — briefing sudah ada)

Hal-hal ini diputuskan sebelum/saat build dimulai (bukan gerbang briefing):

1. **Faucet Discord:** apakah user punya akun Discord yang bukan baru banget?
   (Dibutuhkan buat `/faucet` → 1 tQDAY + 5 tUSD8, sekali per akun/alamat.
   User member 2 server Discord, jadi kemungkinan punya — tapi umur akunnya
   belum dikonfirmasi. Kalau akunnya terlalu baru, alternatif: web faucet ke
   alamat yang punya saldo mainnet, atau minta di channel help Discord.)
2. **Tim:** solo (seperti Gemma) atau cari teman tim? Solo sudah cukup — kit +
   desain ini dikerjakan 1 orang.
3. **Relayer:** siapa yang menjalankan relayer buat demo live? Butuh 1 host
   kecil always-on + wallet test berisi sedikit tQDAY. (Opsi: Render Free.)
4. **Cerita demo:** agent bayar buat apa di demo? Pilihan: (a) bayar API/data
   ke merchant, (b) bayar agent lain buat satu tugas, (c) checkout merchant
   biasa yang dijalankan agent. Diputuskan sebelum build.
5. **Nama/branding:** "anipay" (usulan) atau nama lain?
6. **Eligibility check hadiah:** rules bilang "prize distributions are subject
   to eligibility checks" tanpa detail — apakah payout USDT butuh KYC/ID?
   (User tidak punya KTP. Ini risiko kecil tapi harus dicek sebelum serius —
   tanya di Discord QDay / baca rules lengkap saat submit.)

## Sumber

- https://aevum-starter-kit.vercel.app/docs (dibaca 24 Nov 2026, fresh)
- https://dorahacks.io/hackathon/qday/detail (dibaca 24 Nov 2026)
- https://faucet.qday.info (dibaca 24 Nov 2026 — aturan mainnet check)
- https://github.com/qday-io/aevum-starter-kit (belum di-clone; hanya docs)
