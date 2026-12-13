# anipay — Fitur Baru (riset squad, 27 Nov 2026)

**Status:** riset saja. Build inti (anipay.sol + relayer + dashboard + demo DataHub)
sedang jalan paralel oleh agent build — **jangan ganggu build inti**. Fitur di
bawah ini adalah lapisan di atas inti, dipilih setelah membaca docs resmi.

**Sumber yang dibaca (27 Nov 2026):**
- https://aevum-starter-kit.vercel.app/docs (kit resmi, MIT)
- https://qday.io/builder-challenge (kriteria juri berpoin)
- https://dorahacks.io/hackathon/qday/detail (rules + 8 kriteria)
- Lokal: `DESIGN.md` + `PRE-BUILD.md` (desain + keputusan anipay)

**Sisa waktu:** 27 Nov → deadline 11 Des 15:00 WIB (~14 hari). Build inti
didahulukan; fitur diambil sesuai urutan rekomendasi di bawah.

---

## Arah QDay/Aevum (yang jadi kompas)

- Mainnet QDay Februari 2027; peserta dapat **fast track ke program builder
  mainnet**. Fitur yang nyambung ke mainnet = nilai jangka panjang (kriteria 6).
- **x402 facilitator sudah live di Aevum testnet** (QDay sendiri yang
  sediakan). **Paymaster ERC-4337 sudah live** buat smart-contract wallet
  (bayar gas pakai stablecoin). **Registry ERC-8004 masih internal testing** —
  docs eksplisit menyuruh simpan mapping nama→alamat di contract sendiri.
- **"Judging counts activity on Aevum."** Semua settlement HARUS di Aevum
  testnet. Settlement di Base / chain lain tidak dihitung.
- Kriteria juri berpoin (total 100): UX/presentasi 15, demo 10, dokumentasi 10,
  **inovasi/orisinalitas 20** (terbesar — "creative agentic mechanics" disebut
  eksplisit), kualitas teknis + integrasi platform 15, utilitas nyata 15,
  keamanan/trust/kontrol 15. Kriteria 8 (kontribusi ekosistem, reusable
  open-source) tanpa poin terpisah di halaman QDay tapi ada di DoraHacks.
- Track: Invoice Payments, Payroll and Vesting, Crowdfunding, Confirmation of
  Payee, Decentralized Payments, Digital Ownership, **Native AI Assistants**
  (track kita), Other business payment tools.
- Fakta kompetisi: sudah ada peserta lain yang membangun **x402-aevum**
  (HTTP 402 gate → EIP-3009, thecolony.ai, ~20 Nov). Jadi gerbang x402 polos
  **bukan lagi baru** — anipay harus beda (lihat fitur 6).

---

## Fitur baru (urut dari yang paling worth)

### 1. Escrow agent-ke-agent dengan rilis milestone ⭐ PALING WORTH

- **Apa itu:** Agent A menyewa Agent B untuk satu tugas. Pembayaran dikunci
  di escrow contract saat tugas dimulai, lalu cair ke B hanya kalau hasil
  (deliverable) diserahkan — dibuktikan dengan hash hasil + persetujuan
  (A setuju, atau B menyerahkan bukti + timeout), dan kembali ke A kalau
  tugas gagal / melewati deadline. Satu escrow = satu orderId, reuse pola
  `Paid` + nonce terikat order dari anipay.
- **Kenapa baru:** kit tidak punya escrow sama sekali; x402 itu bayar-per-
  request, bukan escrow. Belum ada entri yang terlihat membangun escrow
  buat kerja agent-ke-agent. Ini juga cerita cadangan demo di PRE-BUILD
  ("agent bayar agent lain") yang naik jadi fitur beneran.
- **Kenapa berguna:** ini cara agent saling sewa tanpa trust — pasar kerja
  agent butuh ini. Tanpa escrow, agent yang bayar duluan bisa ditipu, dan
  agent yang kerja duluan bisa tidak dibayar.
- **Kesulitan:** sedang. State machine escrow (locked → delivered →
  released/refunded) + timeout + dispute sederhana, di atas anipay.
- **Butuh apa:** fungsi escrow di contract (atau contract `Escrow.sol`
  terpisah yang memanggil anipay), dashboard: buat escrow, serahkan hasil,
  setujui/tolak, status timeout. Test: rilis normal, refund timeout,
  tolak hasil.
- **Kriteria juri:** inovasi 20 (creative agentic mechanics), utilitas 15,
  keamanan 15.

### 2. Payee Registry — Confirmation of Payee di contract sendiri

- **Apa itu:** registry on-chain: merchant mendaftarkan nama + alamat +
  metadata (jenis usaha, alamat web), dashboard/agent me-resolve nama
  sebelum bayar dan memperingatkan kalau alamat tidak dikenal / nama
  tidak cocok dengan alamat yang dituju. Cek "kamu bayar ke siapa" sebelum
  signature dibuat.
- **Kenapa baru:** ini track bernama sendiri (Confirmation of Payee) dan
  docs eksplisit menyuruh simpan mapping nama→alamat di contract sendiri
  karena registry ERC-8004 QDay masih internal testing. Belum ada yang
  membangunnya buat challenge ini.
- **Kenapa berguna:** salah alamat = uang hilang selamanya; buat agent yang
  bayar otomatis, cek payee adalah pertahanan pertama sebelum cap/allowlist.
- **Kesulitan:** rendah–sedang. Contract registry sederhana + UI resolve +
  peringatan; verifikasi merchant bisa mulai dari self-attestation (nanti
  bisa ditambah bukti domain).
- **Butuh apa:** `PayeeRegistry.sol` (register, resolve, flag), integrasi
  ke cek kebijakan agent (tolak / beri peringatan kalau payee tak dikenal),
  halaman registry di dashboard.
- **Kriteria juri:** keamanan 15 (check who you're paying), teknis 15
  (identity primitive — disebut eksplisit di rules), track tersendiri.

### 3. Antrean persetujuan manusia — otonomi bertingkat

- **Apa itu:** pembayaran di atas ambang (mis. > cap per pembayaran, atau
  ke merchant baru yang belum pernah dibayar) TIDAK langsung di-relay —
  masuk antrean "menunggu persetujuan" di dashboard, manusia approve /
  tolak dalam 1 klik, dan keputusan itu tercatat (event on-chain / log
  audit). Di bawah ambang, agent jalan otonom seperti biasa.
- **Kenapa baru:** demo pembayaran agent biasanya 100% otonom atau 100%
  manual. Model bertingkat (otomatis untuk yang kecil/rutin, manusia
  untuk yang besar/baru) belum ada di kit dan belum terlihat di entri
  lain.
- **Kenapa berguna:** ini jawaban jujur atas ketakutan terbesar orang
  terhadap agent yang pegang uang — manusia tetap pegang rem untuk hal
  besar, tapi tidak diganggu untuk hal kecil. Sangat demoable di depan
  juri.
- **Kesulitan:** rendah–sedang. Relayer menahan pending queue + dashboard
  approve/reject; tidak perlu ubah contract inti (ambang di relayer +
  kebijakan), plus event persetujuan buat audit.
- **Butuh apa:** status pending di relayer (store bersama, bukan memory —
  sesuai catatan kit soal serverless), endpoint approve/reject di
  dashboard, aturan ambang di kebijakan agent.
- **Kriteria juri:** keamanan 15 ("transaction review and approval steps"
  disebut eksplisit), UX 15, demo 10.

### 4. Analitik belanja + auto-pause saat anomali

- **Apa itu:** dashboard membaca semua event `Paid` (pakai `getLogsChunked`
  dari kit, batas 1.000 block) lalu menampilkan: belanja per agent /
  per merchant / per hari, proyeksi burn rate ("dengan laju ini cap
  harian habis dalam X jam"), dan aturan anomali — merchant baru,
  jumlah loncat, jam tidak biasa → **auto-pause + beri tahu manusia**,
  agent tidak bisa bayar sampai manusia melepas pause.
- **Kenapa baru:** kit hanya punya halaman receipt; tidak ada analitik,
  proyeksi, atau deteksi anomali. Jejak audit on-chain sudah ada —
  fitur ini yang mengubahnya jadi alat kontrol.
- **Kenapa berguna:** manusia tidak bisa mengawasi tiap transaksi agent;
  yang dibutuhkan adalah ringkasan + alarm saat ada yang aneh. Ini
  yang bikin "aman" jadi terlihat dan terasa di demo.
- **Kesulitan:** rendah–sedang. Semua read-only dari event on-chain +
  aturan sederhana di relayer/dashboard; tidak ada perubahan contract.
- **Butuh apa:** pembaca event chunked + agregasi di dashboard, aturan
  anomali (ambang bisa diatur), tombol pause/resume + event-nya.
- **Kriteria juri:** keamanan 15 (auditability), UX 15, demo 10.

### 5. Langganan / metered billing buat agent

- **Apa itu:** agent berlangganan ke sebuah API/merchant: mis. 100
  panggilan/bulan seharga X tUSD8, atau bayar per panggilan otomatis
  dalam anggaran bulanan — tanpa signature baru tiap kali dari manusia.
  Setiap panggilan tetap otorisasi EIP-3009 kecil yang tunduk pada cap
  + allowlist anipay, dan langganan bisa dibatalkan kapan saja
  (berhenti bayar = revoke).
- **Kenapa baru:** kit menyebut streaming/schedule di track Payroll
  sebagai "yours to build" — celah yang diakui docs. Langganan buat
  agent (bukan manusia) belum dibangun siapa pun di challenge ini.
- **Kenapa berguna:** sebagian besar belanja agent itu berulang (API,
  data, compute). Langganan adalah model bisnis nyata — dan ini yang
  bikin anipay punya "path to scale and monetization" (kriteria 6).
- **Kesulitan:** sedang. State langganan di contract (batas, periode,
  sisa kuota) + relayer yang mengurus otorisasi berulang + dashboard
  kelola langganan.
- **Butuh apa:** `Subscription` di contract/kebijakan, flow per-
  panggilan via relayer, halaman langganan (aktif, sisa kuota,
  batalkan).
- **Kriteria juri:** utilitas 15 (path to scale/monetisasi), inovasi 20,
  teknis 15.

### 6. Gerbang x402 yang ditegakkan kebijakan (middleware di atas facilitator QDay)

- **Apa itu:** middleware HTTP 402 untuk API apa pun: kalau agent minta
  resource berbayar, server membalas 402 + harga; agent membayar lewat
  anipay — dan yang membedakan: **kebijakan agent (cap, allowlist,
  expiry) ditegakkan di gerbang**, jadi pembelian via x402 tetap tunduk
  pada batas yang sama seperti pembayaran langsung.
- **Kenapa baru (dengan catatan jujur):** gerbang x402 polos SUDAH ADA
  (proyek x402-aevum, dan facilitator QDay sendiri sudah live). Yang
  baru di sini hanya lapisan kebijakannya — bukan gerbangnya. Jangan
  klaim x402 sebagai inovasi anipay; klaimnya adalah "x402 yang tunduk
  pada kebijakan belanja agent".
- **Kenapa berguna:** x402 adalah cara standar web membayar per request;
  tanpa lapisan kebijakan, agent yang pakai x402 bisa boros tanpa
  kontrol. Ini yang bikin x402 aman buat agent.
- **Kesulitan:** sedang. Middleware 402 + integrasi cek kebijakan +
  contoh merchant (DataHub bisa juga diekspos via 402).
- **Butuh apa:** server middleware (di relayer/Worker), contoh API
  ber-402, dokumentasi cara merchant lain memasang middleware ini.
- **Kriteria juri:** teknis 15 (adopsi tooling native QDay — facilitator
  x402), ekosistem 8 (komponen reusable buat builder lain), inovasi
  20 — tapi hanya untuk lapisan kebijakannya.

### 7. Budget pool multi-agent (stretch)

- **Apa itu:** satu pool anggaran bersama buat satu tim/fleet agent.
  Manusia mengalokasikan sub-anggaran per agent dari pool; tiap agent
  tetap tunduk pada kebijakan anipay-nya sendiri, dan pool tidak bisa
  terlampaui secara kolektif. Dashboard menampilkan sisa pool + sisa
  tiap agent.
- **Kenapa baru:** semua contoh kit adalah satu pembeli → satu merchant.
  Manajemen armada agent (fleet budget) belum ada di challenge ini.
- **Kenapa berguna:** operasi agent nyata itu berkelompok — satu tim
  riset, beberapa agent belanja. Tanpa pool, manusia harus isi tiap
  agent satu-satu.
- **Kesulitan:** sedang. Contract pool + alokasi + akuntansi kolektif;
  butuh dashboard yang jelas.
- **Butuh apa:** `BudgetPool` di contract, alokasi per agent,
  dashboard pool.
- **Kriteria juri:** utilitas 15 (operasi agent otomatis), inovasi 20.
- **Catatan:** jadikan stretch — ambil hanya kalau fitur 1–5 sudah
  selesai dan waktu masih ada.

### 8. Paket kebijakan sekali klik (quick win, bisa diselipkan kapan saja)

- **Apa itu:** preset kebijakan siap pakai: "Peneliti hati-hati"
  (0,10/call, 1/hari, 3 merchant), "Pembeli data berat" (1/call,
  10/hari, allowlist luas), "Kasir toko" (0,50/call, 5/hari, 1
  merchant). Satu klik menerapkan satu paket lengkap ke satu agent.
- **Kenapa baru:** pola UX, bukan inovasi teknis — jujur saja, ini
  bukan fitur "belum pernah ada". Nilainya: onboarding 30 detik dan
  demo yang mulus.
- **Kenapa berguna:** juri dan pengguna pertama tidak perlu menebak
  angka cap; ini yang bikin UX (kriteria 1, 15 poin) terasa.
- **Kesulitan:** rendah. Hanya preset + UI; tidak ada perubahan contract.
- **Butuh apa:** daftar preset + pemilih di dashboard + terapkan ke
  kebijakan agent.
- **Kriteria juri:** UX 15.

---

## Urutan build yang direkomendasikan

Core dulu (sedang jalan): anipay.sol + relayer + dashboard + demo DataHub.
Lalu, sesuai sisa waktu:

1. **Fitur 8 (paket kebijakan)** — cepat, selipkan kapan saja di sela core.
2. **Fitur 2 (payee registry)** — cepat + track bernama sendiri + keamanan.
3. **Fitur 3 (antrean persetujuan)** — demoable, kriteria 7 eksplisit.
4. **Fitur 4 (analitik + auto-pause)** — read-only, tanpa ubah contract.
5. **Fitur 1 (escrow)** — fitur terbesar; mulai setelah core stabil.
6. **Fitur 5 (langganan)** — kalau waktu masih ada setelah escrow.
7. **Fitur 6 (x402 + kebijakan)** — hanya lapisan kebijakan; hati-hati
   soal klaim kebaruan.
**Yang TIDAK dibangun (di hackathon ini):** fiat bridge dalam bentuk apa pun — adapter, mock, maupun roadmap (DIBATALKAN user 27 Nov ~21:31 WIB: "Gak usah kalo aevum itu gak fokus ke fiat buat apa di tambahin"); gerbang x402 polos (sudah ada — punya orang lain + facilitator QDay sendiri); registry ERC-8004 sendiri (masih internal QDay, jangan tiru — pakai registry sendiri sesuai arahan docs).

---

## Roadmap (bagian dari submisi hackathon — fiturnya dibangun setelah deadline 11 Des, menuju mainnet Feb 2027)

- **Fitur 7 — Budget pool multi-agent:** satu pool anggaran bersama buat
  satu tim/fleet agent; manusia mengalokasikan sub-anggaran per agent dari
  pool. Tidak diambil buat build hackathon ini — masuk roadmap (user 27 Nov
  ~21:37 WIB). Dibangun setelah mainnet / setelah fitur 1–6 + 8 stabil.

---

## Catatan buat squad

- Semua fitur di atas settlement-nya tetap di Aevum testnet (chain 44005).
- Shanghai-safe: `evm_version = "shanghai"`, transaksi legacy, tanpa
  transient storage. Verifikasi contract di explorer belum jalan —
  cantumkan alamat + commit exact di README.
- Jangan sentuh build inti tanpa koordinasi dengan agent build.
