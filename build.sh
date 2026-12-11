#!/bin/zsh
# Builds Desk Control.app and DeskControl.dmg.
#
#   ./build.sh                 signed with your Developer ID + notarized + stapled, if a Developer ID
#                              certificate is in the keychain (opens cleanly on any Mac)
#   SIGN_ID=- ./build.sh       ad-hoc signed, no notarization (quick local builds)
#   NOTARY_PROFILE=""          skip notarization but still sign with Developer ID
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Desk Control"
BUILD=build
APP="$BUILD/$APP_NAME.app"
DMG="$BUILD/DeskControl.dmg"
# Default: the first Developer ID Application identity in the keychain, else ad-hoc.
if [[ -z "${SIGN_ID+x}" ]]; then
  SIGN_ID="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)"
  SIGN_ID="${SIGN_ID:--}"
fi
NOTARY_PROFILE="${NOTARY_PROFILE-deskcontrol}"

echo "▸ Compiling (Apple silicon + Intel)…"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/DeskControl"

echo "▸ Assembling app bundle…"
rm -rf "$BUILD"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DeskControl"
cp Resources/Info.plist "$APP/Contents/Info.plist"
swift scripts/make-icon.swift "$BUILD"
iconutil -c icns "$BUILD/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$BUILD/AppIcon.iconset"

echo "▸ Signing with: $SIGN_ID"
if [[ "$SIGN_ID" == "-" ]]; then
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
fi
codesign --verify --strict "$APP"

echo "▸ Creating DMG…"
STAGE="$BUILD/dmg"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

if [[ "$SIGN_ID" != "-" ]]; then
  codesign --force --timestamp --sign "$SIGN_ID" "$DMG"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "▸ Notarizing (takes a few minutes)…"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature -v "$DMG"
  fi
fi

echo "✔ Done: $PWD/$DMG"
