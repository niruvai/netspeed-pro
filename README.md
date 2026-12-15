<p align="center">
  <img src="Resources/icon-256.png" width="160" alt="NetSpeed Pro icon">
</p>

<h1 align="center">NetSpeed Pro</h1>

<p align="center">
  A beautiful, lightweight macOS menu bar app that shows your <b>live internet speed</b>,<br>
  with a live graph, ping, data usage, a one-click speed test, and auto-updates.
</p>

<p align="center">
  <a href="https://github.com/niruvai/netspeed-pro/releases/latest"><img src="https://img.shields.io/github/v/release/niruvai/netspeed-pro?label=download&color=6366f1" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-22d3ee" alt="Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-f472b6" alt="MIT License"></a>
</p>

---

## ✨ Features

- **Live speed in the menu bar**: upload ↑ and download ↓, updated every second
- **3 display modes**: two lines, download only, or one line
- **Live 60-second graph** of download and upload
- **Ping / latency** to 1.1.1.1, color-coded (green / orange / red)
- **Data usage**: today's total (resets daily) and the current session
- **Peak speed** tracking
- **One-click speed test** (download + upload, powered by Cloudflare)
- **Connection info**: active interface (Wi-Fi / Ethernet), local IP, public IP
- **Offline alerts**: notifies you when the internet drops and when it comes back
- **Bits or bytes**: show Mbps or MB/s
- **Color by speed** option
- **Launch at login**
- **Auto-update**: checks GitHub Releases and updates itself
- Tiny, native and fast: one Swift file, no dependencies, no tracking

## 📦 Install

**Option 1: one-line install (recommended)**

```bash
curl -fsSL https://raw.githubusercontent.com/niruvai/netspeed-pro/main/scripts/install.sh | bash
```

**Option 2: manual**

1. Download `NetSpeedPro.zip` from the [latest release](https://github.com/niruvai/netspeed-pro/releases/latest)
2. Unzip it and drag **NetSpeed Pro.app** to your **Applications** folder
3. The app isn't notarized by Apple, so the first time you open it, run:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/NetSpeed Pro.app"
   ```
   (or open it, then go to **System Settings → Privacy & Security → Open Anyway**)

## 🔄 Updates

NetSpeed Pro checks for new releases every 6 hours. By default it installs them
automatically and relaunches itself. You can turn that off in the settings,
or click **Check for Updates** at any time.

## 🛠 Build from source

Requires the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/niruvai/netspeed-pro.git
cd netspeed-pro
./scripts/build.sh --install
```

## 🚀 Releasing

Bump `CFBundleShortVersionString` in [`Resources/Info.plist`](Resources/Info.plist) (e.g. `1.0.1`) and push to `main`.
GitHub Actions builds a universal (Apple Silicon + Intel) app and publishes the `v1.0.1` release automatically.
Every installed copy then updates itself.

## 🔒 Privacy

NetSpeed Pro reads network byte counters locally. The only network requests it makes are:
`1.1.1.1` (ping), `api.ipify.org` (public IP), `speed.cloudflare.com` (only when you run a speed test)
and `api.github.com` (update check). No analytics, no tracking.

## 📄 License

[MIT](LICENSE) © Nirob Islam
