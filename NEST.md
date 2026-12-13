# anipay — SARANG (arsitektur nest, ronde 2, 27 Nov 2026)

**Status:** riset saja. Build inti (AniPay.sol + relayer + dashboard + demo
DataHub) sedang jalan paralel oleh agent build — **jangan ganggu build inti**.
Dokumen ini yang menentukan peta sarang + SATU senjata (ruangan ke-9).

**Koreksi user (kakangku) 27 Nov ~21:46 WIB:** fitur kita itu 8 + 1 senjata
yang belum ketemu = **9 total**. Sarang semut yang dimaksud BUKAN cuma jejak
feromon — tapi **PROSES membangun sarang dari tanah kosong menjadi labirin
lengkap** dengan ruangan khusus: ada tempat penyimpanan, ada tempat ratu, ada
jalur-jalurnya, dsb. Sarang semut INI yang diimplementasikan ke sistem anipay.
Jejak (pheromone trails) cuma satu bagian — jalur mencari makan — bukan
keseluruhan visi.

**Konfirmasi user 27 Nov ~21:48 WIB: "9 fitur itu anggaplah ruangannya"** —
kesembilan fitur ADALAH ruangan-ruangan sarang. Terowongan penghubung =
jejak pembayaran (Jejak). Ruang ratu = inti kebijakan pemilik. Ruang
penyimpanan = treasury/escrow. **Jumlah/daftar fitur TIDAK berubah: 9
ruangan, titik.**

**Yang berubah dari ronde 1 (WEAPON.md):** "Jejak" bukan lagi senjata —
Jejak adalah TEROWONGAN (infrastruktur penghubung). Senjata ronde 2 adalah
mekanisme pertumbuhan sarang itu sendiri (ruangan ke-9). Semua penilaian
kebaruan ronde 1 tetap berlaku buat kandidat-kandidat yang sudah mati di
sana — jangan ulangi mereka.

---

## Sarang dalam satu paragraf

anipay bukan aplikasi dengan daftar fitur — anipay adalah **sarang yang
menggali dirinya sendiri**. Saat deploy, yang ada hanya tanah kosong + satu
ruangan ratu (inti kebijakan). Setiap pembayaran yang sukses adalah
segumpal tanah yang diletakkan semut: jejak terbentuk, terowongan tergali,
dan terowongan yang ramai menjadi ruangan. Ruangan yang tidak dipakai
runtuh sendiri dan dananya kembali ke perbendaharaan. Tidak ada cetak biru
di muka; **struktur sarang adalah sejarah pemakaiannya sendiri** — dan peta
sarang di dashboard adalah state on-chain yang dirender, bukan hiasan.

**Kisah pendirian (persis cara semut memulai sarang):** satu ratu (pemilik)
menggali terowongan vertikal + satu ruangan awal, lalu menutup diri di
dalamnya. Rombongan pekerja pertama menetas dan mengambil alih penggalian —
ratu tidak pernah menggali lagi; tugasnya hanya menetapkan aturan
(feromonnya menjadi cetakan bagi bangunan di sekelilingnya). Begitu juga
anipay: pemilik menetapkan kebijakan sekali di Ruang Ratu, lalu sistem
tumbuh sendiri dari pemakaian.

**Fakta biologi yang dipakai (terverifikasi lewat pencarian web 27 Nov
2026):** stigmergi diciptakan Pierre-Paul Grassé (1959) justru untuk
menjelaskan pembangunan sarang rayap — deposit lumpur berferomon menarik
deposit berikutnya, tumpukan menjadi pilar, pilar menjadi lengkung, lengkung
menjadi terowongan dan ruangan, termasuk "royal cell, brood nurseries, food
stores, air circulation, communication and foraging tunnels". Arsitektur
sarang "tidak direncanakan di muka — semut mulai memperluas ruangan kapan
pun kebun atau larva butuh ruang" dan "sarang tidak pernah benar-benar
selesai — pekerja terus menggali ruangan baru, menutup bagian yang rusak,
ruangan sampah yang penuh ditinggalkan". Ratu rayap memancarkan gradien
feromon yang berfungsi sebagai cetakan bagi bangunan yang tumbuh di
sekelilingnya — persis peran kebijakan pemilik di anipay.

---

## PETA SARANG — pusat, terowongan, 9 ruangan

### Pusat (bukan salah satu dari 9 — jantung sarang)

| Elemen | Di anipay | Fungsi |
|---|---|---|
| **Ruang Ratu** | `AniPay.sol` — policy registry per agent (cap per pembayaran, cap harian, allowlist merchant, expiry, revoke) + pemilik | Ratu tidak ikut mencari makan. Ia menetapkan aturan (feromonnya = cetakan bagi semua penggalian). Paling dalam, paling terlindungi. Semua ruangan tunduk pada aturan ratu: tidak ada ruangan yang cap-nya melebihi cap maksimum ratu, tidak ada ruangan untuk merchant di luar allowlist. |

### Terowongan (bukan ruangan — jaringan penghubung)

| Elemen | Di anipay | Fungsi |
|---|---|---|
| **Terowongan** | **Jejak** (`Trail.sol`, ronde 1) — jejak pembayaran per pasangan (jenis-tugas → merchant) | Setiap pembayaran sukses menggali/memperkuat terowongan; terowongan yang tidak diperbarui menguap sendiri; pembayaran gagal/sengketa meruntuhkannya seketika. Terowongan menghubungkan semua ruangan. Agent baru menemukan merchant dengan mengikuti terowongan (`bestMerchant`), tanpa direktori. Median harga terakhir tercatat di terowongan → "harga wajar" muncul dari sejarah. |

### 9 ruangan (= 9 fitur, sesuai konfirmasi user)

| # | Ruangan sarang | Fitur | Fungsi di sarang | Posisi | Status |
|---|---|---|---|---|---|
| 1 | **Ruang Penyimpanan** (granary / food store) | Escrow agent-ke-agent + rilis milestone | Dana tugas dikunci di sini sampai hasil diserahkan — lumbung koloni. Escrow yang selesai adalah deposit galian terkuat (bukti kerja selesai, bukan cuma bayar). | Dalam, dijaga | Dibangun setelah core |
| 2 | **Ruang Penjaga** (gatekeeper) | Payee Registry — Confirmation of Payee | Semut penjaga di pintu masuk: cek "kamu bayar ke siapa" sebelum uang keluar. Peringatan kalau alamat tidak dikenal / nama tidak cocok. Fallback saat terowongan kosong (cold start). | Dekat pintu masuk | Dibangun setelah senjata |
| 3 | **Ruang Takhta** (audience chamber) | Antrean persetujuan manusia | Pembayaran besar/baru dibawa menghadap ratu: manusia approve/tolak 1 klik. Ratu juga bisa menggali manual (setujui ruangan lebih awal) atau menutup ruangan (seal). | Menempel Ruang Ratu | Dibangun setelah senjata |
| 4 | **Ruang Pengawas** (watchtower) | Analitik belanja + auto-pause | Penjaga di tempat tinggi: membaca semua event `Paid`, proyeksi burn rate, alarm saat anomali → auto-pause. Peta sarang hidup dirender di sini. | Tinggi, menghadap seluruh sarang | Dibangun setelah senjata |
| 5 | **Ruang Lumbung** (recurring granary) | Langganan / metered billing | Pasokan rutin koloni: langganan API dengan anggaran bulanan, bayar per panggilan otomatis dalam batas. Lumbung yang diisi ulang terjadwal. | Tengah | Dibangun setelah senjata |
| 6 | **Pintu Gerbang** (main entrance) | Gerbang x402 yang ditegakkan kebijakan | Pintu depan utama: merchant luar masuk lewat sini (HTTP 402), tapi kebijakan agent ditegakkan di gerbang — pembelian via x402 tetap tunduk pada cap/allowlist. | Permukaan, satu-satunya pintu | Dibangun setelah senjata |
| 7 | **Ruang Perbendaharaan Armada** (fleet treasury) | Budget pool multi-agent | Lumbung bersama satu tim/fleet agent — ruangan yang lebih besar untuk banyak koloni. **Belum digali**: di peta digambar garis putus-putus. | Rencana | ROADMAP (user 27 Nov ~21:37 WIB) |
| 8 | **Ruang Cetak Biru** (pattern room) | Paket kebijakan sekali klik | Cetak biru siap pakai milik ratu: preset kebijakan lengkap ("Peneliti hati-hati", "Pembeli data berat", "Kasir toko") — satu klik menerapkan satu paket. Pola galian yang sudah terbukti. | Menempel Ruang Ratu | Dibangun setelah senjata |
| 9 | **Ruang Galian** (digging front) | **SENJATA — "GALIAN"** (lihat bawah) | Ujung penggalian sarang: tempat ruangan baru digali dan ruangan mati diruntuhkan. Mekanisme pertumbuhan sarang itu sendiri. | Selalu di tepi, bergerak | **SENJATA — dibangun PERTAMA setelah core** |

**Catatan posisi:** seperti sarang asli, ruangan tidak digali dalam urutan
tetap — urutan di atas adalah urutan yang diharapkan di demo, digerakkan
oleh pemakaian. Di dunia nyata, urutan kemunculan ruangan ditentukan oleh
aturan gali (di bawah), bukan oleh denah.

---

## CARA SARANG TUMBUH — dari tanah kosong ke labirin lengkap

### Tahap 0 — Tanah kosong (saat deploy)

Hanya ada **Ruang Ratu** (policy core) + satu pintu masuk. Tidak ada
merchant, tidak ada terowongan, tidak ada ruangan. Dashboard menampilkan
tanah kosong dengan satu ruangan. Ini keadaan yang jujur: sistem belum
tahu apa-apa, belum percaya siapa pun.

### Tahap 1 — Jejak pertama (terowongan pertama)

Pembayaran sukses pertama (mis. Slamet bayar DataHub 0,50 tUSD8 untuk
"price-data") meletakkan segumpal tanah pertama: terowongan
`("price-data" → DataHub)` terbentuk dengan kekuatan awal. Seperti rayap:
deposit pertama menarik deposit berikutnya — pembayaran kedua, ketiga,
memperkuat terowongan yang sama.

### Tahap 2 — Pembibitan (nursery)

Jenis tugas BARU atau agent BARU selalu lahir di pembibitan: **cap kecil
(0,10 tUSD8/pembayaran, 1 tUSD8/hari), allowlist saja, merchant harus
sudah disetujui manusia**. Tidak ada kepercayaan gratis — semua pendatang
baru mulai dari sini. Pembibitan adalah keadaan default yang aman
(least-privilege), bukan hukuman.

### Tahap 3 — Gali (terowongan menjadi ruangan)

Ketika kekuatan terowongan melewati **ambang gali**, sarang menggali
ruangan untuk jenis tugas itu — **zona kepercayaan** dengan cap sendiri,
merchant pilihan sendiri, dan median harga sendiri:

- **Ambang gali (demo):** 5 poin gali — pembayaran sukses = +1 poin,
  escrow yang selesai = +3 poin (bukti kerja selesai lebih berat
  daripada sekadar bayar).
- **Efek nyata (bukan visual):** sebelum digali, jenis tugas itu
  terkunci di cap pembibitan (0,10). Setelah digali, cap-nya naik sampai
  maksimum ratu (1 tUSD8/pembayaran, 5 tUSD8/hari). **Pertumbuhan sarang
  secara harfiah memperluas apa yang boleh dibelanjakan agent.**
- Yang menggali bukan manusia — contract yang menggali, dipicu oleh
  pemakaian. Ratu hanya menetapkan ambangnya di awal.

### Tahap 4 — Runtuh (ruangan mati)

Ketika terowongan menguap di bawah ambang runtuh (tidak ada pembayaran
dalam jangka waktu tertentu), ruangan **runtuh**: dana yang terkunci di
dalamnya disapu kembali ke perbendaharaan (treasury), state-nya
diarsipkan ke event. Seperti sarang asli: ruangan sampah yang penuh
ditinggalkan, bagian yang rusak ditutup. **Siapa pun boleh memicu
runtuhnya** (permissionless — seperti semut mana pun boleh menutup
terowongan mati). Kepercayaan yang tidak diperbarui tidak bisa hidup
dari sejarah lama.

### Tahap 5 — Tidak pernah selesai

Sarang tidak pernah "jadi". Pekerja terus menggali, memperkuat, memindah,
menutup. Peta sarang di dashboard selalu menunjukkan bentuk sarang SAAT
INI — tumbuh dari pemakaian, bukan dari denah yang ditulis di awal.
**Peta bukan hiasan: peta adalah state on-chain yang dirender.**

### Parameter ratu (satu-satunya yang ditetapkan manusia)

Pemilik menetapkan sekali di deploy (dan bisa mengubahnya): ambang gali,
poin gali per escrow selesai, waktu runtuh, cap pembibitan, cap maksimum
ruangan. Selain itu, sarang memutuskan sendiri ruangan mana yang ada.
Ratu menetapkan gradien; sarang tumbuh di sekelilingnya.

---

## SENJATA — RUANGAN KE-9: "GALIAN" (sarang menggali dirinya sendiri)

### Apa itu (satu kalimat)

**Sistem pembayaran yang arsitekturnya menggali dirinya sendiri dari
pemakaiannya** — ruangan (zona kepercayaan dengan cap, merchant pilihan,
dan median harga sendiri) digali otomatis ketika terowongan pembayaran
melewati ambang, dan runtuh otomatis ketika terowongan menguap; tidak ada
denah di muka, struktur sarang adalah sejarah pemakaiannya sendiri.

**KEPUTUSAN USER 27 Nov ~22:20 WIB: senjata = GABUNGAN Galian +
Jejak Teruji (ChatGPT) sebagai fitur ke-9, fitur UTAMA anipay.**
Artinya: kekuatan terowongan yang memicu gali BUKAN dihitung dari jumlah
bayar mentah, melainkan dari Jejak Teruji — jejak menguat hanya kalau
output merchant TERBUKTI dipakai pekerjaan berikutnya (OutputReceipt +
ConsumptionAttestation, EIP-712, nonce anti-replay, identitas consumer
terikat job yang sah). Escrow selesai tetap +3 (bukti kerja selesai).
Diversitas payer tetap jadi mitigasi wash trading. Trail.sol + Nest.sol
dibangun sebagai SATU senjata (bukan dua fitur terpisah).

### Mekanisme (5 aturan on-chain, semua berefek nyata)

1. **Aturan tanah kosong:** saat deploy hanya ada Ruang Ratu. Semua jenis
   tugas mulai dari nol kepercayaan.
2. **Aturan pembibitan:** tugas/agent baru = cap 0,10/pembayaran,
   1/hari, allowlist saja. Kelulusan otomatis lewat aturan gali —
   tanpa manusia.
3. **Aturan gali:** `Trail.strength[taskType]` mencapai ambang (5 poin;
   pembayaran +1, escrow selesai +3) → contract menggali ruangan:
   `Chamber{taskType, preferredMerchant, cap, dailyCap, priceMedian,
   state=Dug}`. Cap jenis tugas itu naik dari 0,10 ke maksimum ratu.
4. **Aturan runtuh:** kekuatan terowongan menguap (paruh tiap N hari,
   dihitung malas dari `block.timestamp`) di bawah ambang → ruangan
   runtuh (`state=Collapsed`), dana disapu ke treasury. Siapa pun boleh
   memanggilnya.
5. **Aturan ratu:** parameter global (ambang, waktu runtuh, cap
   pembibitan, cap maksimum) hanya bisa diubah pemilik; ratu juga bisa
   menggali manual / menutup manual (itu Ruang Takhta, fitur 3).

### Kontrak + build (perkiraan)

- **`Trail.sol`** (dari ronde 1, ~150–250 baris): jejak + `depositTrail`
  + `slashTrail` + `bestMerchant` + `trailPrice`.
- **`Nest.sol`** (baru, ~200–300 baris): state machine ruangan
  (`Nursery → Dug → Collapsed`), aturan gali/runtuh, parameter ratu,
  sapu dana saat runtuh. Membaca kekuatan dari `Trail.sol`; dipanggil
  otomatis dari flow pembayaran `AniPay` (pembayaran sukses = deposit
  jejak + cek gali). Shanghai-safe, tanpa transient storage.
- **Peta sarang (dashboard):** render ruangan dari state on-chain —
  muncul, membesar (ukuran ∝ kekuatan), mengecil, runtuh — live.
  Ini bagian dari Ruang Pengawas (fitur 4) tapi wajahnya senjata.
- **Effort total senjata: 3–4 hari setelah core stabil** (Jejak ~2 hari +
  Galian ~1–2 hari di atasnya). Dibangun PERTAMA di antara fitur.

### Kenapa ini baru (penilaian jujur)

**Yang sudah ada (harus diakui):**
- Stigmergi itu sendiri lahir dari pembangunan sarang (Grassé 1959) —
  ilmu lama, bukan penemuan kami.
- **TERMES (Harvard, Science 2014):** robot membangun struktur fisik
  (menara, kastil dari bata busa) lewat stigmergi — tanpa pengawas,
  tanpa cetak biru. Tapi itu **robot + bata fisik**, bukan uang,
  bukan pembayaran, bukan contract.
- **Paper "Ledger-State Stigmergy":** ledger sebagai medium stigmergi —
  tapi paper itu sendiri bilang **belum ada framework/produk
  application-layer**.
- **Anthills (Mar 2026):** papan feromon buat orkestrasi tugas agent —
  **tanpa uang, tanpa settlement**.
- **Factory pattern / lazy deployment:** pola contract yang dikenal —
  chamber dibuat saat dibutuhkan, bukan saat deploy.
- **Dynamic cap / risk tier:** penyesuaian angka batas dari riwayat —
  sudah jadi pilar bernama di literatur infra pembayaran agent
  (PayPerimeter, AgentBadge/Arc, sra-riskgate, paten IBM 2018).
- **Emergent functionality di crypto:** DeFi muncul dari komposabilitas
  — tapi itu kemunculan di level **ekosistem**, bukan arsitektur satu
  sistem yang tumbuh dari pemakaiannya sendiri.

**Yang belum ada:**
- **TIDAK ADA sistem pembayaran yang arsitekturnya emergen.** Semua
  sistem pembayaran yang ada — dari checkout kit sampai PayPerimeter —
  mengapalkan **skema tetap yang dirancang di muka**: tabel, kolom,
  peran, batas. anipay mengapalkan **satu ruangan + aturan gali**, dan
  skemanya (ruangan mana yang ada, dengan cap dan merchant apa)
  digali oleh pemakaiannya sendiri.
- Dynamic cap mengubah ANGKA; Galian mengubah ARSITEKTUR — ruangan
  (zona kepercayaan dengan cap + merchant pilihan + median harga
  sendiri) muncul dan hilang. Bedanya struktural, bukan kuantitatif.
- TERMES membangun benda fisik dari bata; Galian membangun **struktur
  izin** dari pembayaran yang sudah settle. Transplantasi first-in-kind
  yang sama strukturnya dengan klaim Jejak — bedanya, yang
  ditransplantasikan kali ini bukan jejaknya, melainkan **proses
  pembangunannya**.

**Kelemahan jujur + jawaban:**
1. **"Itu kan factory pattern + peta yang cantik."** Jawaban: factory
   adalah alat, bukan klaim. Klaimnya: struktur sistem bukan dirancang
   di muka — struktur adalah fosil pemakaiannya. Dan efeknya nyata
   (cap berubah, dana tersapu, ruangan aktif/nonaktif), bukan visual
   saja. Demo yang membuktikan (adegan 4–5 di bawah), bukan sekadar
   klaim.
2. **Wash trading** (merchant membayar dirinya sendiri untuk menggali
   ruangan): mitigasi sama dengan Jejak — kekuatan dihitung dari
   **payer yang berbeda** (diversitas payer), bukan jumlah mentah;
   mainnet (roadmap): merchant harus **stake** untuk masuk jejak.
   Tulis jujur di README.
3. **Runtuh itu lambat di testnet** (penguapan butuh hari): demo
   menunjukkan runtuh lewat **fork lokal dengan time-warp** —
   mekanismenya identik, waktunya dipercepat. Tulis jujur di demo.
4. **Cold start:** jenis tugas baru = tanah kosong → fallback ke
   allowlist (fitur 2). Bukan blocker.

### Kenapa kandidat lain kalah (di dalam framing sarang)

| Kandidat | Vonis |
|---|---|
| **Pembibitan saja** (agent lahir, masa percobaan, lulus, mati — lifecycle on-chain) | **Kalah — jadi TAHAP Galian, bukan senjata sendiri.** Scoped session key sudah disebut eksplisit di kriteria juri; trust ladder sudah ada (MeshLedger, Agent Labor); dynamic cap sudah ada. Pembibitan adalah tahap 2 dari mekanisme Galian — membangunnya terpisah berarti menduplikasi senjata. |
| **Suksesi ratu** (ratu mati → sarang memilih ratu baru lewat vote agent) | **Kalah.** Social recovery sudah ada (Argent, Safe guardians); ini kasus tepi (pemilik hilang), bukan senjata; demo-nya lemah (harus mensimulasikan kematian pemilik). Simpan sebagai catatan roadmap. |
| **Ruang sampah / karantina** (merchant buruk diisolasi) | **Kalah — sudah jadi bagian Galian.** Itu aturan runtuh + slash jejak. Bukan ruangan sendiri. |
| **Kebun jamur** (sarang menanam makanannya sendiri — menumbuhkan merchant baru) | **Kalah — terlalu samar untuk 2–3 hari.** Tidak ada mekanisme konkret yang bisa ditulis sebagai contract. Simpan sebagai ide roadmap. |
| **Penerbangan ratu muda** (sarang bereproduksi — daughter nest mewarisi jejak induk) | **Kalah buat deadline ini — terlalu besar.** Deploy + danai sarang kedua + warisi jejak = di luar 3–4 hari. Ide paling menarik kedua; masuk roadmap mainnet. |
| **Jejak saja (ronde 1)** | **Bukan kalah — NAIK TINGKAT.** Jejak adalah terowongan; Galian adalah proses yang menggali terowongan DAN ruangan. Senjata ronde 2 menelan senjata ronde 1 sebagai komponennya. |

### Demo (adegan sarang tumbuh, 60–90 detik)

1. **Tanah kosong:** dashboard menampilkan tanah kosong — hanya Ruang
   Ratu. "Belum ada apa-apa. Belum percaya siapa pun."
2. **Jejak pertama:** Slamet bayar DataHub 0,50 → terowongan pertama
   muncul di peta.
3. **Pembibitan:** jenis tugas baru ("weather-data") lahir di pembibitan
   — cap 0,10, terbatas. "Pendatang baru mulai dari sini."
4. **Gali:** 5 pembayaran ke DataHub → ambang terlampaui → **ruangan
   muncul di peta** untuk "price-data": cap naik ke 1,00, merchant
   pilihan = DataHub, median harga tampil. "Sarang menggali ruangan
   karena terowongannya ramai."
5. **Runtuh:** time-warp di fork (tidak ada pembayaran ke
   "weather-data") → jejak menguap → ruangan pembibitan runtuh, dana
   tersapu ke treasury. "Yang tidak dipakai, runtuh sendiri."
6. **Peta hidup:** peta akhir menunjukkan bentuk sarang yang tumbuh
   dari pemakaian — bukan dari denah.

### Kriteria juri yang ditembak

- **Inovasi 20 (terbesar):** sistem pembayaran pertama yang
  arsitekturnya emergen + "creative agentic mechanics" yang disebut
  eksplisit di rules.
- **Utilitas 15:** zona kepercayaan memecahkan discovery + izin buat
  semua agent yang belanja.
- **Teknis 15:** primitif on-chain baru (`Nest.sol`) di atas tooling
  native QDay.
- **Keamanan 15:** pembibitan = least-privilege sebagai default;
  runtuh = pencabutan otomatis atas kepercayaan yang tak dipakai.
- **UX 15 + Demo 10:** peta sarang adalah demo paling visual di
  challenge — juri MELIHAT sarang tumbuh.
- **Ekosistem 8:** `Nest.sol` reusable buat builder lain (primitif
  arsitektur emergen).

**Pitch satu baris (buat juri):**

> "Sarang ini menggali dirinya sendiri — dari tanah kosong, setiap
> pembayaran menggali terowongan, dan terowongan yang ramai menjadi
> ruangan. Tidak ada cetak biru; strukturnya adalah sejarah
> pemakaiannya sendiri."

---

## URUTAN BUILD BARU (sarang jadi pusat)

1. **Core** (sedang jalan): AniPay.sol (Ruang Ratu) + relayer + dashboard
   + demo DataHub.
2. **SENJATA — Galian** (3–4 hari, begitu core stabil): `Trail.sol` +
   `Nest.sol` + peta sarang + script `follow-trail`. **Dibangun PERTAMA
   di antara fitur.** Bekerja dengan pembayaran polos; escrow (ruangan
   1) membuat sinyal galinya lebih kuat saat sudah dibangun.
3. **Pendukung, sesuai urutan user (6,1,2,3,4,5,8):** 6 x402+kebijakan
   (Pintu Gerbang), 1 escrow (Ruang Penyimpanan — pemasok galian
   utama), 2 payee registry (Ruang Penjaga — fallback cold start),
   3 antrean persetujuan (Ruang Takhta — override ratu),
   4 analitik (Ruang Pengawas — peta sarang tinggal di sini),
   5 langganan (Ruang Lumbung), 8 paket kebijakan (Ruang Cetak Biru).
   Kalau waktu mepet, potong dari ujung (8 dulu, lalu 5) — senjata
   dan inti tidak boleh dipotong.
4. **Roadmap:** 7 budget pool (Ruang Perbendaharaan Armada — garis
   putus-putus di peta, belum digali).
5. **Tidak dibangun:** fiat dalam bentuk apa pun (dibatalkan user).

## Yang harus disampaikan ke agent build (setelah user setuju)

- Bangun `Trail.sol` + `Nest.sol` begitu core stabil, SEBELUM fitur
  6/1/2/3/4/5/8. Jejak = terowongan, Galian = aturan gali/runtuh.
- Demo diperpanjang satu babak: **babak sarang tumbuh** (adegan 1–6
  di atas), setelah demo DataHub utama. Runtuh didemo di fork lokal
  dengan time-warp (tulis jujur).
- README + submisi: senjata dijelaskan duluan (pitch satu baris di
  atas), dengan bagian "Prior art & kejujuran" yang mengakui Grassé +
  TERMES + Ledger-State Stigmergy paper + Anthills + dynamic cap —
  dan menjelaskan bedanya (arsitektur emergen di lapisan pembayaran,
  bukan orkestrasi/routing/teori/angka).
- Kelemahan wash trading + cold start + runtuh-lambat ditulis jujur di
  README beserta mitigasinya.
- Peta sarang: garis putus-putus untuk ruangan 7 (roadmap); label jelas
  mana yang sudah digali dan mana yang belum. Keterangan/penjelasan peta
  ditaruh DI BAWAH grid zona, bukan di atas (user 27 Nov ~22:08 WIB,
  mockup disetujui "syukurlah rapii").

---

## Sumber (pencarian web 27 Nov 2026)

- Grassé 1959 / Wikipedia "Stigmergy": stigmergi lahir dari pembangunan
  sarang rayap; deposit lumpur berferomon → pilar → lengkung → terowongan
  + ruangan (royal cell, brood nurseries, food stores, air circulation,
  foraging tunnels); ratu memancarkan gradien feromon sebagai cetakan.
- Harvard TERMES (Science 2014, Nagpal/Werfel/Petersen): robot membangun
  struktur fisik lewat stigmergi, tanpa pengawas/cetak biru.
- Paper "Ledger-State Stigmergy" (Paredes García): ledger sebagai medium
  stigmergi; belum ada produk application-layer.
- Anthills (PyPI, Mar 2026): papan feromon buat orkestrasi tugas agent —
  tanpa pembayaran.
- Struktur sarang semut (pestsguide, peskylittlecritters, bbpest,
  organizertone): queen chamber terdalam/terlindungi; nursery; granary;
  fungus garden; waste midden terisolasi; arsitektur tidak direncanakan
  di muka; sarang tidak pernah selesai; ratu menggali ruangan awal lalu
  pekerja mengambil alih.
- WEAPON.md (ronde 1), FEATURES.md, DESIGN.md, PRE-BUILD.md (lokal,
  ~/workspace/aevum-hackathon/).
