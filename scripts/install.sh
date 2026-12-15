#!/bin/bash
# One-line installer for NetSpeed Pro
#   curl -fsSL https://raw.githubusercontent.com/niruvai/netspeed-pro/main/scripts/install.sh | bash
set -euo pipefail
URL="https://github.com/niruvai/netspeed-pro/releases/latest/download/NetSpeedPro.zip"
TMP="$(mktemp -d)"
echo "⬇️  Downloading NetSpeed Pro…"
curl -fsSL "$URL" -o "$TMP/NetSpeedPro.zip"
ditto -x -k "$TMP/NetSpeedPro.zip" "$TMP"
pkill -x NetSpeedPro 2>/dev/null || true
rm -rf "/Applications/NetSpeed Pro.app"
ditto "$TMP/NetSpeed Pro.app" "/Applications/NetSpeed Pro.app"
xattr -dr com.apple.quarantine "/Applications/NetSpeed Pro.app" 2>/dev/null || true
rm -rf "$TMP"
open "/Applications/NetSpeed Pro.app"
echo "✅ NetSpeed Pro installed — look at your menu bar!"
