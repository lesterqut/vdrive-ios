# VDrive for iOS (iPhone 7 / iOS 15+)

SwiftUI iOS rewrite inspired by `vdrive` (`co.adopix.vdrive`), built for **iOS 15.0+ (`arm64`)** and packaged as an unsigned `.ipa` for jailbroken devices.

## Features
- **Telegram Library (`TDLibKit`)**: Log in with your Telegram phone number + OTP + 2FA (or `@BotFather` bot token), auto-download from **Saved Messages** or a connected bot, search movies/files, and download at full TDLib priority (`32`).
- **Instant Live Streaming (`LocalStreamServer`)**: Local `127.0.0.1` HTTP/1.1 Range server streams Telegram files immediately while they are still downloading—scrubbing and seeking included.
- **VLC-Powered MX-Style Player (`MobileVLCKit`)**:
  - Plays MKV, MP4, AVI, MOV, HEVC, AC3/EAC3/DTS, embedded & external `.srt`/`.ass` subtitles, and multiple audio tracks.
  - Swipe left for Brightness, swipe right for Volume, swipe horizontally to seek, double-tap left/right for `±10s`.
  - Speed control (`0.25x`–`3x`), Aspect Ratio (`Fit`, `Fill`, `16:9`, `4:3`), A-B loop repeat, Screen Lock, and auto-resume position.
- **8-Connection Fast HTTP Downloader (`FastDownloadManager`)**: Multi-connection `Range` downloads with live `MB/s` speed, pause/resume, and iOS Files app integration (`Documents/VDriveFiles`).
- **Bot & Drive Pipeline (`VDriveApiService`)**: Pair with your `vdrive` server (`https://140-245-197-88.sslip.io` or custom URL) using `X-Key`.
- **Video Tools (`VideoToolsEngine`)**: Trim/cut clips and compress videos (`480p`, `720p`, `1080p`) using `AVFoundation`.

## How to Build the `.ipa` (Using GitHub Actions — No Mac Required)
1. Push this `vdrive-ios` folder to a GitHub repository.
2. Open the **Actions** tab → **Build Unsigned iOS IPA** → **Run workflow**.
3. Once finished, download the `VDrive-iOS-unsigned` artifact containing `VDrive-iOS-unsigned.ipa`.

## Sideloading on a Jailbroken iPhone 7
- **TrollStore** (recommended on iOS 15.0–15.8): Share `VDrive-iOS-unsigned.ipa` to TrollStore and tap **Install** (permanent, no 7-day expiry).
- **AppSync Unified + Filza**: Install `AppSync Unified` from your package manager, then install the `.ipa` via Filza or `appinst`.
- **Sideloadly / AltStore**: Sideload `VDrive-iOS-unsigned.ipa` directly with your Apple ID.
