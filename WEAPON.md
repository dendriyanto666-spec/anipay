# anipay — SENJATA (satu fitur signature, 27 Nov 2026)

**Status:** riset saja. Build inti (anipay.sol + relayer + dashboard + demo
DataHub) sedang jalan paralel oleh agent build — **jangan ganggu build inti**.
Dokumen ini yang menentukan SATU senjata; fitur lama di FEATURES.md jadi
pendukung, bukan pusat.

**Perintah user (27 Nov ~21:40 WIB):** bukan tumpukan fitur — kita harus punya
SATU hal yang baru buat senjata. **Inspirasi user (27 Nov ~21:42 WIB):**
sistem pembuatan sarang semut — stigmergi. Semut membangun sarang tanpa
perencana pusat: tiap semut ikut aturan lokal sederhana dan meninggalkan jejak
(feromon / pelet tanah) di lingkungan; semut lain merespons jejak itu; struktur
besar muncul sendiri (emergent). Tidak ada bos, tidak ada rencana global;
pembagian kerja dan jalur muncul dari jejak yang ditinggalkan.

**Aturan kejujuran yang dipakai di bawah:** "baru" = belum pernah ada di mana
pun sebagai produk/mekanisme yang jalan — bukan cuma "baru di Aevum". Setiap
kandidat dinilai terhadap prior art yang ditemukan lewat pencarian web
27 Nov 2026. Kalau prior art-nya kuat, kandidatnya ditulis apa adanya: kalah.

---

## Yang sudah MATI sebagai senjata (prior art ditemukan)

| Ide lama | Prior art (sudah ada) | Vonis |
|---|---|---|
| Escrow agent-ke-agent polos | MeshLedger (Base, escrow + reputasi 5 dimensi + AI judge), Agent Labor (hackathon Chainlink, escrow + verifikasi kualitas via CRE + trust score), Purple Flea (escrow XMR + MCP), AgentJobs.sol (ERC-8004, escrow + dispute 72 jam) | **Mati.** Sudah dikirim berkali-kali di 2026. |
| Gerbang x402 polos | Proyek x402-aevum + facilitator x402 QDay live | **Mati.** Hanya lapisan kebijakannya yang baru. |
| Confirmation of Payee | CoP perbankan Inggris (2020) + arah ERC-8004 | **Mati.** Konsep lama, cuma pindah chain. |
| Langganan / metered billing | Konsep lama (SaaS puluhan tahun) | **Mati.** |
| Antrean persetujuan manusia | Standar di semua sistem pembayaran | **Mati.** |
| Analitik + auto-pause | sra-riskgate (rolling budget + anomaly hold + signed receipt), PayPerimeter (rate limit + loop detection) | **Mati.** |
| Budget pool multi-agent | Sub-budget kartu korporat (Ramp/Brex) | **Mati (sudah di roadmap).** |
| Paket kebijakan sekali klik | Template/preset UX | **Mati.** Bukan inovasi. |
| Cap dinamis (anggaran yang belajar) | "Dynamic Cap Adjustment" sudah jadi pilar bernama di literatur infra pembayaran agent; PayPerimeter, AgentBadge/Arc envelopes, sra-riskgate sudah kirim variasinya; paten IBM 2018 buat limit dinamis | **Lemah.** Lihat kandidat 3. |
| Bayar menyusut kalau telat | Aplikasi paten AS 14314054 (2014) "time-dependent payment"; Chainscore Labs SLA smart contract buat supply chain (denda keterlambatan otomatis, escrow + oracle) | **Lemah.** Lihat kandidat 2. |

Kesimpulan dari tabel ini: **hampir semua yang "lumrah" memang sudah ada.**
Senjata tidak boleh diambil dari tabel ini.

---

## Kandidat 1 — "JEJAK" (pheromone payment trails) ⭐ REKOMENDASI

### Apa itu (satu kalimat)

Agent menemukan siapa yang harus dibayar — dan berapa harga wajarnya — dengan
**mengikuti jejak pembayaran agent lain yang tertinggal on-chain**, tanpa
direktori, tanpa skor reputasi, tanpa bos. Jejak yang tidak diperbarui
**menguap sendiri**.

### Mekanisme (cara kerja semut, dipindah ke uang)

1. **Jejak = pembayaran yang sukses.** Setiap pembayaran sukses di anipay
   meninggalkan feromon di pasangan (jenis-tugas → merchant): mis.
   `("price-data" → DataHub)`. Kekuatan jejak naik tiap ada pembayaran sukses
   (mis. +10 per sukses; escrow yang selesai = +lebih besar, karena itu bukti
   kerja selesai, bukan cuma bayar).
2. **Penguapan (evaporation).** Kekuatan jejak **menyusut sendiri seiring
   waktu** — dihitung malas (lazy) dari `block.timestamp` saat dibaca, tanpa
   cron: mis. paruh setiap N hari. Jejak lama yang tidak diperbarui mati
   sendiri. Kepercayaan harus terus diperbarui — tidak bisa hidup dari
   sejarah lama.
3. **Jejak busuk (repellent).** Pembayaran gagal / sengketa / escrow yang
   di-refund **memangkas** jejak itu seketika (mis. −50% atau nol). Satu
   kegagalan menghapus puluhan sukses — seperti semut yang meninggalkan
   jejak "jangan ke sini".
4. **Mengikuti jejak = discovery.** Agent baru yang tidak tahu merchant apa
   pun memanggil `bestMerchant("price-data")` → contract mengembalikan
   merchant dengan jejak efektif terkuat saat ini. Agent itu membayar
   merchant tersebut — dan kalau sukses, jejaknya makin kuat. **Jalur
   terbentuk sendiri dari pemakaian, bukan dari daftar.**
5. **Harga muncul dari jejak.** Median harga penyelesaian terakhir per jenis
   tugas tercatat di jejak → "harga wajar" buat tugas itu muncul dari
   sejarah, bukan dari daftar harga. Agent baru tahu patokan harga tanpa
   tanya siapa pun.

### Kenapa ini baru (penilaian jujur)

- **Yang sudah ada (harus diakui):** stigmergi/ACO itu ilmu lama (1990-an);
  paper "Ledger-State Stigmergy" (Paredes García) sudah memformalkan ledger
  sebagai medium stigmergi — TAPI paper itu sendiri bilang **belum ada
  framework/produk application-layer**; Anthills (PyPI, Mar 2026) memakai
  pheromone board buat **orkestrasi tugas agent** — TAPI **tanpa uang,
  tanpa settlement, tanpa pembayaran**; Boomlex + artikel Medium memakai
  jejak buat **routing request ke model/tool** — TAPI **bukan pembayaran**;
  ACO dipakai buat routing paket telekomunikasi/MANET — **bukan uang**.
- **Yang belum ada:** TIDAK ADA yang menerapkan jejak stigmergi ke **lapisan
  pembayaran** — di mana jejaknya adalah **pembayaran yang sudah settle**,
  kekuatannya adalah **kepercayaan yang didukung uang**, dan struktur yang
  muncul adalah **jaringan pembayaran yang mengorganisasi diri sendiri**
  (merchant mana yang dibayar, berapa harga wajarnya, oleh siapa).
- **Jadi:** mekanismenya adalah transplantasi (bukan penemuan dari nol) —
  tapi transplantasinya **first-in-kind**: pertama kali stigmergi dipakai
  buat memutuskan **ke mana uang mengalir**. Itu klaim yang bisa
  dipertahankan di depan juri, karena prior art terdekat semuanya ada di
  lapisan lain (orkestrasi, routing, teori) — bukan di uang.

### Kenapa berguna buat agent + Aevum

- **Discovery adalah bagian yang hilang dari perdagangan agent.** Agent
  hari ini tidak bisa menemukan merchant baru tanpa direktori yang dikurasi
  manusia. Jejak menggantikan direktori dengan sesuatu yang tumbuh sendiri.
- **Kepercayaan yang menguap = anti reputasi basi.** Skor reputasi statis
  (MeshLedger, Agent Labor) hidup selamanya dari sejarah lama. Jejak memaksa
  merchant terus membuktikan diri — persis seperti feromon semut.
- **Manusia tidak bisa melakukan ini.** Manusia butuh direktori, review,
  platform. Agent bisa membaca satu field on-chain (kekuatan jejak) dan
  langsung bertindak — tanpa perantara, tanpa daftar.
- **Nyambung ke arah QDay:** registry ERC-8004 QDay masih internal testing;
  jejak adalah identitas/kepercayaan **yang tidak butuh registry** — jalan
  di atas state Aevum yang sudah ada hari ini.

### Bisa dibangun sebelum 11 Des? YA — 2–3 hari, setelah core stabil

- **Contract `Trail.sol` (~150–250 baris):** mapping
  `trail[taskType][merchant] → {strength, lastUpdate}` + fungsi
  `depositTrail` (dipanggil saat pembayaran sukses / escrow rilis),
  `slashTrail` (saat gagal/sengketa), `bestMerchant(taskType)` (baca dengan
  decay malas dari `block.timestamp`), `trailPrice(taskType)` (median harga
  terakhir). Shanghai-safe, tanpa transient storage.
- **Integrasi:** pembayaran sukses di anipay + rilis escrow memanggil
  `depositTrail`; dashboard menampilkan **peta jejak** (jenis tugas →
  merchant → kekuatan, dengan visual menguat/memudar).
- **Agent script:** `follow-trail` — agent baru bertanya ke trail dulu
  sebelum bayar (fallback ke allowlist kalau jejak kosong).
- **Test:** jejak menguat setelah sukses; menguap setelah waktu berlalu
  (simulasi di fork lokal); runtuh setelah sengketa; `bestMerchant`
  mengembalikan merchant yang benar.

### Demo (adegan yang bisa dilihat juri dalam 30 detik)

1. **Jejak terbentuk:** Slamet bayar DataHub 5× → angka kekuatan jejak naik
   di dashboard, terlihat.
2. **Agent baru mengikuti jejak:** agent segar (tidak tahu DataHub, tidak
   punya allowlist) bertanya ke trail "price-data" → menemukan DataHub →
   membayar → sukses → jejak makin kuat.
3. **Jejak menguap:** simulasi waktu berlalu tanpa pembayaran → angka
   kekuatan turun sendiri (tanpa ada yang menyentuh).
4. **Jejak busuk:** merchant gagal kirim / sengketa → jejak runtuh seketika.
5. **Harga muncul:** median harga "price-data" tampil sebagai patokan —
   lahir dari sejarah, bukan dari daftar.

### Kelemahan (jujur) + mitigasi

1. **Wash trading:** merchant bisa bayar dirinya sendiri buat menggembungkan
   jejaknya. Mitigasi demo: kekuatan dihitung dari **payer yang berbeda**
   (diversitas payer), bukan jumlah mentah; di mainnet (roadmap): merchant
   harus **stake** buat masuk jejak. Kelemahan ini harus diakui di README —
   juri menghargai kejujuran soal batas.
2. **Cold start:** jenis tugas baru = jejak kosong → fallback ke allowlist
   (fitur inti sudah punya). Bukan blocker.
3. **Juri bisa bilang "itu kan reputasi + decay".** Jawaban: reputasi adalah
   **skor yang menempel di identitas**; jejak adalah **rute yang menempel di
   tugas**, tanpa registry, dan **peta jejak itu sendiri adalah mekanisme
   discovery-nya**. Bedanya struktural — dan demo (adegan 2–4) yang
   membuatnya terlihat, bukan sekadar klaim.
4. **Nama:** "Jejak" (Indonesia, huruf kecil, sejalan dengan "anipay" /
   "ponai"). Alternatif: "feromon" — tapi "Jejak" lebih kebaca juri.

### Kriteria juri yang ditembak

- **Inovasi 20 (terbesar):** aplikasi pertama ledger-state stigmergy ke
  pembayaran + "creative agentic mechanics" yang disebut eksplisit di rules.
- **Utilitas 15:** discovery adalah kebutuhan nyata semua agent yang belanja.
- **Teknis 15:** primitif on-chain baru di atas tooling native QDay.
- **Ekosistem 8:** `Trail.sol` reusable buat builder lain (primitif discovery
  tanpa registry).

---

## Kandidat 2 — Escrow yang menyusut kalau telat ("bayar telat = bayar murah")

### Apa itu

Escrow agent-ke-agent di mana **harga adalah fungsi dari waktu pengiriman**,
ditegakkan contract: kirim tepat waktu = harga penuh; telat = otomatis lebih
murah (kurva susut dari `block.timestamp`); tidak ada sengketa, tidak ada
manusia yang menagih.

### Penilaian kebaruan (jujur): LEMAH — jangan jadikan senjata

- Aplikasi paten AS 14314054 (2014) sudah mengklaim "time-dependent payment"
  (bayar berkurang sesuai keterlambatan) buat layanan manusia.
- Chainscore Labs + template smart contract supply chain sudah punya "SLA
  otomatis: denda keterlambatan / penalti dari data oracle" sebagai pola
  standar.
- Jadi ini cuma **escrow + denda telat** — twist tambahan di atas pola yang
  sudah dikenal, bukan primitif baru. Juri yang googling akan menemukannya
  dalam 1 menit.
- Berguna (agent sewa agent butuh penegakan SLA) dan bisa dibangun (sedang,
  di atas escrow fitur 1) — tapi sebagai **pendukung**, bukan senjata.

---

## Kandidat 3 — Anggaran yang belajar ("cap yang membesar sendiri")

### Apa itu

Cap belanja agent **naik-turun otomatis dari riwayat on-chain-nya**:
pembayaran sukses beruntun → cap naik; pelanggaran / percobaan melewati cap
→ cap turun. Ditegakkan contract, tanpa manusia yang menyetujui kenaikan.

### Penilaian kebaruan (jujur): LEMAH — jangan jadikan senjata

- "Dynamic Cap Adjustment" sudah jadi **pilar bernama** di literatur infra
  pembayaran agent (artikel tech-champion).
- PayPerimeter (cap on-chain + policy layer), AgentBadge/Arc envelopes
  (rolling cap), sra-riskgate (rolling budget + anomaly hold) sudah
  mengirimkan variasinya; paten IBM 2018 sudah mengklaim limit dinamis
  buat mobile wallet.
- Belum ada yang mengirim cap yang menyesuaikan diri **sepenuhnya on-chain
  buat agent** — tapi idenya jelas "sudah di udara". Klaim barunya tipis.
- Berguna dan bisa dibangun (sedang) — tapi ini **evolusi dari kebijakan
  inti**, bukan senjata yang berdiri sendiri.

---

## Rekomendasi: SENJATA = "JEJAK" (kandidat 1)

**Kenapa dia menang:**

1. **Satu-satunya kandidat yang lolos uji prior art dengan jujur.** Semua
   yang lain punya prior art yang kuat dan gampang ditemukan juri. Jejak
   punya prior art di lapisan lain (orkestrasi, routing, teori) — tapi
   TIDAK ADA di lapisan pembayaran.
2. **Persis inspirasi user.** Ini sarang semut yang dipindah ke uang:
   jejak → feromon, penguapan → feromon yang memudar, mengikuti jejak →
   semut mengikuti jalur, struktur muncul → jaringan pembayaran yang
   mengorganisasi diri.
3. **Paling demoable.** Juri melihat jejak terbentuk, menguat, menguap, dan
   runtuh — dalam 30 detik, tanpa perlu penjelasan panjang.
4. **Menjawab pertanyaan first-principles:** apa yang bisa dilakukan agent
   dengan uang yang bisa diprogram, yang manusia tidak bisa? **Membaca
   jejak dan mengikuti jalur tanpa direktori, tanpa daftar, tanpa bos.**
5. **Bisa dibangun (2–3 hari)** dan duduk di atas core yang sedang jalan
   — bukan proyek baru dari nol.

**Pitch satu baris (buat juri):**

> "Agent menemukan siapa yang harus dibayar dengan mengikuti jejak
> pembayaran agent lain — tanpa direktori, tanpa skor, tanpa bos. Jejak yang
> tidak diperbarui menguap sendiri."

## Urutan build baru (senjata jadi pusat)

1. **Core** (sedang jalan): anipay.sol + relayer + dashboard + demo DataHub.
2. **SENJATA — Jejak** (2–3 hari, begitu core stabil): `Trail.sol` +
   integrasi + peta jejak + script `follow-trail`. **Dibangun PERTAMA di
   antara fitur-fitur.**
3. **Pendukung, sesuai urutan user (6,1,2,3,4,5,8):** 6 x402+kebijakan,
   1 escrow (jejak terkuat datang dari escrow yang selesai — escrow adalah
   pemasok feromon utama), 2 payee registry (fallback saat jejak kosong),
   3 antrean persetujuan (override manusia), 4 analitik (peta jejak adalah
   bagian dari analitik), 5 langganan, 8 paket kebijakan.
4. **Roadmap:** 7 budget pool (sudah diputuskan user).
5. **Tidak dibangun:** fiat dalam bentuk apa pun (dibatalkan user).

## Yang harus disampaikan ke agent build (setelah user setuju)

- Bangun `Trail.sol` begitu core stabil, SEBELUM fitur 6/1/2/3/4/5/8.
- Demo diperpanjang satu babak: **babak jejak** (adegan 1–5 di atas),
  setelah demo DataHub utama.
- README + submisi: senjata dijelaskan duluan (pitch satu baris di atas),
  dengan bagian "Prior art & kejujuran" yang mengakui Anthills +
  Ledger-State Stigmergy paper + ACO — dan menjelaskan bedanya (lapisan
  pembayaran, jejak = settlement, bukan orkestrasi/routing/teori).
- Kelemahan wash trading + cold start ditulis jujur di README beserta
  mitigasinya (diversitas payer; stake di mainnet sebagai roadmap).

---

## Sumber (pencarian web 27 Nov 2026)

- Ledger-State Stigmergy (Paredes García) — paperz.dev / themoonlight.io:
  ledger sebagai medium stigmergi; "belum ada framework application-layer".
- Anthills (PyPI, Mar 2026, github.com/t1dm-ai/anthills): pheromone board
  buat orkestrasi agent — tanpa pembayaran.
- Boomlex "Emergent Swarm Intelligence" + Medium "Biomimetic routing":
  jejak buat routing/optimasi model & tool — bukan pembayaran.
- Agent Labor (Chainlink hackathon), MeshLedger (Base), Purple Flea,
  AgentJobs.sol (ERC-8004): escrow agent-ke-agent — sudah ada.
- Chainscore Labs (SLA smart contract supply chain); paten AS 14314054
  (2014, time-dependent payment): bayar-menyusut-kalau-telat — sudah ada.
- PayPerimeter, AgentBadge/Arc, sra-riskgate, paten IBM 2018: cap/limit
  dinamis — sudah ada / sudah di udara.
- FEATURES.md, DESIGN.md, PRE-BUILD.md (lokal, ~/workspace/aevum-hackathon/).
