#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

usage() {
  echo "usage: ./build.sh [--universal] [--zip] [--install]"
}

INSTALL=0
UNIVERSAL=0
ZIP=0

for arg in "$@"; do
  case "$arg" in
    --install)   INSTALL=1 ;;
    --universal) UNIVERSAL=1 ;;
    --zip)       ZIP=1 ;;
    -h|--help)   usage; exit 0 ;;
    *)           usage; exit 1 ;;
  esac
done

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "error: swiftc not found. Install the Command Line Tools with: xcode-select --install" >&2
  exit 1
fi

APP="build/Night Reader.app"
BIN="$APP/Contents/MacOS/NightReader"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

compile() {
  local arch="$1" output="$2"
  echo "Compiling ($arch)"
  xcrun swiftc -O -swift-version 5 -parse-as-library \
    -target "$arch-apple-macos14.0" \
    $(find Sources -name "*.swift") -o "$output"
}

if [ "$UNIVERSAL" = 1 ]; then
  compile arm64 build/NightReader-arm64
  compile x86_64 build/NightReader-x86_64
  lipo -create build/NightReader-arm64 build/NightReader-x86_64 -output "$BIN"
  rm build/NightReader-arm64 build/NightReader-x86_64
else
  compile "$(uname -m)" "$BIN"
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"

if [ -n "${VERSION:-}" ]; then
  VERSION="${VERSION#v}"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
fi

ICONSET="build/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

codesign --force --deep --sign - "$APP"

if [ "$ZIP" = 1 ]; then
  ditto -c -k --keepParent "$APP" build/NightReader.zip
  echo "Packaged build/NightReader.zip"
fi

if [ "$INSTALL" = 1 ]; then
  rm -rf "/Applications/Night Reader.app"
  cp -R "$APP" /Applications/
  echo "Installed /Applications/Night Reader.app"
  [ -z "${CI:-}" ] && open "/Applications/Night Reader.app"
else
  echo "Built $APP"
fi
