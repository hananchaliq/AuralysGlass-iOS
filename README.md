# Auralys Glass for iOS (YouTube Music • Ad-Free • iOS 27 Liquid Glass)

Aplikasi musik **100% Native iOS (Swift + SwiftUI)** yang terinspirasi dari pengalaman viral **Auralys**, dengan katalog & sinkronisasi akun langsung dari **YouTube Music**, pemutaran **bebas iklan (ad-free)**, **lirik karaoke real-time**, **mode offline**, dan antarmuka **iOS 27 Liquid Glass** lengkap dengan **Floating Liquid Glass Bottom Navbar**.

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
3. Buka tab **Actions** di repository GitHub kamu → klik workflow **Build Unsigned iOS IPA (Free macOS Cloud)** yang sedang berjalan (durasi ±4–6 menit).
4. Setelah statusnya hijau (**Success**), scroll ke bawah ke bagian **Artifacts** → klik **`AuralysGlass-iOS-IPA`** untuk mengunduh file **`AuralysGlass-unsigned.ipa`**!

---

## 📱 Cara Install File `.ipa` ke iPhone (100% Gratis)

Pilih salah satu metode sideload gratis berikut (tidak perlu Jailbreak & tidak perlu Apple Developer berbayar):

### Opsi 1: SideStore (Paling Direkomendasikan — Gratis & Auto-Refresh Tanpa PC)
1. Pasang **SideStore** sekali saja dari PC Windows ([sidestore.io](https://sidestore.io)).
2. Pindahkan file `AuralysGlass-unsigned.ipa` ke iPhone (via AirDrop / iCloud Drive / Kabel / Google Drive).
3. Buka aplikasi **SideStore** di iPhone → tab **My Apps** → tap ikon **`+`** → pilih `AuralysGlass-unsigned.ipa`.
4. Selesai! Aplikasi langsung terinstal di Home Screen iPhone kamu dan bisa di-refresh tiap 7 hari langsung lewat Wi-Fi tanpa laptop.

### Opsi 2: Sideloadly (Paling Cepat dari Windows)
1. Download **Sideloadly** gratis di Windows ([sideloadly.io](https://sideloadly.io)).
2. Colok iPhone ke PC via kabel USB.
3. Drag & drop `AuralysGlass-unsigned.ipa` ke Sideloadly → masukkan Apple ID kamu → klik **Start**.
4. Di iPhone, buka **Settings → General → VPN & Device Management** → pilih Apple ID kamu → klik **Trust**.

### Opsi 3: TrollStore (Permanen Tanpa Refresh 7 Hari)
- Jika versi iOS iPhone kamu mendukung TrollStore, cukup tap file `AuralysGlass-unsigned.ipa` → **Share → TrollStore** untuk instalasi permanen.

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
