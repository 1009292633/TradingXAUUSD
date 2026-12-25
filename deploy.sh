#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$ROOT/ios/GoldTHSApp.xcodeproj"
SCHEME="GoldTHSApp"
BUILD_DIR="$ROOT/build_signed"
APP_PATH="$BUILD_DIR/Build/Products/Debug-iphoneos/GoldTHSApp.app"
IPA_PATH="$ROOT/GoldTHSApp-signed.ipa"
STAGE_DIR="$ROOT/ipa_signed_stage"

echo "1) Building & signing $SCHEME for real iPhone..."
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Debug \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD_DIR" \
  -allowProvisioningUpdates \
  build

echo "2) Packaging signed IPA..."
rm -rf "$STAGE_DIR" "$IPA_PATH"
mkdir -p "$STAGE_DIR/Payload"
cp -R "$APP_PATH" "$STAGE_DIR/Payload/"
(cd "$STAGE_DIR" && zip -r -y "$IPA_PATH" Payload >/dev/null)
rm -rf "$STAGE_DIR"

echo "3) Pushing to iPhone..."
if command -v idevice_id >/dev/null 2>&1 && [ -n "$(idevice_id -l 2>/dev/null || true)" ]; then
  ideviceinstaller install "$IPA_PATH"
elif xcrun devicectl list devices 2>/dev/null | grep -qE "connected|available"; then
  DEVICE_ID="$(xcrun devicectl list devices 2>/dev/null | awk '/connected|available/ && $3 ~ /^[0-9A-F-]+$/ {print $3; exit}')"
  xcrun devicectl device install app --device "$DEVICE_ID" "$APP_PATH"
else
  echo "No connected iPhone detected. Connect via USB and re-run: $0"
  exit 2
fi

echo "Done! App pushed to iPhone."
