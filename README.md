# Aurora Music for iOS `v1.5.0` (YouTube Music + Spotify Catalog • Ad-Free • Liquid Glass)

Aplikasi musik **100% Native iOS (Swift 5.9 + SwiftUI + Metal)** tanpa dependensi pihak ketiga, dengan katalog ganda **YouTube Music + Spotify**, pemutaran **bebas iklan (ad-free)**, **AURORA_SYNC_V2 lintas 3 OS**, **Listen Together Zero-Gap (Internet + LAN WebSocket)**, **Live Audio DSP**, **lirik multi-sumber**, **Live Photo 3D v2**, dan **WA iOS Liquid Glass Dock**.

---

## 🆕 Apa yang Baru di v1.5.0

- **`AURORA_SYNC_V2:` True Cross-OS Streak, Play History & Playlist Sync**:
  - Kompresi **Raw Deflate (RFC 1951)** + Base64 menyimpan 3–5× lebih banyak data (streak harian, hingga 60 riwayat putar di vault, 24 playlist kustom, dan tombstone penghapusan) sambil tetap mendukung decoding legacy `AURORA_SYNC_V1:`.
  - Formula streak identik 100% lintas **iOS, Android & Windows** (`0` saat putus/kosong, sinkron otomatis debounced ~4 detik pada startup, pemutaran lagu, dan perubahan playlist).
- **Custom Playlist Builder & Batch Download Offline Tanpa Batas**:
  - Tombol **"+ Buat Playlist"** langsung di Pustaka dengan **kolase sampul 4 album otomatis**, ubah nama, tambah lagu cepat, hapus lagu, atur urutan (`onMove`), hapus playlist, dan sheet **"Tambah ke Playlist"** dari lagu mana saja & Full Player.
  - Unduh seluruh playlist offline tanpa batas 25 lagu dengan indikator progres & tombol **Batal**.
- **Katalog Ganda Spotify + YouTube Music (`Semua` | `YT Music` | `Spotify`)**:
  - Cari langsung di katalog publik Spotify (tanpa API key, dengan fallback katalog publik aman saat terkena rate-limit) dan putar 1 ketuk bebas iklan lewat YouTube Music dengan cache `spotifyId -> ytVideoId`.
- **Cross-OS Listen Together Zero-Gap (Android ↔ iOS ↔ Windows)**:
  - **Mode Internet (`aurora.naan.my.id/api/listen`)**: buat ruang `AUR-XXXX` + tautan `aurora.naan.my.id/listen/AUR-XXXX` + deep link `aurora-sync://listen?room=AUR-XXXX`, kompensasi NTP clock offset, serta micro speed-nudge (`0.985x–1.015x`) tanpa jeda.
  - **Mode LAN WebSocket (`ws://<ip>:41729`)**: terhubung langsung ke host LAN Windows/Android lewat `URLSessionWebSocketTask`.
- **Bonus Polish v1.5.0**:
  - **In-App Update Banner Otomatis** (cek rilis 24 jam sekali ke `aurora.naan.my.id/api/releases`), **Swipe Gesture Cepat** di semua daftar lagu (geser kanan → Putar Berikutnya; geser kiri → Suka / Playlist), **Auto-Limit Cache Storage LRU** (`50 MB / 100 MB / 200 MB / Tanpa Batas`), **Live Photo 3D v2**, **Multi-Source Lyrics**, dan **Animated Streak & Greeting**.

---

## ✨ Fitur Utama

- **iOS 27 Liquid Glass UI & Floating Bottom Navbar**
  - Menggunakan **Apple native `.glassEffect()` + `GlassEffectContainer`** otomatis saat dikompilasi di Xcode 26+ (iOS 26/27), dengan fallback multi-layer Fresnel specular Liquid Glass untuk iOS 17–18.
  - **Floating Liquid Glass Pill TabBar** (`Home`, `Explore`, `Library`) + **Detached Circular Search Orb** + **Morphing Liquid Glass Mini-Player**.
- **Estetika Viral Auralys**
  - **Dynamic Ambient Mesh Background**: mengekstrak palet warna dominan sampul album secara real-time menggunakan `CoreImage` (`CIAreaAverage`).
  - **Karaoke Synced Lyrics**: lirik tersinkronisasi per baris secara real-time (LRCLIB + fallback YouTube Music), efek blur pada baris tidak aktif, dan **tap baris lirik untuk loncat ke detik tersebut**.
- **YouTube Music InnerTube + Sinkronisasi Akun Google**
  - Login aman lewat halaman resmi Google (`WKWebView`), sesi cookie disimpan lokal & terenkripsi di **iOS Keychain** (0 server pihak ketiga).
  - Sinkronisasi **Home Feed / Quick Picks**, **Liked Music (`VLLM`)**, **Playlists**, **Saved Albums**, serta tombol **Like/Unlike** 2 arah.
- **Pemutaran Native iOS Bebas Iklan & Offline**
  - Direct audio stream (`audio/mp4` AAC / HE-AAC & HLS fallback) — **tanpa iklan & tanpa YouTube Premium**.
  - Background playback, Lock Screen controls, Control Center, AirPlay, dan Dynamic Island waveform otomatis via `AVAudioSession` & `MPNowPlayingInfoCenter`.
  - **Offline Download Manager** untuk menyimpan lagu ke penyimpanan HP dan diputar tanpa internet.
- **100% Gratis (Rp 0)**
  - Tanpa API berbayar, tanpa server backend berbayar, tanpa akun Apple Developer berbayar (\$99/tahun).

---

## 📦 Cara Build File `.ipa` Gratis (Tanpa Punya Mac!)

Karena kompilasi `.ipa` iOS membutuhkan Xcode di macOS, project ini sudah dilengkapi workflow **GitHub Actions gratis (`macos-latest`)** di `.github/workflows/build-ipa.yml`:

1. Buat repository baru (**Public** agar 100% gratis unlimited) di [GitHub](https://github.com/new), misal beri nama `AuralysGlass-iOS`.
2. Push folder project ini ke GitHub:
   ```bash
   git remote add origin https://github.com/<USERNAME_KAMU>/AuralysGlass-iOS.git
   git branch -M main
   git push -u origin main
   ```
3. Buka tab **Actions** di repository GitHub kamu → klik workflow **Build Unsigned Aurora iOS IPA (Free macOS Cloud)** yang sedang berjalan (durasi ±4–6 menit).
4. Setelah statusnya hijau (**Success**), scroll ke bawah ke bagian **Artifacts** → klik **`Aurora-iOS-IPA`** untuk mengunduh file **`Aurora-unsigned.ipa`**!

---

## 📱 Cara Install File `.ipa` ke iPhone (100% Gratis)

Pilih salah satu metode sideload gratis berikut (tidak perlu Jailbreak & tidak perlu Apple Developer berbayar):

### Opsi 1: SideStore (Paling Direkomendasikan — Gratis & Auto-Refresh Tanpa PC)
1. Pasang **SideStore** sekali saja dari PC Windows ([sidestore.io](https://sidestore.io)).
2. Pindahkan file `Aurora-unsigned.ipa` ke iPhone (via AirDrop / iCloud Drive / Kabel / Google Drive).
3. Buka aplikasi **SideStore** di iPhone → tab **My Apps** → tap ikon **`+`** → pilih `Aurora-unsigned.ipa`.
4. Selesai! Aplikasi langsung terinstal di Home Screen iPhone kamu dan bisa di-refresh tiap 7 hari langsung lewat Wi-Fi tanpa laptop.

### Opsi 2: Sideloadly (Paling Cepat dari Windows)
1. Download **Sideloadly** gratis di Windows ([sideloadly.io](https://sideloadly.io)).
2. Colok iPhone ke PC via kabel USB.
3. Drag & drop `Aurora-unsigned.ipa` ke Sideloadly → masukkan Apple ID kamu → klik **Start**.
4. Di iPhone, buka **Settings → General → VPN & Device Management** → pilih Apple ID kamu → klik **Trust**.

### Opsi 3: TrollStore (Permanen Tanpa Refresh 7 Hari)
- Jika versi iOS iPhone kamu mendukung TrollStore, cukup tap file `Aurora-unsigned.ipa` → **Share → TrollStore** untuk instalasi permanen.

---

## 🏗️ Struktur Project

```text
AuralysGlass-iOS/
├── project.yml                             # Spesifikasi XcodeGen
├── .github/workflows/build-ipa.yml         # Auto-builder .ipa gratis di GitHub Actions macOS
├── scripts/verify_swift_project.py         # Script verifikasi integritas source & asset
├── AuralysGlass/
│   ├── Info.plist                          # Background Audio & konfigurasi iOS
│   ├── Resources/Assets.xcassets/          # AppIcon 1024x1024 Liquid Glass & Color Sets
│   ├── App/                                # Entry point & Root Tab Container
│   ├── DesignSystem/                       # LiquidGlassModifier, FloatingNavbar, AmbientMesh
│   ├── Core/
│   │   ├── Models/                         # Domain models
│   │   ├── Auth/                           # KeychainStore, SAPISIDHASH, GoogleLoginWebView
│   │   ├── YTMusic/                        # InnerTubeClient, Parser, Ad-Free StreamExtractor
│   │   ├── Audio/                          # AVPlayer Engine, Background Audio, Offline Manager
│   │   └── Lyrics/                         # LRCLIB + YT Music Synced LRC Parser
│   └── Features/                           # Home, Explore, Library, Search, FullPlayer, Settings
└── AuralysGlassTests/                      # Unit tests (XCTest)
```
