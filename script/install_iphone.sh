#!/bin/bash
# Baut die iPhone-App für ein iPhone und aktualisiert die vorhandene Installation.
# Das Update behält alle App-Daten (Fütterung, Medikamente, Notizen, Gassi). Niemals zur Fehlerbehebung deinstallieren.
set -euo pipefail
ATLAS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVICE="${ATLAS_DEVICE:?ATLAS_DEVICE muss gesetzt sein}"   # iPhone
BUILD="/private/tmp/AtlasPhone-device-build"
cd "$ATLAS_ROOT"
# Ohne Serverzugang liefe die App auf iPhone nur lokal („Server nicht eingerichtet“). Die Datei liegt nicht in Git;
# in einem Worktree aus dem Hauptordner kopieren.
[ -f config/AtlasServer.local.xcconfig ] || {
  echo "config/AtlasServer.local.xcconfig fehlt (z. B. aus dem Hauptordner kopieren). Abbruch, nichts installiert."; exit 1; }
xcodegen generate
xcodebuild -project Atlas.xcodeproj -scheme AtlasPhone -configuration Debug -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD" -allowProvisioningUpdates build > /private/tmp/AtlasPhone-device-build.log 2>&1 \
  || { tail -60 /private/tmp/AtlasPhone-device-build.log; exit 1; }
xcrun devicectl device install app --device "$DEVICE" "$BUILD/Build/Products/Debug-iphoneos/Atlas.app"
echo "Atlas auf dem iPhone aktualisiert. Beim ersten Gassi-Start fragt iOS nach dem Standort."
