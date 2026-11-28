#!/bin/bash
# Build a Developer ID-signed, notarized, stapled Reminders@mac.app that runs on any Mac,
# and copy it (zipped) to the iCloud-synced ~/Claude/RemindersAtMac folder.
# Uses the Apple account signed in to Xcode (no extra passwords).
# Build intermediates stay in ~/Library/Developer/Xcode/DerivedData/RemindersAtMac-release.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$HOME/Library/Developer/Xcode/DerivedData/RemindersAtMac-release"
ARCHIVE="$OUT/RemindersAtMac.xcarchive"
SHARE="$HOME/Claude/RemindersAtMac"
rm -rf "$OUT/export" "$OUT/notarized" "$ARCHIVE"
mkdir -p "$OUT"

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>8M4GSS4MCJ</string>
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
echo "Waiting for notarization…"
for i in $(seq 1 220); do
  if xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$OUT/notarized" -quiet 2>/dev/null; then
    break
  fi
  [ "$i" = 220 ] && { echo "Notarization not finished after 110 min"; exit 1; }
  sleep 30
done
APP="$OUT/notarized/RemindersAtMac.app"
spctl -a -vv "$APP"
mkdir -p "$SHARE"
VERSION=$(defaults read "$APP/Contents/Info" CFBundleShortVersionString)
ditto -c -k --keepParent "$APP" "$SHARE/RemindersAtMac-$VERSION.zip"
echo "Done: $SHARE/RemindersAtMac-$VERSION.zip"
