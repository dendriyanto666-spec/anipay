# Aevum Builder Challenge #1 — Pre-Build (cicil)

**Status:** cicil pre-build, 25 Nov 2026. BUKAN build — build serius habis Gemma freeze 1 Des, deadline **11 Des 2026 15:00 WIB**. Desain dasar: [DESIGN.md](./DESIGN.md) ("AgentPay").
**Riset oleh:** koordinator cicil Aevum (2 agen riset paralel + verifikasi RPC langsung).

---

## 1. Relayer hosting (gratis) — TEMUAN + REKOMENDASI

Relayer = service Node.js kecil (pola `relay/route.ts` kit), traffic sangat kecil, tapi harus standby saat video demo + live deployment untuk juri. Wallet relayer hanya berisi sedikit tQDAY testnet.

### Perbandingan

| Layanan | Free tier | Sleep / idle | Cold start | Cocok? |
|---|---|---|---|---|
| **Render Free** | $0; 512 MB / 0,1 CPU; 750 jam/bln/workspace; **tanpa kartu** | **Ya — 15 mnt idle** | **~1 mnt** (loading page) | ⚠️ Cukup, dengan keep-alive + pemanasan |
| **Fly.io Free (BARU ~23 Nov 2026)** | **$5 usage/bln**; Machine 512 MB = **$3,69/bln** (dalam jatah); maks. 3 Machines; **kartu wajib** | **Tidak, jika `auto_stop_machines = "off"` + `min_machines_running = 1`** (default-nya auto-stop!) | MicroVM <1 dtk (klaim Fly); total Node.js **belum terverifikasi** | ✅ **Paling cocok (pilihan utama)** |
| **Railway Trial → Free** | Trial $5 sekali/30 hari, **tanpa sleep**; lalu Free $1/bln (tidak cukup buat selalu nyala); **tanpa kartu** | Trial: tidak tidur. Free: tidur 5–10 mnt | Wake-up Free **belum terverifikasi** (sekunder: bisa lambat/502) | ⚠️ Cadangan jangka pendek saja (trial menutup deadline 11 Des) |
| **Koyeb Free** | 1 service 512 MB/0,1 vCPU; **kartu wajib, hold $29** | Scale-to-zero setelah 1 jam | 1–5 dtk (sekunder) | ❌ Jangan andalkan — status free tier untuk pendaftar baru **belum terverifikasi** (laporan: wajib Pro $29/bln sejak Feb 2026) |
| **Oracle Always Free** | VM ARM 2 OCPU/12 GB, 200 GB disk, 10 TB egress; selamanya | **Tidak tidur** (VM) | N/A | ⚠️ Kuat tapi berat: setup manual penuh + **risiko direklamasi kalau idle 7 hari** (<20% CPU+network+memory) + kapasitas ARM sering habis |
| **GCP e2-micro** | 1 VM 2 vCPU/1 GB, 744 jam/bln; region US saja | **Tidak tidur** (VM) | N/A | ⚠️ Cadangan VM; biaya IPv4 **belum terverifikasi** |

### Rekomendasi

- **Utama: Fly.io Free** — 1 Machine shared-cpu-1x 512 MB ($3,69/bln, dalam jatah $5/bln). Satu-satunya opsi gratis yang benar-benar selalu nyala tanpa trik keep-alive. Langkah wajib: `auto_stop_machines = "off"` + `min_machines_running = 1` di `fly.toml`, deploy dari Dockerfile, private key relayer sebagai `fly secrets` (jangan di repo), pantau billing 2–3 hari pertama. **Syarat: kartu kredit wajib.** Karena plan ini baru diumumkan ~23 Nov 2026, **verifikasi ulang halaman pricing Fly.io saat deploy**.
- **Cadangan: Render Free + keep-alive** — tanpa kartu, deploy paling mudah (git push). Trik: endpoint ringan `GET /health` di-ping dari luar tiap 5–10 mnt (mis. UptimeRobot free). Risiko: cold start ~1 mnt kalau keep-alive gagal; kuota 750 jam nyaris pas untuk 1 service; apakah Render mengizinkan keep-alive **belum terverifikasi** (bukan jaminan). Operasional demo: panaskan service 5 mnt sebelum rekam / sebelum juri buka link.
- **Fallback: relayer dari laptop/VM sendiri saat rekam video** — layak sebagai fallback darurat (tanpa sleep, tanpa kartu), **tidak layak sebagai "live deployment untuk juri"** (URL tidak stabil, laptop harus nyala terus).

### Keamanan (semua opsi hosted)

Pakai wallet relayer **khusus demo, terpisah** dari wallet pribadi/agent, isi hanya tQDAY secukupnya untuk beberapa transaksi demo, dan **rotasi/ganti wallet setelah demo selesai**. Jangan pernah taruh seed phrase di repo atau env yang di-commit.

### Sumber

- Render docs Free: https://render.com/docs/free
- Fly.io Free plan (changelog): https://fly.io/changelog/introducing-the-free-plan/ · Pricing: https://fly.io/pricing/
- Railway Free Plan: https://docs.railway.com/pricing/free-plan
- Koyeb Pricing FAQ: https://www.koyeb.com/docs/faqs/pricing
- Oracle Always Free: https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm

---

## 2. Demo story — DRAF NARASI

**Cerita utama (dipilih): agent bayar API/data ke merchant.** Paling jelas + paling gampang didemo + paling nyambung ke track Native AI Assistants.

### Skenario

- **Aktor:** Slamet (AI agent) dan merchant "DataHub" (API data harga token, mock merchant di demo).
- **Angka demo:** 1 panggilan API = **0,50 tUSD8**; kebijakan agent: cap per pembayaran **1 tUSD8**, cap harian **5 tUSD8**, allowlist hanya DataHub, jendela signature 1 jam, revoke instan oleh manusia.
- **Alur (5 beat, semua terverifikasi on-chain):**
  1. **Setup (15 dtk):** dashboard menunjukkan kebijakan aktif agent (cap, allowlist, expiry) + saldo. Narasi: "Agent ini mau beli data, tapi dia tidak pegang gas dan tidak pegang key berkuasa penuh."
  2. **Cek kebijakan (script headless):** agent mau bayar 0,50 tUSD8 ke DataHub → cek allowlist ✓, ≤ cap per pembayaran ✓, total hari ini ≤ cap harian ✓ → lanjut. (Kalau gagal, tolak dengan pesan sederhana — tidak ada signature.)
  3. **Sign + relay:** agent tanda tangan EIP-3009 `ReceiveWithAuthorization` off-chain (nonce terikat order, 1 jam) — **tanpa gas, tanpa tQDAY, tanpa browser** → relayer submit `payWithAuthorization` → tUSD8 pindah ke DataHub → event `Paid` = receipt + jejak audit on-chain (tampilkan tx hash + link explorer).
  4. **Dashboard:** order lunas, receipt tampil, total belanja hari ini naik 0,50 tUSD8.
  5. **Demo negatif (bukti keamanan, 3 potongan singkat):** (a) bayar 2 tUSD8 (di atas cap 1 tUSD8) → **ditolak contract**; (b) bayar ke merchant di luar allowlist → **ditolak**; (c) manusia tekan **revoke** → otorisasi berikutnya **gagal**. Narasi: "Key agent bocor pun tidak bisa menguras apa pun."
- **Penutup (10 dtk):** kenapa AI butuh ini + jalan ke mainnet QDay Feb 2027 + fast track.

**Cerita cadangan (kalau waktu cukup, babak ke-2): agent bayar agent lain** — Agent A menyewa Agent B untuk satu tugas, bayar saat tugas selesai. Lebih "agentic" (kriteria 4), tapi butuh 2 agent di demo — simpan sebagai ekstensi, bukan cerita utama.

### Yang masih diputuskan user

Konfirmasi cerita utama (agent bayar API/data ke DataHub) vs cerita cadangan (agent bayar agent). Rekomendasi koordinator: cerita utama.

---

## 3. Nama — KEPUTUSAN

**KEPUTUSAN USER (25 Nov ~08:34 WIB): nama final = "anipay" (Agent API Pay — user: "AgeNapIPay").** Menggantikan usulan koordinator "AgentPay".

Alasan (dari koordinator, tetap berlaku): paling jelas (langsung kebaca: pembayaran buat agent), pendek, cocok dengan track "Native AI Assistants", gampang diingat juri, repo/domain-friendly.

Alternatif (ditolak, dengan alasan):
- **ScopePay** — menekankan kebijakan ber-batas (scoped), tapi kurang langsung kebaca "buat agent".
- **PermitPay** — menekankan EIP-3009 permit, tapi terlalu teknis, juri non-teknis kurang nangkap.
- **AgentPocket** — metafora dompet, tapi "Pocket" menyiratkan menyimpan dana (agent justru TIDAK menyimpan dana — itu poin keamanannya).

**Keputusan user (25 Nov ~08:34 WIB): "anipay" FINAL.** Alternatif di bawah ditolak.

---

## 4. Payout eligibility — ⚠️ BELUM TERVERIFIKASI, RISIKO TERBESAR

### Yang terverifikasi

- Hadiah **$1.500 USDT: 1st $800, 2nd $500, 3rd $200** (halaman DoraHacks + starter kit, identik).
- Halaman challenge hanya bilang: *"Compliance: Submission deadlines are firm, and prize distributions are subject to eligibility checks."* — isi "eligibility checks" **tidak dirinci di mana pun**.
- **Usia minimum 18 tahun** (QDay Terms of Use §3). **Indonesia tidak masuk daftar sanksi** QDay ToU §3 (domisili Indonesia saja tidak memblokir menurut teks ini). Solo atau tim 2–4 orang; semua kode dibuat selama build window; semua contract di Aevum testnet dengan test token saja.
- Verifikasi `#verify` (react ✅) di Discord QDay itu **hanya untuk role Verified agar bisa pakai faucet** — **bukan KYC identitas**.

### Yang BELUM TERVERIFIKASI (jangan diasumsikan)

- **Apakah payout butuh KYC / dokumen pemerintah (KTP/paspor/SIM)?** Tidak disebut di halaman challenge, starter kit, QDay ToU, maupun DoraHacks Privacy Policy. DoraHacks Terms of Use (https://dorahacks.io/policy/term-of-use) **gagal dibuka — HTTP 405**, jadi tidak bisa dicek.
- **Chain USDT + mekanisme bayar:** tidak disebut di mana pun (Ethereum? BSC? Tron? Solana? Aevum sendiri?). Tidak ada instruksi alamat wallet, tidak ada tenggat bayar setelah pengumuman 15 Des.
- **Apakah ada pengecualian hadiah kecil / pengalihan ke anggota tim ber-ID / jalur alternatif tanpa ID?** Tidak ditemukan di sumber mana pun — jangan berasumsi bisa.
- **NPWP / tax form:** tidak disebut di sumber mana pun — tidak terbukti dibutuhkan, tapi juga tidak terbukti tidak dibutuhkan.

### Pola dari hackathon DoraHacks lain (ANALOGI — bukan aturan Aevum, jangan dianggap berlaku)

- **Delphi Agent Arena** (DoraHacks, periode sama 13 Nov–11 Des 2026): *"Prizes are paid in USDC after the integrity review, sanctions screening and KYC."*
- **Cambrian SDK Hackathon** (platform DoraHacks): *"The Company reserves the right to require Know Your Customer (KYC) checks from finalists or any Participant at its sole discretion. Refusal or failure to pass KYC may result in disqualification … or forfeiture of Prizes."*

**Implikasi buat user (tanpa KTP):** kalau ternyata KYC dokumen pemerintah diwajibkan tanpa pengecualian, hadiah kemungkinan **tidak bisa dicairkan**. Build tetap bisa dilanjutkan untuk portofolio + fast track mainnet builder program, tapi **jangan hitung hadiah $800/$500/$200 sebagai pendapatan yang pasti** sebelum ada jawaban tertulis dari QDay.

### Yang harus ditanyakan (SEBELUM 11 Des, idealnya sekarang)

**⛔ DIBATALKAN user 25 Nov ~08:38 WIB ("Enggak usah di tanyain") — user PUNYA KTP dan akan urus KYC kalau penting; tidak perlu tanya QDay. Teks pertanyaan di bawah ini disimpan sebagai arsip saja.**

- **QDay Discord** — channel Builder Challenge (jam kerja Sen–Jum 10:00–18:00 HKT; link via tombol "QDay Discord" di https://aevum-starter-kit.vercel.app/docs atau halaman DoraHacks) dan/atau email **support@qday.io** (kontak resmi QDay ToU §22). Alternatif: support@dorahacks.com.
- **Pertanyaan persis (copy-paste, bahasa Inggris):**
  > "For the Aevum Builder Challenge #1 prizes ($800/$500/$200 USDT): (1) Is KYC or government-issued ID required to receive the prize? If yes, which documents are accepted — passport, national ID (KTP), driver's license? (2) Is there any exception or alternative for a winner who has no government-issued ID at all? (3) How is the USDT paid — to which wallet address, on which chain, and when after the Dec 15 announcement? (4) Is there an age minimum, a list of restricted countries, or a tax form required? I am based in Indonesia. (5) If a team wins, who receives the prize and how is it split?"

### Sumber

- Halaman challenge: https://dorahacks.io/hackathon/qday/detail
- Starter kit: https://aevum-starter-kit.vercel.app/docs
- QDay Terms of Use: https://qday.io/terms-of-use
- DoraHacks Privacy Policy: https://cdn.dorahacks.io/policy/DoraHacks-Privacy-Policy.pdf
- Analogi: Delphi via https://www.hackathonradar.com/database/hackathon/agent-arena-competition-evidence-mining-2026 · Cambrian ToU via https://www.cambrian.one/cambriansdkhackathon/terms-and-conditions

---

## 5. Saldo faucet agent wallet — TERVERIFIKASI ULANG (25 Nov ~08:28 WIB, read-only)

Via RPC QDay (`https://rpc-test.qday.info`, `cast`, chain-id terverifikasi **44005**):

| Aset | Saldo | Keterangan |
|---|---|---|
| tQDAY (native gas) | **1,000000000000000000** (1e18 wei) | Persis klaim 24 Nov |
| tUSD8 (`0x456569838f1d43009A91ebA4263147Afd7233483`) | **5.000.000 raw = 5,0 tUSD8** (6 decimals) | Persis klaim 24 Nov |

Wallet agent EVM: `0xBC49bB357eC028Ad195821627b2f4c4eF92ac984`. **Tidak ada spending sejak klaim.** Cukup buat deploy (deploy Checkout < 0,01 tQDAY) + demo.

---

## Keputusan user (25 Nov ~08:34 WIB) — SUDAH DIPUTUSKAN

1. **Relayer hosting: Render Free + keep-alive** — user TIDAK punya kartu kredit, jadi Fly.io Free (kartu wajib) GUGUR. Render tanpa kartu, tapi tidur 15 mnt idle + cold start ~1 mnt → keep-alive ping + pemanasan 5 mnt sebelum demo/juri.
2. **Payout KYC: BUKAN BLOCKER — pertanyaan ke QDay DIBATALKAN user (25 Nov ~08:38 WIB).** User PUNYA KTP (koreksi atas catatan lama yang bilang tidak punya), cuma males urus KYC — akan diurus kalau penting ("kalo urusan nya penting gw hajaar"). Jadi kalau anipay menang, KYC bisa dilakukan dan hadiah bisa dicairkan.
3. **Demo story: DISETUJUI** — cerita utama agent bayar API/data ke DataHub (0,50 tUSD8/call), user: "kalo itu cetusan ide baru dan berguna buat agent approve".
4. **Nama: "anipay" FINAL** (Agent API Pay — user: "AgeNapIPay"). DESIGN.md sudah diganti semua (AgentPay → anipay, termasuk contract anipay.sol).

## Yang TIDAK dilakukan di cicil ini

Tidak ada deploy, spending, submit, atau pemanggilan Gemini API. Semua di atas riset + dokumen saja. Build serius mulai habis Gemma freeze 1 Des.

---

## Optimasi Render Free — cold start / molor (jawaban user 25 Nov ~08:38 WIB)

User: Render gratis "suka molor" — bisa dioptimalin atau bakal ngerepotin aja? Jawaban: **bisa dioptimalin, dan nggak bakal terlalu ngerepotin** — karena relayer cuma dibutuhin pas ada pembayaran; sisanya (dashboard, kebijakan, receipt) jalan di Vercel (statis, selalu cepat).

Cara ngakalinnya (diterapkan saat build, habis Gemma freeze 1 Des):
1. **Keep-alive ping (trik standar):** service luar gratis (mis. UptimeRobot free) ping `GET /health` relayer tiap 5 mnt → service tidak pernah idle 15 mnt → tidak tidur. Umum dipakai, tapi BUKAN jaminan (Render bisa mengubah perilaku; kalau pinger-nya mati, service tidur lagi).
2. **Boot cepat:** relayer dibuat sekecil mungkin (Node.js, dependensi minim, image kecil, tanpa proses berat saat start) → cold start jadi hitungan detik, bukan ~1 menit.
3. **Heartbeat dari dashboard:** selama ada yang membuka halaman demo, dashboard ping relayer tiap beberapa menit dari browser pengunjung → tetap hangat selama halaman dibuka (traffic asli).
4. **Pemanasan sebelum demo:** panaskan service 5 mnt sebelum rekam video / sebelum juri buka link.
5. **Alternatif cadangan — Railway Trial:** $5 sekali pakai / 30 hari, TANPA sleep, tanpa kartu. Trial yang dimulai ~1 Des menutup deadline 11 Des + masa juri. Kalau Render terbukti ngerepotin saat build, pindah ke Railway Trial.

---

## Opsi hosting tambahan dari user (25 Nov ~08:47 WIB) + verdict

User kirim daftar opsi gratis. Verdict per opsi (dicek 25 Nov):

### 1. Cloudflare Workers — ⭐ PALING MENJANJIKAN, kandidat utama baru
- Free plan: **100.000 request/hari, TANPA kartu kredit** (terverifikasi dari beberapa sumber, dicek Okt–Nov 2026), **tidak ada sleep yang terdokumentasi**, + 5 cron trigger gratis. Lewat cap → request gagal (Error 1027) sampai reset tengah malam UTC; tidak ada tagihan.
- Relayer sebagai Worker: fungsi stateless (terima signature EIP-3009 → submit tx via RPC QDay), private key di Workers Secrets. Arsitektur ini cocok.
- **Yang perlu dibuktikan pas build (1 Des):** ethers.js jalan di runtime Workers + signing + submit tx muat dalam batas **10 ms CPU/request** (free). Kalau terbukti → ngalahin Render (tanpa sleep sama sekali, tanpa kartu).
- Sumber: dev.to (free-hosting-without-a-credit-card, dicek 13 Okt 2026), Cloudflare pricing Nov 2026.

### 2. GitHub Actions (cron) — BUKAN host relayer, tapi ping keep-alive gratis
- Tidak bisa terima request HTTP on-demand → tidak bisa jadi relayer. Tapi BISA jadi pinger keep-alive buat Render: cron tiap 10 menit, gratis 2.000 menit/bln (4.320 run × ~10 dtk ≈ 720 menit — muat). Alternatif yang lebih gampang: UptimeRobot free (50 monitor, interval 5 menit).
- Cloudflare Workers juga punya cron trigger gratis (5) — bisa dipakai untuk tugas berkala.

### 3. AWS Free Tier — GUGUR (kartu wajib saat daftar)
- Pendaftaran AWS butuh kartu kredit → tidak bisa. Juga terbatas 12 bulan.

### 4. Alibaba Cloud — kemungkinan GUGUR
- Free trial terbatas waktu + biasanya minta kartu/payment method saat daftar. Prioritas rendah; verifikasi hanya kalau opsi lain gagal.

### 5. Northflank Sandbox — ⛔ GUGUR, TERVERIFIKASI LANGSUNG 25 Nov ~09:02 WIB (tes akun beneran)
- Signup GRATIS tanpa kartu (via Google, username slametkopling, plan Developer Sandbox Free; tanpa verifikasi email, tanpa nomor HP). Akun + tim "SlametKopling's Team" + project "Default" (US-Central) dibuat 25 Nov ~08:59 WIB.
- **TAPI: bikin service PERTAMA wajib kartu.** Form Create service menampilkan banner: "Payment method required — Creating this service requires a card. You'll be asked to add one at the end of the form, or you can add one now. You will not be charged for this service." + "Add a card to complete this form — We use your card to verify your account and help prevent abuse." Billing page: "No payment methods added." **Tidak ada kartu yang ditambahkan, tidak ada yang di-deploy.**
- Jadi yang benar = billing docs (payment method wajib), BUKAN halaman pricing ("No card needed").
- Sandbox yang tertera: 2 services, 2 jobs, 1 addon, 1 BYOC cluster; region gratis cuma US-Central + Europe-West (15 dari 17 region digembok). Default service: nf-compute-10, 0,1 vCPU/256 MB, 1 instance, tanpa autoscaling.
- **Kesimpulan: Northflank TIDAK bisa dipakai tanpa kartu.** Akunnya tetap ada (gratis) kalau nanti ada kartu/PayPal — tapi untuk Aevum sekarang, gugur.

### 6. Zeabur — ⛔ JANGAN DIPAKAI (tutup!)
- Free plan auto-sleep 15 menit (sama kayak Render), DAN **Zeabur mengumumkan berhenti beroperasi 31 Des 2026 — shared cluster DI-PAUSE mulai 1 Des 2026**, persis saat build kita mulai. Mati total buat Aevum. (Sumber: agentlab.cresclab.com, dari halaman resmi Zeabur, dicek 31 Okt 2026.)

### Keputusan hosting FINAL (diperbarui 25 Nov ~09:12 WIB)
- **UTAMA: Cloudflare Workers** — naik dari cadangan setelah Kamatera gugur. Tanpa kartu, tanpa sleep, 100k req/hari; bukti ethers + 10ms CPU pas build (1 Des).
- **CADANGAN (2): (1) Render Free + keep-alive** · **(2) Railway Trial** ($5/30 hari, tanpa sleep, tanpa kartu).
- **GUGUR:** Kamatera (wajib kartu pas bikin server — terverifikasi langsung 25 Nov, DIBUANG user 25 Nov ~09:12), Northflank (wajib kartu pas bikin service — terverifikasi langsung 25 Nov), Zeabur (tutup 1 Des), AWS (kartu wajib), Alibaba (kemungkinan kartu). DO/Linode/Vultr: hanya kalau user punya PayPal (belum dijawab).
- Riwayat: Kamatera sempat dipilih jadi UTAMA 25 Nov ~09:04 (klaim tanpa kartu dari review site) — dibatalkan 25 Nov ~09:12 setelah tes akun langsung membuktikan kartu wajib.

---

## Kredit sambutan VPS — IBM / DigitalOcean / Vultr / Linode (tambahan user 25 Nov ~08:50 WIB) + temuan Kamatera

User: "IBM Cloud / DigitalOcean / Vultr / Linode: tidak gratis permanen, tapi sering ada kredit sambutan ($100-200) yang cukup untuk beberapa bulan."

**Instruksi user: rekomendasi dia = jalur UTAMA; Render Free + Railway Trial = CADANGAN, dipakai hanya kalau semua rekomendasi utama banyak hambatan.**

### Hasil verifikasi (25 Nov, dari halaman resmi + review 2026)
| Provider | Kredit | Masa | Kartu saat daftar? | Catatan |
|---|---|---|---|---|
| **DigitalOcean** | **$200** | **60 hari** | **Wajib kartu** (atau PayPal) | Paling dermawan. Auto-bill setelah kredit habis / 60 hari — HAPUS resource sebelum itu. Auth hold $1. |
| **Linode (Akamai)** | $100 | 60 hari | **Wajib payment method** (kartu atau PayPal) | Sama seperti DO, setengah kredit. Auto-bill setelahnya. |
| **Vultr** | $100 | **14 hari** (ketat!) | **Kartu, atau PayPal + $1** | 14 hari dari daftar — mulai 1 Des nutupin deadline 11 Des, tapi mepet. Auto-bill setelahnya. |
| **IBM Cloud** | $200 | 30 hari | **Belum terverifikasi, kemungkinan minta kartu** | Prioritas rendah. |
| **Kamatera** ⛔ GUGUR (tes akun langsung 25 Nov ~09:12 WIB) | $100 | 30 hari | **Kartu WAJIB** | Klaim "tanpa kartu" SALAH — daftar akun bisa pakai email/Google saja, tapi bikin server TERKUNCI di langkah "Add Billing Profile" (minta nama, alamat, nomor HP) dan halaman free-trial menyatakan "Free trial requires valid credit card". Tidak ada kartu yang ditambahkan, tidak ada server dibuat. **DIBUANG user 25 Nov ~09:12 ("Kamatera buang revoke masukin sampah").** |

### Kuncinya: PayPal?
DO/Linode/Vultr menerima **PayPal** sebagai payment method (bukan cuma kartu). Kalau user punya PayPal → DO $200/60 hari jadi kandidat utama yang kuat (VM beneran, tanpa sleep, kontrol penuh). Kalau tidak punya PayPal → ketiganya gugur, dan Kamatera (tanpa kartu) jadi VPS utama.

### Ranking terbaru (25 Nov, sesuai instruksi user)
**UTAMA (rekomendasi user):**
1. **Cloudflare Workers** — tanpa kartu, tanpa sleep, 100k req/hari. Verifikasi pas build (ethers + 10ms CPU).
2. **DigitalOcean $200/60 hari / Linode $100/60 hari / Vultr $100/14 hari** — HANYA kalau user punya PayPal. DO paling dermawan.
3. **GitHub Actions cron** — ping keep-alive saja, bukan host.
4. IBM Cloud — belum terverifikasi, prioritas rendah.
**CADANGAN (dipakai hanya kalau semua di atas banyak hambatan):**
- **Render Free + keep-alive** · **Railway Trial** ($5/30 hari, tanpa sleep, tanpa kartu).
**GUGUR:** Zeabur (tutup 1 Des), AWS (kartu wajib), Alibaba (kemungkinan kartu), **Northflank (wajib kartu pas bikin service — terverifikasi langsung 25 Nov)**, **Kamatera (wajib kartu pas bikin server — terverifikasi langsung 25 Nov, DIBUANG user)**.
