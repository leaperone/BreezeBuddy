#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${BREEZE_VERSION:-1.0.0}"
BUILD_NUMBER="${BREEZE_BUILD_NUMBER:-1}"
ARCH="${BREEZE_ARCH:-$(uname -m)}"
APP_NAME="${BREEZE_APP_NAME:-小风扇}"
APP_PATH="$ROOT_DIR/dist/${APP_NAME}.app"
RELEASE_DIR="$ROOT_DIR/.build/releases/${VERSION}-${BUILD_NUMBER}"
ZIP_PATH="$RELEASE_DIR/BreezeBuddy-${VERSION}-macos-${ARCH}.zip"
DMG_PATH="$RELEASE_DIR/BreezeBuddy-${VERSION}-macos-${ARCH}.dmg"
DMG_ROOT="$RELEASE_DIR/dmg-root"

mkdir -p "$RELEASE_DIR"

BREEZE_VERSION="$VERSION" \
BREEZE_BUILD_NUMBER="$BUILD_NUMBER" \
BREEZE_ARCH="$ARCH" \
BREEZE_APP_NAME="$APP_NAME" \
CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:--}" \
  "$ROOT_DIR/Scripts/build-app.sh"

if [[ "${NOTARIZE:-0}" == "1" ]]; then
  submit_zip="$RELEASE_DIR/notarization-submit.zip"
  ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$submit_zip"
  xcrun notarytool submit "$submit_zip" \
    --apple-id "$APPLE_ID" \
    --password "$APPLE_APP_SPECIFIC_PASSWORD" \
    --team-id "$APPLE_TEAM_ID" \
    --wait
  xcrun stapler staple "$APP_PATH"
  xcrun stapler validate "$APP_PATH"
  rm -f "$submit_zip"
fi

rm -rf "$DMG_ROOT"
mkdir -p "$DMG_ROOT"
ditto "$APP_PATH" "$DMG_ROOT/${APP_NAME}.app"
ln -s /Applications "$DMG_ROOT/Applications"

rm -f "$ZIP_PATH" "$DMG_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"
hdiutil create \
  -quiet \
  -fs HFS+ \
  -volname "$APP_NAME" \
  -srcfolder "$DMG_ROOT" \
  "$DMG_PATH"

(
  cd "$RELEASE_DIR"
  shasum -a 256 \
    "$(basename "$ZIP_PATH")" \
    "$(basename "$DMG_PATH")" > SHA256SUMS
)

rm -rf "$DMG_ROOT"
echo "完成：$RELEASE_DIR"
