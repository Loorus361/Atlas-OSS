#!/bin/bash
# Baut die iPhone-App und startet sie im iPhone-17-Simulator. Nutzt nur die Daten dieses Simulators (gleicht mit dem Server ab, wenn dort angemeldet).
set -euo pipefail
ATLAS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PHONE_BUILD="/private/tmp/AtlasPhone-build"
DEVICE="${ATLAS_SIMULATOR:-iPhone 17}"
cd "$ATLAS_ROOT"
xcodegen generate
xcodebuild -project Atlas.xcodeproj -scheme AtlasPhone -configuration Debug -sdk iphonesimulator \
  -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath "$PHONE_BUILD" build \
  > /private/tmp/AtlasPhone-build.log 2>&1 || { tail -70 /private/tmp/AtlasPhone-build.log; exit 1; }
xcrun simctl boot "$DEVICE" 2>/dev/null || true
# Simulatorfenster ist optional; unter Xcode 27 übernimmt Device Hub bzw. Xcode die Anzeige.
open -b com.apple.iphonesimulator 2>/dev/null || true
xcrun simctl install "$DEVICE" "$PHONE_BUILD/Build/Products/Debug-iphonesimulator/Atlas.app"
xcrun simctl launch --terminate-running-process "$DEVICE" org.example.Atlas.iPhonePrototype "$@"
