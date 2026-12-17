<div align="center">

<img src="Gemini_Generated_Image_nesw4mnesw4mnesw.png" alt="Rexon Home Icon" width="88" />

# Rexon Home

**Unified Android Control Center built with Flutter & Rust**

Daily Brief • Calendar & Email • Encrypted 2FA Vault • Hermes AI • Blogs • Server Care • Google Drive • Cloudflare R2 • Rust SFTP

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Rust](https://img.shields.io/badge/Rust-russh--sftp-DEA584?logo=rust&logoColor=black)](https://github.com/Eugeny/russh)
[![Platform](https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white)](https://developer.android.com)
[![License](https://img.shields.io/badge/Package-in.rexonspace.rexon__home-1B6EF3)](#)

</div>

---

## Overview

**Rexon Home** unifies personal productivity, homelab monitoring, AI assistance, encrypted 2FA authentication, cloud storage (Google Drive & Cloudflare R2), and native LAN/WAN SFTP transfers inside a **Samsung One UI–inspired** Android application with **System / Light / Dark** theme support and `GoogleSans` typography.

It consolidates multiple standalone services into five clean tabs:

| Tab | Module | What It Does |
| :--- | :--- | :--- |
| **Brief** | Daily Brief, Calendar, Email, 2FA & Hermes | Weather (`48h` hourly curve & UV), full **Calendar** (`Year / Month / Week / Day`), One UI **Email** client (`Gmail API v1`), encrypted **Rexon Authenticator** vault, and **Hermes AI** multimodal chat |
| **Blogs** | Editorial Feed | Cached article feed from `rexonspace.in/blogs` with topic filters, search, offline image cache, Markdown reader, and working internal backlinks |
| **Status** | Server Care | Live service availability, CPU/Memory/Disk/Power telemetry, high-temperature alerts, interactive CPU/RAM chart, and 5s outage grace handling |
| **Files** | Unified Storage Hub | Integrates **Rexon Cloud (Cloudflare R2)**, **Google Drive (API v3)**, and **Rust SFTP** with live in-app upload/download progress bars, transfer queue, and local `Download` storage |
| **Settings** | Config, Sync & Reset | Categorized One UI settings, System/Light/Dark switcher, Google profile photo sync, **1-minute** background sync, confirmation-guarded full app logout reset, and permissions |

---

## Screenshots

### Core Experience

<table>
  <tr>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-19-787_in.rexonspace.rexon_home.jpg" width="240" alt="Daily Brief Home Screen" /><br />
      <strong>Brief (Home)</strong><br />
      <sub>Greeting, weather card, KPIs & schedule</sub>
    </td>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-29-076_in.rexonspace.rexon_home.jpg" width="240" alt="Schedule Event Detail Sheet" /><br />
      <strong>Event Detail Sheet</strong><br />
      <sub>Calendar lifecycle pill, organizer & quick link</sub>
    </td>
    <td align="center" width="33%">
      <img src="demo/hermes_chat.jpg" width="240" alt="Hermes AI Chat Screen" /><br />
      <strong>Hermes AI Chat</strong><br />
      <sub>Streaming assistant, voice/files & starter prompts</sub>
    </td>
  </tr>
</table>

### Feed, Server Care & Files Hub

<table>
  <tr>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-35-595_in.rexonspace.rexon_home.jpg" width="240" alt="Blogs Feed" /><br />
      <strong>Blogs Feed</strong><br />
      <sub>Searchable feed, topic chips & cached covers</sub>
    </td>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-39-769_in.rexonspace.rexon_home.jpg" width="240" alt="Server Care Status Screen" /><br />
      <strong>Server Care (Status)</strong><br />
      <sub>Health status, temps, usage grid & live chart</sub>
    </td>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-45-793_in.rexonspace.rexon_home.jpg" width="240" alt="Unified Files Hub" /><br />
      <strong>Files Hub</strong><br />
      <sub>Cloud summary, Drive, SFTP & recent files</sub>
    </td>
  </tr>
</table>

### Cloud, SFTP & Settings

<table>
  <tr>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-49-907_in.rexonspace.rexon_home.jpg" width="240" alt="Rexon Cloud R2 Browser" /><br />
      <strong>Rexon Cloud (R2)</strong><br />
      <sub>Quota bar, visibility filters & instant share</sub>
    </td>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-35-06-274_in.rexonspace.rexon_home.jpg" width="240" alt="SFTP Saved and Discovered Hosts" /><br />
      <strong>SFTP Connections</strong><br />
      <sub>Saved profiles on top & LAN port-22 scan below</sub>
    </td>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-35-14-561_in.rexonspace.rexon_home.jpg" width="240" alt="Settings Appearance and Sync" /><br />
      <strong>Settings — Theme & Sync</strong><br />
      <sub>System/Light/Dark switcher, Google & Firebase sync</sub>
    </td>
  </tr>
</table>

---

## Key Capabilities

- **One UI Onboarding, Auth Gate & Full Logout Reset**
  - Soft multi-stop gradient onboarding (`OnboardingScreen`) requiring **Google Sign-In** before entering the app.
  - Automatically checks Firestore (`rexon_home_chat_history`, `rexon_home_sftp_credentials`, `rexon_home_totp_vault`) on login and takes returning users straight to the Home screen while restoring synced profiles.
  - Confirmation-guarded logout in Settings (`AppResetService`) disconnects Google, Firebase Auth, Rexon Cloud, and SFTP sessions, clears all `FlutterSecureStorage` keys, image/disk caches, and native preferences/widgets, and resets back to onboarding.
- **Now Brief Home, Weather & Full Calendar**
  - Personalized time-of-day greeting using cached Google account display name & profile avatar, weather card with humidity, wind speed, UV index, and scrollable 48-hour forecast curve (`Today / Tomorrow / Now -> Next`).
  - Full **Calendar** (`Year`, `Month` with fluid spring-physics event sheet, `Week`, and `Day` views with daily hero artwork) accessible via both the **Schedule** KPI card and **View calendar** button.
- **One UI Email Client (Gmail REST API v1)**
  - Accessible directly from the Home **Inbox today** card, **View email** button, or tapping any email preview.
  - Supports `Inbox`, `Unread`, `Starred`, `Sent`, `Drafts`, and `Trash` folders, live search, swipe-to-archive/restore/trash, star/read toggles, and multi-folder + full-thread caching with background prefetching.
  - Full-width HTML email rendering (`HtmlEmailView` powered by `webview_flutter`) with proportional fit scaling, Dark tint toggle, resolved inline `cid:` & remote images, photo attachment previews with pinch-to-zoom, and **Reply / Reply All / Forward / Compose** with file attachments.
  - Smart sender avatars (`EmailSenderAvatar`) displaying cached Google photos, Gravatar profile photos, 64 brand SVG logos, or cached domain favicons.
- **Rexon Authenticator (Zero-Knowledge 2FA TOTP Vault)**
  - Device biometric/PIN lock (`DeviceAuthService`), QR scanner (`mobile_scanner`) with **Google Authenticator batch export import** (`otpauth-migration://`), manual key entry, 30s live countdown ring, and tap-to-copy codes.
  - Matches 64 brand SVG icons + domain favicons (`ServiceLogoAvatar`) and syncs encrypted secrets (`AES-256-GCM` + `PBKDF2`) cleanly inside Firestore (`rexon_home_totp_vault`).
- **Hermes AI Chat**
  - OpenAI-compatible streaming client with multi-session drawer (`Chats` and `Cron` tabs), model selector, Markdown code blocks (`JetBrainsMono`), image/document attachments, native voice recording & playback, background completion notifications, and isolated Firestore history sync (`rexon_home_chat_history`).
- **Google Drive, Rexon Cloud (R2) & Rust SFTP**
  - **Google Drive (API v3)**: Folder browsing with breadcrumbs, search & filters (`My Drive`, `All Files`, `Starred`, `Shared`, `Recent`, `Trash`), quota bar, resumable streaming uploads, Workspace doc export/download to `Downloads`, rename, star, trash/restore/delete, and public share links.
  - **Rexon Cloud (R2)**: Presigned R2 uploads with live in-app percentage & byte progress bars (`OneUiTransferBanner`) inside upload dialogs, Files hub card, Cloud browser, and Android Share sheet, plus public/private visibility toggles and short slugs.
  - **Rust SFTP Engine**: Native `russh` + `russh-sftp` (`tokio`) via `flutter_rust_bridge` with concurrent LAN `:22` discovery, dual-pane browser, file ops, and wake-locked background transfers (`TransferForegroundService`).
- **Android System Integrations & Widgets**
  - **Share Sheet Targets**: Direct targets for **Upload to Cloud**, **Upload to Google Drive**, **Upload to SFTP**, or destination picker inside **Rexon Home**.
  - **Home Screen Widgets** (`RexonWidgets.kt`): Rounded One UI widgets for Weather, Server Status, Hermes AI, and Today's Calendar across compact, square, medium, and large sizes.
  - **1-Minute Background Sync** (`HomeBackgroundSync.kt`, `SyncAlarmReceiver.kt`, `BootReceiver.kt`): Periodic alerts for upcoming (`30m`) and ended calendar events, new mail, new blog posts, and Hermes cron updates.

---

## Architecture & Project Structure

```text
rexon-home/
├── android/app/src/main/kotlin/in/rexonspace/rexon_home/
│   ├── MainActivity.kt               # Share intents, Gmail launch, clear data & audio bridge
│   ├── HomeBackgroundSync.kt         # 1-min sync for Gmail/Calendar/Blog/Hermes alerts
│   ├── TransferForegroundService.kt  # WakeLock + persistent upload/download notifications
│   └── RexonWidgets.kt               # Weather, Status, Hermes & Calendar home widgets
├── lib/src/
│   ├── app_shell.dart                # 5-tab navigation shell & deep link router
│   ├── core/
│   │   ├── providers/                # Persisted AppSettings, ThemeMode & onboarding state
│   │   ├── services/                 # Firebase sync, full reset, image cache, widget & share bridges
│   │   ├── theme/app_theme.dart      # RexonColors (Light/Dark) & OneUiCard primitives
│   │   └── widgets/                  # Markdown block renderer with anchors & backlinks
│   └── features/
│       ├── authenticator/            # Biometric lock, QR/migration import, AES-256-GCM TOTP vault
│       ├── blogs/                    # Blog feed, cache & One UI article reader
│       ├── cloud/                    # R2 auth, storage metrics, live progress & file ops
│       ├── drive/                    # Google Drive REST v3 browser, resumable uploads & exports
│       ├── email/                    # Gmail REST v1 client, HTML WebView, sender avatars & compose
│       ├── files/                    # Unified Cloud + Drive + SFTP + Downloads hub
│       ├── hermes/                   # AI chat UI, voice notes & session sync
│       ├── home/                     # Brief home, 48h forecast & full Year/Month/Week/Day Calendar
│       ├── onboarding/               # Minimal One UI gradient onboarding & Firestore bypass
│       ├── settings/                 # Categorized settings, sync controls & full logout reset
│       ├── sftp/                     # Host discovery, dual-pane browser & transfer queue
│       └── status/                   # Live service care cards & telemetry chart
├── rust/src/api/
│   ├── discovery.rs                  # Local IP & concurrent TCP port-22 scanner
│   ├── sftp_session.rs               # russh SSH/SFTP session pool
│   ├── file_system.rs                # Remote/local listing & file operations
│   └── transfer.rs                   # Streaming SFTP transfer progress & ETA
├── assets/
│   ├── fonts/                        # GoogleSans & JetBrainsMono
│   ├── images/                       # Hermes branding & daily calendar artwork
│   └── logos/                        # 64 SVG service/brand logos for TOTP & email avatars
├── demo/                             # App screenshots shown above
└── test/widget_test.dart             # Unit & widget tests (17 test cases)
```

---

## Tech Stack

- **Flutter & UI**: `material_ui`, `flutter_riverpod`, `flutter_secure_storage`, `flutter_svg`, `webview_flutter`, `intl`
- **Networking, Crypto & Media**: `dio`, `mime`, `path_provider`, `file_picker`, `url_launcher`, `permission_handler`, `crypto`, `cryptography`, `mobile_scanner`
- **Authentication & Sync**: `google_sign_in`, `firebase_core`, `firebase_auth`, `cloud_firestore`
- **Rust Native Bridge**: `flutter_rust_bridge` (`2.13.0`), `russh` (`0.63.2`), `russh-sftp` (`2.4.0`), `tokio`, `local-ip-address`
- **Android Build**: `compileSdk = 37`, Java 17, Gradle Kotlin DSL, `com.google.gms.google-services`

---

## Building From Source

### Prerequisites

- **Flutter SDK** (`^3.14.2` Dart SDK)
- **Rust toolchain** (`rustup` + Android NDK targets for `armv7-linux-androideabi`, `aarch64-linux-android`, `x86_64-linux-android`)
- **Android SDK** (`compileSdk 37`) & JDK 17
- Place your Firebase config at `google-services.json` (`android/app/google-services.json`)

### Commands

```bash
# 1. Install Dart/Flutter dependencies
flutter pub get

# 2. Run static analysis and unit tests
flutter analyze
flutter test

# 3. Run on a connected Android device
flutter run

# 4. Build release APK (automatically compiles Rust SFTP libs via Cargokit)
flutter build apk --release
```

Output APK: `build/app/outputs/flutter-apk/app-release.apk`

---

## Contributors

<table>
  <tr>
    <td><strong>Kolass2004</strong></td>
    <td><a href="mailto:raniv2057@gmail.com">raniv2057@gmail.com</a></td>
    <td>Creator & Lead Maintainer</td>
  </tr>
  <tr>
    <td><strong>Angeline-Jenifer</strong></td>
    <td><a href="mailto:angelinemariajenifer@gmail.com">angelinemariajenifer@gmail.com</a></td>
    <td>Contributor & Co-Author</td>
  </tr>
</table>
