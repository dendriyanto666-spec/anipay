# anipay — Demo Video Storyboard (draft, 27 Nov 2026 ~23:35 WIB)

Status: DRAFT — siap dibangun begitu kakangku jawab 2 pertanyaan di bawah.
Jenis: **VIDEO PRODUK** (bukan Spesial) — kinetic typography + UI asli di
desktop + dub Aria singkat, ringan, 1 joke. Bahasa default: Indonesia
(sesuai standing rule); lihat "Keputusan" di bawah kalau mau English buat juri.

## Fakta yang dipakai (semua sudah terverifikasi live, 27 Nov)
- Dashboard: https://anipay-dashboard.pages.dev/ — data live: policy 1,00/5,00
  tUSD8, terpakai 4,30/5,00, agen 0,30 tUSD8, DataHub 4,30, gas relayer
  0,0459 tQDAY; dua kamar Dug (price-data + weather-data, 5 pts).
- Worker: https://anipay-relay.slametkopling.workers.dev
- Kontrak inti: 0x654dBE12Ab5C7f9321dd3CE147bf827E930ee76C, chain 44005.
- Senjata (fitur 9): Trail + Nest — Galian + Jejak Teruji. Jejak cuma tumbuh
  dari pemakaian TERBUKTI, bukan jumlah bayar mentah.
- Fitur pendukung (semua live): x402 gate, escrow, payee registry, approval
  queue, analytics + auto-pause, subscription, policy packs.
- Explorer: https://explorer-test.qday.info/tx/<hash>

## Struktur (~60–75 detik, 1 ide per beat, ~5–8 dtk/scene)
1. **Hook (0–5 dtk)** — Teks besar: "Agen AI bayar sendiri."
   Dub: "Agen AI sekarang bisa bayar sendiri — tanpa gas, tanpa kartu."
   Visual: logo anipay + dashboard sekilas di frame desktop.
2. **Masalah (5–12 dtk)** — Teks: "Kartu? Nggak bisa. Gas? Mahal. Tanpa batas? Bahaya."
   Dub: "Masalahnya, agen nggak bisa pegang kartu — dan bayar tanpa batas itu
   bahaya." Visual: kartu ditolak / gas meter naik (joke ringan di sini).
3. **Beat 1 — Bayar ber-batas (12–28 dtk)** — Dashboard: klik bayar 0,10
   tUSD8 ke DataHub → relayer antar tanda tangan → tx on-chain
   0x16aa8959… (x402: 402 → bayar → 200 juga boleh masuk sini).
   Dub: "anipay bayar pakai izin bertanda tangan — dibatasi 1 per bayar,
   5 per hari, cuma ke DataHub. Lewat dari itu? Ditolak sebelum uang gerak."
4. **Beat 2 — Senjata: sarang yang menggali sendiri (28–45 dtk)** — Cerita
   0,50 yang DITOLAK waktu weather-data masih nursery, lalu 5 pemakaian
   terbukti → kamar tergali → 0,50 yang sama DITERIMA (tx 0x9247d9d4…).
   Teks: "Bayar saja tidak cukup. Yang terbukti dipakai — itu yang menumbuhkan."
   Visual: peta Nest (dua kamar Dug), dua tx berdampingan: ditolak vs diterima.
5. **Beat 3 — Jaring pengaman (45–58 dtk)** — Montase cepat: 0,60 nunggu
   manusia (approval queue, tx 0xf2356c6c…), escrow #1 selesai (0,20 dilepas),
   DataHub terverifikasi (payee registry), paket kebijakan sekali klik.
   Dub: "Yang besar nunggu manusia. Yang kerja dibayar per milestone.
   Yang palsu ketahuan sebelum dibayar."
6. **Tagline + logo (58–70 dtk)** — Teks: "Payments build the trail.
   Verified outcomes make it grow." + "anipay — Aevum testnet · chain 44005"
   + dashboard URL. Dub: "anipay. Bayar membangun jejak — yang terbukti
   yang menumbuhkan."

## Gaya (dari video-style-guide)
- Produk web → tampilkan di DESKTOP + kursor besar kontras, gerak disengaja
  (klik elemen yang dibahas), jangan melayang.
- Background kaya, tidak kosong: gradien teal dashboard (#0f766e → #0c2b28),
  bentuk mengambang. Palet konsisten.
- BGM + SFX (klik, transisi, pop) — sumber lisensi dikonfirmasi sebelum render.
- Dub Aria (avocado_v2:MAI_01), perempuan, lembut, Bahasa Indonesia, nada rata
  (normalisasi loudnorm semua chunk). Dub pendek — teks kinetik yang bawa pesan.
- Render: Remotion (motion-design skill). Screenshot dashboard via
  chrome-headless-shell (sudah terbukti di VM ini).

## Aset yang sudah ada (tidak perlu belanja on-chain baru)
- Hasil demo tercatat: app/nest-demo-result.json + app/features-demo-result.json
  (semua tx hash + angka di atas).
- Dashboard live (bisa di-screenshot ulang kapan saja).
- **Catatan saldo: agen tinggal 0,30 tUSD8 / 0,9290 tQDAY; faucet sudah
  kepakai (sekali per akun).** Video ini dirancang PAKAI hasil demo yang
  sudah direkam — tidak butuh transaksi baru. Kalau mau take live baru,
  cuma cukup buat 3× bayar 0,10.

## Keputusan yang ditunggu dari kakangku (2 hal)
1. **Bahasa:** Indonesia (default, sesuai aturan) atau English buat juri
   internasional? (Dub + teks ikut bahasa yang dipilih.)
2. **Take:** pakai hasil demo yang sudah direkam (tanpa biaya, siap jalan)
   atau mau take live baru (cuma cukup 3× 0,10 — dan butuh top-up faucet
   sebelum hari demo berikutnya)?
