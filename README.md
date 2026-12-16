<p align="center">
  <img src="Resources/icon-256.png" width="140" alt="NetSpeed Pro icon">
</p>

<h1 align="center">NetSpeed Pro</h1>

<p align="center">
  A free, open-source <b>network speed monitor for macOS</b> that shows your <b>live internet speed in the menu bar</b>,<br>
  and tells you <b>which app is using your internet</b>, how good your Wi-Fi is, and whether your ISP delivers.<br>
  <a href="https://www.nirobislam.com/netspeed"><b>Website</b></a> · <a href="https://github.com/niruvai/netspeed-pro/releases/latest/download/NetSpeedPro.zip"><b>Download</b></a> · <a href="https://www.nirobislam.com/bn/netspeed">বাংলা</a>
</p>

<p align="center">
  <a href="https://github.com/niruvai/netspeed-pro/releases/latest"><img src="https://img.shields.io/github/v/release/niruvai/netspeed-pro?label=download&color=6366f1" alt="Latest release"></a>
  <a href="https://github.com/niruvai/netspeed-pro/releases"><img src="https://img.shields.io/github/downloads/niruvai/netspeed-pro/total?color=22d3ee" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-8b5cf6" alt="Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-free%20to%20use%2C%20no%20selling-f472b6" alt="Free to use, no selling"></a>
</p>

<p align="center">
  <img src="docs/hero.png" alt="NetSpeed Pro screenshots" width="900">
</p>

<p align="center">
  <img src="docs/screenshots/menubar.png" alt="NetSpeed Pro in the menu bar" width="420"><br>
  <sub>Live upload ↑ and download ↓ speed, right in your menu bar.</sub>
</p>

---

## ✨ Features

macOS has no built-in way to show internet speed in the menu bar. NetSpeed Pro adds it, plus a full network dashboard one click away. It is a lightweight, free alternative to paid menu bar network monitors.

### 📶 Live speed
- Upload ↑ and download ↓ in the menu bar, updated every second (two lines, download only, or one line)
- Live 60-second graph, peak speed, MB/s or Mbps, optional color by speed

### 🧩 Which app is using your internet
- See every app's live download / upload speed, with its icon
- **Today** view: how much data each app used since midnight
- Helper processes are grouped under their app (e.g. all browser helpers count as the browser)

### 🚀 Speed test + history
- One-click download & upload test (powered by Cloudflare)
- Every result is saved: chart of recent tests and a full history table
- **Auto test** every 1, 3, 6 or 12 hours
- **Export CSV** to show your ISP real proof of slow speeds

### 📡 Wi-Fi & connection health
- Wi-Fi signal strength (bars + dBm), link speed, band and channel
- **Router ping** vs **internet ping**, so you know if the problem is your Wi-Fi or your ISP
- Plain-English diagnosis: *"Weak Wi-Fi signal"*, *"Your ISP is slow right now"*…
- Local & public IP, active connection (Wi-Fi / Ethernet)

### 📊 Data usage
- Total data used today (resets at midnight) and this session

### 🔔 And more
- Notifications when the internet drops and when it comes back
- Launch at login
- **Auto-updates** itself from GitHub Releases
- Native Swift, no dependencies, no tracking, ~1 MB

## 📦 Install

**Homebrew**

```bash
brew tap niruvai/tap && brew trust niruvai/tap
brew install --cask netspeed-pro
```

**One-line installer**

```bash
curl -fsSL https://raw.githubusercontent.com/niruvai/netspeed-pro/main/scripts/install.sh | bash
```

**Manual**

1. Download `NetSpeedPro.zip` from the [latest release](https://github.com/niruvai/netspeed-pro/releases/latest)
2. Unzip it and drag **NetSpeed Pro.app** to your **Applications** folder
3. The app isn't notarized by Apple, so the first time you open it, run:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/NetSpeed Pro.app"
   ```
   (or open it, then go to **System Settings → Privacy & Security → Open Anyway**)

## 🖼 Screenshots

| Apps | Speed test history | Overview (light) |
|:---:|:---:|:---:|
| <img src="docs/screenshots/apps-dark.png" width="260"> | <img src="docs/screenshots/speedtest-dark.png" width="260"> | <img src="docs/screenshots/overview-light.png" width="260"> |

<sub>Screenshots use demo data. Regenerate them with `"NetSpeed Pro.app/Contents/MacOS/NetSpeedPro" --render-screenshots docs/screenshots`.</sub>

## 🔄 Updates

NetSpeed Pro checks for new releases every 6 hours. By default it installs them
automatically and relaunches itself. You can turn that off in **Settings**,
or click **Check for Updates** at any time.

## 🛠 Build from source

Requires the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/niruvai/netspeed-pro.git
cd netspeed-pro
./scripts/build.sh --install
```

Project layout:

| Path | What it is |
|---|---|
| `Sources/NetMonitor.swift` | Live speed, ping, router ping, Wi-Fi, daily usage |
| `Sources/AppUsageMonitor.swift` | Per-app usage (via macOS's built-in `nettop`) |
| `Sources/SpeedTest.swift` | Speed test, history, auto test, CSV export |
| `Sources/Updater.swift` | Self-updater using GitHub Releases |
| `Sources/Views.swift` | SwiftUI popover and tabs |
| `Sources/AppDelegate.swift` | Menu bar item |

## 🚀 Releasing

Bump `CFBundleShortVersionString` in [`Resources/Info.plist`](Resources/Info.plist) (e.g. `1.2.0`) and push to `main`.
GitHub Actions builds a universal (Apple Silicon + Intel) app and publishes the `v1.2.0` release automatically.
Every installed copy then updates itself.

## 🔒 Privacy

Everything is measured locally on your Mac. The only network requests NetSpeed Pro makes are:
`1.1.1.1` and your router (ping), `api.ipify.org` (public IP), `speed.cloudflare.com` (only for speed tests)
and `api.github.com` (update check). No analytics, no tracking.

## 📄 License

**Free to use, not for sale.** You can use NetSpeed Pro for free, at home or at work, read and change the code, and share it for free. Bug reports, ideas and pull requests are welcome. Selling NetSpeed Pro, or anything built mainly on it, is not allowed without written permission from the author: that is copyright infringement and may lead to legal action. See [LICENSE](LICENSE) (MIT + Commons Clause).

© 2026 [Nirob Islam](https://nirobislam.com)
