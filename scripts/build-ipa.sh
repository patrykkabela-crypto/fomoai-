#!/usr/bin/env bash
#
# Builds an unsigned FOMOAI.ipa on a Mac.
#
#   bash scripts/build-ipa.sh
#
# Requires Xcode 16+ (the project uses objectVersion 77 and a
# file-system-synchronized group). No Apple Developer account is needed:
# the app is built unsigned, so a sideloading tool (Sideloadly, AltStore,
# Xcode-free) has to re-sign it with your own Apple ID before it will run
# on a device.
#
# Output: out/FOMOAI-unsigned.ipa

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "error: xcodebuild not found. Run this on macOS with Xcode 16+ installed." >&2
  exit 1
fi

echo "==> Xcode"
xcodebuild -version

rm -rf build out
mkdir -p out/Payload

echo "==> Building (Release, unsigned)"
xcodebuild \
  -project FOMOAI.xcodeproj \
  -scheme FOMOAI \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP="build/Build/Products/Release-iphoneos/FOMOAI.app"
if [[ ! -d "$APP" ]]; then
  echo "error: expected app at $APP" >&2
  exit 1
fi

echo "==> Packaging"
cp -R "$APP" out/Payload/
(cd out && zip -qry FOMOAI-unsigned.ipa Payload)

SIZE="$(du -h out/FOMOAI-unsigned.ipa | cut -f1)"
echo
echo "Done: out/FOMOAI-unsigned.ipa ($SIZE)"
echo "Install it with Sideloadly/AltStore, which re-signs it with your Apple ID."
