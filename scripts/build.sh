#!/bin/bash
# Build (and optionally run or test) from the command line.
# Build output goes to ~/Library/Developer/Xcode/DerivedData/RemindersAtMac-cli,
# never into this folder or the iCloud-synced ~/Claude folder.
#   scripts/build.sh          build Debug
#   scripts/build.sh run      build, then launch the app
#   scripts/build.sh test     run unit tests
set -euo pipefail
cd "$(dirname "$0")/.."
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/RemindersAtMac-cli"
xcodegen generate --quiet
ACTION=build
[ "${1:-}" = "test" ] && ACTION=test
xcodebuild -project RemindersAtMac.xcodeproj -scheme RemindersAtMac -configuration Debug \
  -derivedDataPath "$DERIVED" -destination 'platform=macOS' -allowProvisioningUpdates -allowProvisioningDeviceRegistration -quiet "$ACTION"
if [ "${1:-}" = "run" ]; then
  APP="$DERIVED/Build/Products/Debug/RemindersAtMac.app"
  pkill -x RemindersAtMac 2>/dev/null && sleep 1 || true
  # Skip the launch check so rebuilding doesn't fire reminders (unlock/wake still work).
  open "$APP" --args -skipLaunchCheck YES
fi
