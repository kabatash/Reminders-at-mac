#!/bin/bash
# Make a release build of Reminders@mac that runs on any Mac:
# archive → sign with Developer ID → notarize → staple → dist/RemindersAtMac-<version>.{dmg,zip}
#
# Needs a paid Apple Developer team in Config/Local.xcconfig (see Local.xcconfig.example) and that
# Apple account signed in to Xcode › Settings › Accounts. Signing and notarization use that account,
# so no passwords or API keys are needed. Build intermediates stay in DerivedData, never in dist/.
#
#   scripts/release.sh                       build into dist/
#   COPY_TO=~/somewhere scripts/release.sh   …and copy the zip and dmg there too
set -euo pipefail
cd "$(dirname "$0")/.."

TEAM_ID=$(sed -n 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*\([A-Z0-9]*\).*/\1/p' Config/Local.xcconfig 2>/dev/null | tail -1)
[ -n "$TEAM_ID" ] || { echo "Set DEVELOPMENT_TEAM in Config/Local.xcconfig first (see Config/Local.xcconfig.example)."; exit 1; }

OUT="$HOME/Library/Developer/Xcode/DerivedData/RemindersAtMac-release"
ARCHIVE="$OUT/RemindersAtMac.xcarchive"
rm -rf "$OUT/export" "$OUT/notarized" "$ARCHIVE"
mkdir -p "$OUT" dist

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>destination</key><string>upload</string>
</dict></plist>
PLIST

xcodegen generate --quiet
echo "Archiving…"
xcodebuild -project RemindersAtMac.xcodeproj -scheme RemindersAtMac -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$ARCHIVE" -allowProvisioningUpdates -quiet archive
echo "Signing with Developer ID and submitting for notarization…"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export" -allowProvisioningUpdates -quiet
echo "Waiting for notarization (usually a few minutes)…"
for i in $(seq 1 220); do
  if xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$OUT/notarized" -quiet 2>/dev/null; then
    break
  fi
  [ "$i" = 220 ] && { echo "Notarization not finished after 110 min"; exit 1; }
  sleep 30
done

APP="$OUT/notarized/RemindersAtMac.app"
spctl -a -vv "$APP"
VERSION=$(defaults read "$APP/Contents/Info" CFBundleShortVersionString)
ZIP="dist/RemindersAtMac-$VERSION.zip"
DMG="dist/RemindersAtMac-$VERSION.dmg"
rm -f "$ZIP" "$DMG"

# Zip (keeps the stapled notarization ticket and permissions).
ditto -c -k --keepParent "$APP" "$ZIP"

# Disk image with an Applications shortcut, so installing is one drag.
STAGE="$OUT/dmg"
rm -rf "$STAGE" && mkdir -p "$STAGE"
ditto "$APP" "$STAGE/RemindersAtMac.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Reminders@mac" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

( cd dist && shasum -a 256 "$(basename "$ZIP")" "$(basename "$DMG")" > "RemindersAtMac-$VERSION.sha256" )
echo "Done:"; ls -1 dist/*"$VERSION"*

if [ -n "${COPY_TO:-}" ]; then
  mkdir -p "$COPY_TO"
  cp "$ZIP" "$DMG" "$COPY_TO/"
  echo "Copied to $COPY_TO"
fi
