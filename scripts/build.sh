#!/bin/bash
# Build NetSpeed Pro.app
# Usage: ./scripts/build.sh [version] [--install]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
INSTALL=false
for a in "$@"; do [ "$a" = "--install" ] && INSTALL=true; done
[ "$VERSION" = "--install" ] && VERSION=""

APP="NetSpeed Pro.app"
OUT="build/$APP"
rm -rf build dist && mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources" dist

echo "⏳ Compiling…"
ARCHS="arm64 x86_64"
BINS=()
for arch in $ARCHS; do
  if swiftc -O -target "$arch-apple-macos13.0" Sources/main.swift -o "build/NetSpeedPro-$arch" 2> "build/err-$arch.log"; then
    BINS+=("build/NetSpeedPro-$arch")
  else
    echo "⚠️  $arch build failed:"; cat "build/err-$arch.log"
  fi
done
[ ${#BINS[@]} -gt 0 ] || { echo "❌ Build failed"; exit 1; }
lipo -create "${BINS[@]}" -output "$OUT/Contents/MacOS/NetSpeedPro"

cp Resources/Info.plist "$OUT/Contents/Info.plist"
cp Resources/AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns"
if [ -n "$VERSION" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$OUT/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$OUT/Contents/Info.plist"
fi

codesign --force --deep -s - "$OUT"
ditto -c -k --keepParent "$OUT" dist/NetSpeedPro.zip
echo "✅ Built $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$OUT/Contents/Info.plist") → dist/NetSpeedPro.zip"

if $INSTALL; then
  pkill -x NetSpeedPro || true
  sleep 1
  rm -rf "/Applications/$APP"
  ditto "$OUT" "/Applications/$APP"
  open "/Applications/$APP"
  echo "✅ Installed to /Applications"
fi
