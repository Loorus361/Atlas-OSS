#!/bin/bash
# Baut die iPhone-App für ein iPhone und aktualisiert die vorhandene Installation.
# Automatische Signierung (bezahlter Account): -allowProvisioningUpdates erneuert Profile, sie gelten ein Jahr.
# Das Update behält alle App-Daten (Fütterung, Medikamente, Gassi). Niemals zur Fehlerbehebung deinstallieren.
#   ./script/install_iphone.sh        → Atlas (echte Daten, iCloud Production)
#   ./script/install_iphone.sh beta   → Atlas Beta (eigener Speicher, iCloud Development; Issue #12)
set -euo pipefail
ATLAS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVICE="${ATLAS_DEVICE:?ATLAS_DEVICE muss gesetzt sein}"   # iPhone
case "${1:-}" in
  "")   CONFIG=Debug; NAME=Atlas ;;
  beta) CONFIG=Beta;  NAME="Atlas Beta" ;;
  *)    echo "Unbekannte Variante „$1“ (erlaubt: beta)."; exit 1 ;;
esac
BUILD="/private/tmp/AtlasPhone-device-build-$CONFIG"
LOG="/private/tmp/AtlasPhone-device-build-$CONFIG.log"
cd "$ATLAS_ROOT"
xcodegen generate
ATLAS_SCAN_FLAGS=()
if [[ "$CONFIG" == Beta ]]; then source script/beta_scan.sh AtlasPhone/AtlasPhoneBeta.entitlements; fi
xcodebuild -project Atlas.xcodeproj -scheme AtlasPhone -configuration "$CONFIG" -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD" ${ATLAS_SCAN_FLAGS[@]+"${ATLAS_SCAN_FLAGS[@]}"} -allowProvisioningUpdates build > "$LOG" 2>&1 \
  || { tail -60 "$LOG"; exit 1; }
xcrun devicectl device install app --device "$DEVICE" "$BUILD/Build/Products/$CONFIG-iphoneos/Atlas.app"
echo "$NAME auf dem iPhone aktualisiert. Beim ersten Gassi-Start fragt iOS nach dem Standort."
