; ============================================================================
;  OpenMacro XTernal
;  SPDX-License-Identifier: AGPL-3.0-only
;  SPDX-FileCopyrightText: (c) 2026 OpenMacro XTernal (@anorexc)
;
;  Copyright (c) 2026 (@anorexc).
;  Licensed under the GNU Affero General Public License, version 3.0 ONLY.
;  Full terms: see the LICENSE file in the project root, or
;  https://www.gnu.org/licenses/agpl-3.0.txt
; ============================================================================

# Panduan Arsitektur: Hunt Global, Rod Kustom, Auto-Merge Upstream & Terminus Collector

Dokumen ini mendefinisikan struktur terbaru OpenMacro XTernal agar modifikasi hunt, rod khusus, serta pengumpulan data Terminus Challenge tetap terisolasi, rapi, dan aman saat ada pembaruan dari repositori original OpenMacro XTernal.

---

## 1. Struktur Direktori Modular (Core vs Custom)

| Path | Peran | Status Upstream |
| :--- | :--- | :--- |
| `Main.ahk`, `shared\Fish.ahk`, `shared\Memory.ahk`, `shared\Constants.ahk`, `shared\Hotkeys.ahk`, `shared\Update.ahk`, `ui\Gui.ahk` | Inti aplikasi & *minimal delegation hooks* | File upstream yang dimodifikasi minimal dan ikut **3-way merge** saat update |
| `custom\HuntGimmicks.ahk` | Katalog 25 Wave Terminus Gauntlet, deteksi hazard global, zona mematikan (Skolopendra/Tsunami), micro-dodge, dan reset wave beruntun | Khusus kustom (`custom\` overlay) |
| `custom\CustomRods.ahk` | Matcher & controller rod kustom (`HalibutController`, `DuskwireController`, `FallenController`, `OppressorController`) + daftar nama rod tambahan | Khusus kustom (`custom\` overlay) |
| `custom\Inspector.ahk` | Terminus Hunt Research Collector (telemetry CSV 50 ms, diff struktural GUI, anomali fisika, `F6` snapshot, `F7` toggle) | Sementara untuk riset Terminus |
| `custom\upstream_base\` | Salinan asli file stock OpenMacro XTernal sesuai `base_version` pada manifest sebagai basis 3-way merge | Dikelola otomatis oleh merge script |
| `custom\mod_manifest.json` | Daftar `base_version`, `custom_dirs`, `custom_files`, folder/file runtime yang dilindungi, dan daftar file upstream yang dimodifikasi | Manifest sinkronisasi |
| `custom\ApplyUpdateMerge.ps1` | Engine 3-way merge (`git merge-file`) + validasi sintaks `AutoHotkey64.exe /validate` | Otomatis dipanggil oleh updater |
| `custom\SyncUpstream.ps1` | CLI manual (`-Check`, `-DryRun`, `-Apply`) untuk mengecek atau menguji sinkronisasi rilis original | CLI manual |
| `captures\session_<ts>\` | Hasil rekaman telemetry CSV, GUI snapshot, dan ringkasan per wave (bersifat lokal/runtime) | Dilindungi agar tidak terhapus saat update |
| `settings\offsets.json`, `debug_reel_dump.txt` | Konfigurasi offset memori lokal & snapshot manual `F6` terakhir | Dilindungi agar tidak terhapus saat update |

---

## 2. Mekanisme Update Aman dari Repositori Original (3-Way Auto-Merge)

Agar modifikasi lokal tidak hilang atau tertimpa ketika OpenMacro XTernal merilis versi baru, sistem bekerja di dua lapis:

### A. Integrasi Otomatis di Updater Bawaan (`shared\Update.ahk` & `Main.ahk`)
1. Ketika XTernal mengunduh rilis baru di `_FinishUpdateInstall`, macro mengekstrak paket rilis ke folder staging sementara lalu memanggil `ApplyCustomModsToStage` (`custom\ApplyUpdateMerge.ps1`).
2. Script tersebut menyalin overlay `custom\` (kecuali `upstream_base`, `merge_conflicts`, `backups`) ke staging rilis baru, lalu menjalankan **3-way merge** (`local-mod` vs `base` di `custom\upstream_base\` vs `upstream` rilis baru) pada seluruh file upstream di `mod_manifest.json`.
3. Jika ada **konflik** (`$LASTEXITCODE > 0`), update **dibatalkan sebelum menyentuh instalasi aktif**. File berpenanda konflik disimpan ke `custom\merge_conflicts\<VersiTarget>\`, laporan ditulis ke `custom\last_merge_report.txt`, dan startup `auto_update` selanjutnya otomatis dijeda (`HasUpdateMergeConflict`) sambil memunculkan `TrayTip`.
4. Jika merge bersih, staging langsung divalidasi dengan `AutoHotkey64.exe /ErrorStdOut /validate Main.ahk`. Setelah lolos, `custom\upstream_base\` dan `base_version` di `custom\mod_manifest.json` ikut diperbarui ke versi rilis baru.
5. Perintah `robocopy /MIR` di helper update (`CreateUpdateHelper`) memakai pengecualian `/XD "captures" "settings" "backups" /XF "debug_reel_dump.txt"` sehingga hasil rekaman hunt maupun `settings\offsets.json` tidak pernah ikut tertimpa saat backup, install, ataupun rollback.

### B. Sinkronisasi / Uji Manual via PowerShell (`custom\SyncUpstream.ps1`)
Jalankan dari folder root makro:
- Cek versi lokal vs server resmi OpenMacro tanpa mengubah file apa pun:
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File "custom\SyncUpstream.ps1" -Check
  ```
- Simulasi penuh unduhan + 3-way merge + validasi AHK tanpa menyentuh instalasi aktif (`-DryRun`):
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File "custom\SyncUpstream.ps1" -DryRun
  ```
- Terapkan rilis terbaru (membuat backup otomatis ke `custom\backups\backup_<timestamp>\` terlebih dahulu):
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File "custom\SyncUpstream.ps1" -Apply
  ```
  (Tambahkan `-ZipPath <path>` jika ingin menguji atau menerapkan dari file zip lokal.)

---

## 3. Aturan Global Hunt & Terminus Gauntlet (`custom\HuntGimmicks.ahk`)

Seluruh mekanisme pertahanan, pelacakan ikan, dan penghindaran serangan diimplementasikan secara terpusat di `custom\HuntGimmicks.ahk` dan didelegasikan oleh `FishingController` maupun `PinionController` di `shared\Fish.ahk`.

### Prinsip Utama:
1. **Universal Minigame Target (`PlayerGui > reel > bar`):**
   Baik laut bebas, pulau, event boss, maupun Terminus Gauntlet memakai hirarki `reel > bar` yang sama.
2. **Deteksi Serangan Dinamis (`GetActiveHuntHazards`):**
   Seluruh proyektil dan bahaya (bom Wyvern, gelembung/trident Poseidon, SunRay/Lyre Helios, ZeusOrb/listrik Kerauno Wyrm, pedang/panah Lamprey, whirlpool/mist Styx Angler, serta zone `darkreel` Skolopendra) dipindai dalam sekali lintasan (*single-pass*) pada `ctx.bar` & `reelGui` lalu dinormalisasi ke koordinat bar (`0.0..1.0`) lewat `toBarX` dan `toBarW`, sambil memfilter elemen UI/musik/aksesoris rod kustom (`IsRodAccessoryUiName`) agar tidak pernah salah terbaca sebagai hazard.
3. **Multi-Hazard Evasion & Zero Abandonment (`ResolveHuntSafeTarget`):**
   - **Priority 0 (Persistent Lethal Zone Lock):** Saat zona separuh arena mematikan aktif (`warnleft`/`warnright` pada Skolopendra atau Tsunami), bar dikunci ketat di separuh sisi aman tanpa memantul ke perbatasan bahaya.
   - **Priority 1 (Tier 1 -> Tier 2 -> Tier 3):** Prioritas tertinggi menghindar sambil menjaga ikan tetap di dalam `playerbar` (`leftKeepsFish` / `rightKeepsFish`). Untuk hazard merusak (*non-whirlpool/scorch*), bar menghindar darurat; bila dikepung atau non-lethal, bar tetap menempel ke ikan agar progress tidak terkuras habis.
   - **Pinion's Aria Safety (`HasActiveLethalZoneHazard`):** Selama zona mematikan aktif, `PinionController` menahan target agar tidak mengejar not ke sisi zona berbahaya.
4. **Pemulihan Fling & Input-Lock (`shared\Fish.ahk`):**
   Untuk bos yang membanting bar ke dinding kiri/kanan lalu mengunci input sementara (Kraken, Ancient Kraken, Elder Mossjaw, Bloop Fish, Ancestral Abaia), `FishingController.Update()` memicu `Release(true)` / `Hold(true)` berbasis jarak dinding `0.025` dan re-pulse periodik setiap `WALL_ESCAPE_REPULSE_MS := 120` ms ketika bar terdeteksi terimobilisasi (`Abs(playerbarVelocity) < 0.0002` saat `Abs(error) > 0.025`). Ini memaksa Roblox mendeteksi *rising-edge input* seketika lock berakhir.
5. **Katalog 25 Wave & Reset Beruntun (`GetTerminusHuntCatalog`, `TryHandleTerminusWaveReset`):**
   - **Wave 1-18:** Frostwyrm, Livyatan, Scylla, Plesiosaur, Colossal Ethereal Dragon, Ancient Goldwraith, Bloop Fish, Wyvern, Ancestral Pliosaur, Elder Mossjaw, Awakened Omnithal, Profane Leviathan, Colossus Reef Titan, Ancient Kraken, Skeletal Leviathan, Ancestral Abaia, Veiled Charybdis, Photic Terrosunder.
   - **Wave 19-25 (Olympus):** Tidecrasher Archon (Poseidon), Helios Sunray (Apollo), Kerauno Wyrm (Zeus), Legionnaire Lamprey (Ares), Styx Angler (Hades), Skolopendra (Tartarus), Olympian Devil (Apex Summit).
   - Saat progress turun ke `< 60%` tanpa menutup `reelGui`, `TryHandleTerminusWaveReset` langsung menambah `fishCaughtCount`, mereset state controller, memicu `NotifyHuntCaptureWaveReset`, dan menampilkan `TrayTip` wave aktif.

---

## 4. Arsitektur Rod & Panduan 4 Langkah Rod Kustom (`custom\CustomRods.ahk`)

Rod bawaan repositori original (`BellonaController`, `PinionController`, `RequiemController`, `TranquilityController`, `LullabyController`, `StellarwaveController`, dan base `FishingController`) tetap utuh di `shared\Fish.ahk`. Seluruh rod tambahan ditempatkan terisolasi di `custom\CustomRods.ahk`:

1. **Langkah 1 - Daftarkan Nama Rod:** Tambahkan nama rod & variannya di `GetCustomKnownRodNames()` di `custom\CustomRods.ahk` (`GetKnownRodNames()` di `shared\Memory.ahk` menggabungkan serta mendeduplikasi daftar tersebut otomatis).
2. **Langkah 2 - Buat Fungsi Matcher:** Tambahkan `Is<NamaRod>RodText(text)` di `custom\CustomRods.ahk` menggunakan `NormalizeRodDisplayText(text)`.
3. **Langkah 3 - Buat Subclass Controller:** Definisikan `class <NamaRod>Controller extends FishingController` di `custom\CustomRods.ahk`:
   - `HalibutController`: mengejar mark `(!)` hanya jika jarak ke ikan muat secara simultan di dalam bar (`dist <= halfWidth * 1.70`) dan arena bebas dari hazard aktif.
   - `DuskwireController`: sprint akselerasi penuh + *velocity feedforward* untuk bar sangat sempit (`~0.12`).
   - `FallenController`: counter-braking & *instant direction reversal* untuk inersia berat Fallen Rod.
   - `OppressorController`: logika sprint statis & timing parry 1 dan 2 tanpa *false-trigger* `ParryText`.
4. **Langkah 4 - Daftarkan Factory Hook:** Return instance baru di `CreateCustomRodController(rodText)` pada `custom\CustomRods.ahk`.

Deteksi rod runtime di `shared\Memory.ahk` (`GetHotbarRodName`) memprioritaskan `Character > Tool` yang sedang dipegang serta slot 1 hotbar (mengabaikan item utilitas/ikan lewat `IsKnownNonRodTool`), lalu `RefreshActiveRodController()` di `shared\Fish.ahk` menyinkronkan pergantian rod secara cepat (500 ms) dan `DetectActiveMinigamePhase()` mengunci minigame spesial hanya untuk rod terdaftar. Dengan demikian, rod yang belum terdaftar (seperti `Noiseform`) selalu jatuh ke setelan default `FishingController()` yang hanya melacak ikan secara bersih tanpa terseret ke minigame rod lain di hotbar.

---

## 5. Manual Cast (`STANDBY` / `F5`) & Keamanan Input (`LButton` Safety)

- Tekan **F5** kapan saja untuk beralih antara mode **AUTO CAST** dan **MINIGAME ONLY (`STANDBY`)**.
- Dalam mode **STANDBY**, kamu melempar pancing secara manual. Selama fase menunggu atau reel muncul, `EnforceInputSafety()` dan `ReleaseAllFishingMouse(true)` terus menyinkronkan kondisi fisik dan logis tombol mouse (`GetKeyState("LButton") && !GetKeyState("LButton", "P")`) sehingga klik tidak pernah nyangkut saat casting manual maupun saat berganti mode di tengah minigame.

---

## 6. Terminus Hunt Research Collector (`custom\Inspector.ahk`, Sementara)

Modul ini menggantikan `shared\Inspector.ahk` lama untuk mengumpulkan telemetry beresolusi tinggi selama kamu menjalankan **Terminus Challenge** agar setiap gimmick hunt (termasuk yang baru/belum terpetakan sempurna) dapat dianalisis tuntas dari data real in-game.

### Kontrol & Lokasi Output
- **F6 (Manual Snapshot):** Mengambil dump `PlayerGui` & karakter secara paksa kapan saja (selalu aktif meski auto-capture dimatikan), menyimpan ke `debug_reel_dump.txt` sekaligus menambahkan ke sesi `captures\` dan mem-flush buffer ke disk.
- **F7 (Capture Toggle ON/OFF):** Mengaktifkan atau menonaktifkan perekaman otomatis 50 ms & snapshot struktural secara instan di tengah sesi (jika dimatikan, buffer RAM langsung diflush ke disk).
- **Lokasi Output:** `captures\session_<yyyyMMdd_HHmmss>\`
  - `telemetry.csv`: rekaman tiap **50 ms** berisi `timestamp_ms, elapsed_ms, wave, hunt_name, layer, rod, phase, progress, danger_pct, fish_pos, bar_pos, bar_width, bar_vel, fish_vel, target_pos, error, hold_state, speed_label, hazard_count, hazard_summary`.
  - `gui_snapshots.txt`: snapshot hierarki GUI terfilter bebas noise dengan pembacaan `ScreenGui.Enabled`, `Rot`, `Val`, raw `Abs`, serta **`RelBar: (x, c, w)`** (koordinat elemen GUI relatif terhadap `reel > bar`, bahkan untuk elemen di luar `bar` atau saat `Vis: 0`). Disertai ringkasan 1-level objek non-Part pada `Character` saat wave start, anomali fisika, atau `F6`.
  - `summary.txt`: tabel ringkas per wave (jumlah baris, jumlah snapshot, rentang `barWidth`, rentang `progress`, `maxDanger`, daftar hazard yang terdeteksi, dan anomali).

### Pemicu Otomatis yang Direkam:
1. **Wave Start / Transition:** Saat `TryHandleTerminusWaveReset` masuk wave baru (`NotifyHuntCaptureWaveReset`).
2. **Perubahan Label Kecepatan:** Setiap 200 ms memantau perubahan teks `progressspeed` / `trueprogressspeed`.
3. **Structural GUI Diff + Trajectory Burst (`t=0, +250, +550, +900 ms`):** Memindai kemunculan/perubahan elemen UI di `reel`, `darkreel`, `Challenges`, maupun `ScreenGui` non-baseline yang `Enabled == 1`, dibatasi maksimal `< 3` kali per signature baru per wave agar disk tidak membengkak.
4. **Anomali Fisika & Kerusakan:**
   - Perubahan lebar `playerbar` (`>= 0.03`, misal debuff bar mengecil/membesar).
   - Penurunan progress mendadak (`<= -3.0%`).
   - Lonjakan kecepatan mendadak (`Abs(barVel) >= 0.10`, efek fling/banting bos).
   - Bar terimobilisasi / input-lock (`Abs(barVel) < 0.0002` saat `Abs(error) > 0.05` bertahan `>= 250 ms`).
5. **Hazard First-Seen (`CheckHazardAutoSnapshot`):** Snapshot otomatis pertama kali per nama kontainer hazard di tiap wave.

### Kinerja & Cara Mematikan / Membersihkan Setelah Riset Selesai
- Semua penulisan berada di buffer RAM dulu dan di-flush otomatis setiap **5 detik** (atau per **250 baris CSV** / **15 snapshot**), serta saat wave/fase berhenti (`StopMacroCycle`) dan saat keluar (`ReleaseInputsOnExit`), sehingga thread kontrol bar tetap ringan tanpa *micro-stutter*.
- **Menonaktifkan sementara tanpa edit kode:** Tekan **F7** di macro atau ubah `"hunt_telemetry_capture": 0` di konfigurasi pengguna.
- **Membersihkan permanen pasca-riset (opsional nanti):** Setelah seluruh data 25 wave Terminus selesai dianalisis dan diimplementasikan ke `custom\HuntGimmicks.ahk`, kamu cukup mengembalikan snapshot collector sederhana atau mematikan `hunt_telemetry_capture` ke `0` di `shared\Constants.ahk` tanpa mengubah logika inti `shared\Fish.ahk`.
