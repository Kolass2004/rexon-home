<div align="center">

<img src="assets/images/nature.png" alt="Rexon Home Icon" width="72" />

# Rexon Home

**Unified Android Control Center built with Flutter & Rust**

Daily Brief • Hermes AI Assistant • Blog Reader • Live Server Care • Cloudflare R2 Cloud • High-Speed Rust SFTP Client

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Rust](https://img.shields.io/badge/Rust-russh--sftp-DEA584?logo=rust&logoColor=black)](https://github.com/Eugeny/russh)
[![Platform](https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white)](https://developer.android.com)
[![License](https://img.shields.io/badge/Package-in.rexonspace.rexon__home-1B6EF3)](#)

</div>

---

## Overview

**Rexon Home** unifies personal productivity, homelab monitoring, AI assistance, cloud file hosting, and native LAN/WAN SFTP transfers inside one **One UI–inspired** Android application with full **System / Light / Dark** theme support and `GoogleSans` typography.

It consolidates multiple standalone services into five clean tabs:

| Tab | Module | What It Does |
| :--- | :--- | :--- |
| **Brief** | Daily Brief + Hermes | Weather (`48h` hourly curve & UV), Google Calendar schedule, Gmail previews, daily quotes, and **Hermes AI** multimodal chat |
| **Blogs** | Editorial Feed | Cached article feed from `rexonspace.in/blogs` with topic filters, search, offline image cache, and Markdown reader |
| **Status** | Server Care | Live service availability, CPU/Memory/Disk/Power telemetry, high-temperature alerts, interactive CPU/RAM chart, and 5s outage grace handling |
| **Files** | Unified Storage Hub | Integrates **Rexon Cloud (Cloudflare R2)**, **Rust SFTP**, transfer queue summary, recent cloud files, and local device `Download` storage |
| **Settings** | Config & Sync | System/Light/Dark theme switcher, Google Sign-In & Firebase sync, 5-minute background sync, custom endpoints, polling intervals, and permissions |

---

## Screenshots

### Core Experience

<table>
  <tr>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-19-787_in.rexonspace.rexon_home.jpg" width="240" alt="Daily Brief Home Screen" /><br />
      <strong>Brief (Home)</strong><br />
      <sub>Greeting, weather card, KPIs, quote & schedule</sub>
    </td>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-29-076_in.rexonspace.rexon_home.jpg" width="240" alt="Schedule Event Detail Sheet" /><br />
      <strong>Event Detail Sheet</strong><br />
      <sub>Calendar lifecycle pill, organizer & quick link</sub>
    </td>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-35-595_in.rexonspace.rexon_home.jpg" width="240" alt="Blogs Feed" /><br />
      <strong>Blogs Feed</strong><br />
      <sub>Searchable feed, topic chips & cached covers</sub>
    </td>
  </tr>
</table>

### Server Care & Storage Hub

<table>
  <tr>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-39-769_in.rexonspace.rexon_home.jpg" width="240" alt="Server Care Status Screen" /><br />
      <strong>Server Care (Status)</strong><br />
      <sub>Health status, temps, usage grid & live chart</sub>
    </td>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-45-793_in.rexonspace.rexon_home.jpg" width="240" alt="Unified Files Hub" /><br />
      <strong>Files Hub</strong><br />
      <sub>Cloud summary, SFTP quick status & recent files</sub>
    </td>
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-34-49-907_in.rexonspace.rexon_home.jpg" width="240" alt="Rexon Cloud R2 Browser" /><br />
      <strong>Rexon Cloud (R2)</strong><br />
      <sub>Quota bar, visibility filters & instant share</sub>
    </td>
  </tr>
</table>

### SFTP & Settings

<table>
  <tr>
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
    <td align="center" width="33%">
      <img src="demo/Screenshot_2026-12-11-22-35-28-737_in.rexonspace.rexon_home.jpg" width="240" alt="Settings Polling, Cloud and Permissions" /><br />
      <strong>Settings — Polling & Access</strong><br />
      <sub>Polling rate, R2 session & permission status</sub>
    </td>
  </tr>
</table>

---

## Key Capabilities

- **Now Brief Home & 48h Weather**
  - Personalized time-of-day greeting (`Kolassrexon J`), weather card with humidity, wind speed, and color-coded UV index, plus a scrollable 48-hour Bezier temperature curve (`Today` / `Tomorrow` / `Now -> Next`).
  - Today-only Google Calendar event lifecycle pills (`Ongoing`, `Upcoming`, `Ended`, `All day`) and recent Gmail previews with native `"Open in Gmail"` deep linking (`rexon_home/gmail`).
- **Hermes AI Chat**
  - OpenAI-compatible streaming client with multi-session drawer (`Chats` and `Cron` tabs), model selector, Markdown code blocks (`JetBrainsMono`), image/document attachments, native voice recording & playback, background completion notifications, and isolated Firestore history sync (`rexon_home_chat_history`).
- **Server Care & Telemetry**
  - Polls live API status (`2s / 5s / 10s / 30s / Off`), highlights high CPU/GPU temperatures, plots interactive CPU/RAM history, links SSH services directly into SFTP, and shows a maintenance state after the 5s response grace period.
- **Rexon Cloud (Cloudflare R2) & Rust SFTP**
  - Manage R2 uploads, public/private visibility, custom short slugs, API keys, and native Android sharing.
  - Native **Rust SFTP engine** (`russh`, `russh-sftp`, `tokio`) over `flutter_rust_bridge`: automatic LAN subnet `:22` discovery, remote/local dual-pane explorer (list & grid views), directory copy/move/rename/delete, and resilient background uploads/downloads via Android foreground service (`TransferForegroundService`) with progress notifications.
- **Android System Integrations**
  - **Share Sheet Targets**: Share files directly from other apps into **Upload to Cloud**, **Upload to SFTP**, or choose inside **Rexon Home**.
  - **Home Screen Widgets** (`RexonWidgets.kt`): Rounded Android widgets for Weather, Server Status, Hermes AI, and Today's Calendar across compact, square, medium, and large layouts.
  - **5-Minute Background Sync** (`HomeBackgroundSync.kt`, `SyncAlarmReceiver.kt`, `BootReceiver.kt`): Periodic alerts for upcoming (30m) and ended events, new mail, new blog posts, and Hermes cron responses.

---

## Architecture & Project Structure

```text
rexon-home/
├── android/app/src/main/kotlin/in/rexonspace/rexon_home/
│   ├── MainActivity.kt               # Share intents, Gmail launch & audio bridge
│   ├── HomeBackgroundSync.kt         # 5-min sync, Gmail/Calendar/Blog/Hermes checks
│   ├── TransferForegroundService.kt  # WakeLock + persistent transfer notifications
│   └── RexonWidgets.kt               # Weather, Status, Hermes & Calendar widgets
├── lib/src/
│   ├── app_shell.dart                # 5-tab navigation shell & deep link router
│   ├── core/
│   │   ├── providers/                # Persisted AppSettings & ThemeMode
│   │   ├── services/                 # Firebase sync, image cache, widget & share bridges
│   │   ├── theme/app_theme.dart      # RexonColors (Light/Dark) & OneUiCard primitives
│   │   └── widgets/                  # Markdown block renderer
│   └── features/
│       ├── blogs/                    # Blog feed, cache & article reader
│       ├── cloud/                    # R2 auth, storage metrics, file ops & API keys
│       ├── files/                    # Unified Cloud + SFTP + Downloads hub
│       ├── hermes/                   # AI chat UI, voice notes & session sync
│       ├── home/                     # Brief home screen & 48h forecast screen
│       ├── onboarding/               # 3-step animated setup wizard
│       ├── settings/                 # Theme, endpoints, sync & permissions UI
│       ├── sftp/                     # Host discovery, dual-pane browser & queue
│       └── status/                   # Live service care cards & telemetry chart
├── rust/src/api/
│   ├── discovery.rs                  # Local IP & concurrent TCP port-22 scanner
│   ├── sftp_session.rs               # russh SSH/SFTP session pool
│   ├── file_system.rs                # Remote/local listing & file operations
│   └── transfer.rs                   # Streaming SFTP transfer progress & ETA
├── demo/                             # App screenshots shown above
└── test/widget_test.dart             # Model & serialization unit tests
```

---

## Tech Stack

- **Flutter & State Management**: Flutter Material (`material_ui`), `flutter_riverpod`, `flutter_secure_storage`, `dio`, `permission_handler`, `url_launcher`, `file_picker`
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
