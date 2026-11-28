#!/bin/bash
# Build Reminders@mac from the command line.
#
#   scripts/build.sh          build (Debug)
#   scripts/build.sh run      build, then launch it (as a development run: no launch check)
#   scripts/build.sh test     run the unit tests (swift test)
#
# Needs Xcode 16+ and XcodeGen (`brew install xcodegen`). Signing comes from Config/Signing.xcconfig:
# ad-hoc by default (no Apple Developer account needed), or your team via Config/Local.xcconfig.
# Build output goes to ~/Library/Developer/Xcode/DerivedData/RemindersAtMac-cli.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "${1:-}" = "test" ]; then
  exec swift test
fi

command -v xcodegen >/dev/null || { echo "XcodeGen is needed: brew install xcodegen"; exit 1; }
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/RemindersAtMac-cli"
xcodegen generate --quiet
xcodebuild -project RemindersAtMac.xcodeproj -scheme RemindersAtMac -configuration Debug \
  -derivedDataPath "$DERIVED" -destination 'generic/platform=macOS' \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration -quiet build
APP="$DERIVED/Build/Products/Debug/RemindersAtMac.app"
echo "Built: $APP"

if [ "${1:-}" = "run" ]; then
  pkill -x RemindersAtMac 2>/dev/null && sleep 1 || true
  # A development run: skips the launch check (so rebuilding doesn't fire reminders) and never
  # becomes the login item. Unlock/wake checks still work.
  open "$APP" --args -skipLaunchCheck YES
fi
