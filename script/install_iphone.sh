#!/bin/bash
# Baut die iPhone-App für ein iPhone und aktualisiert die vorhandene Installation.
# Automatische Signierung (bezahlter Account): -allowProvisioningUpdates erneuert Profile, sie gelten ein Jahr.
# Das Update behält alle App-Daten (Fütterung, Medikamente, Notizen, Gassi). Niemals zur Fehlerbehebung deinstallieren.
#   ./script/install_iphone.sh        → Atlas (echte Daten, Serverabgleich)
#   ./script/install_iphone.sh beta   → Atlas Beta (eigener Speicher, ohne Server; Issue #12)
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
# Ohne Serverzugang liefe Atlas auf iPhone nur lokal („Server nicht eingerichtet“). Die Datei liegt nicht in Git;
# in einem Worktree aus dem Hauptordner kopieren. Die Beta braucht sie nicht, sie hat bewusst keinen Server.
[ "$CONFIG" = Beta ] || [ -f config/AtlasServer.local.xcconfig ] || {
  echo "config/AtlasServer.local.xcconfig fehlt (z. B. aus dem Hauptordner kopieren). Abbruch, nichts installiert."; exit 1; }
xcodegen generate
xcodebuild -project Atlas.xcodeproj -scheme AtlasPhone -configuration "$CONFIG" -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD" -allowProvisioningUpdates build > "$LOG" 2>&1 \
  || { tail -60 "$LOG"; exit 1; }
xcrun devicectl device install app --device "$DEVICE" "$BUILD/Build/Products/$CONFIG-iphoneos/Atlas.app"
echo "$NAME auf dem iPhone aktualisiert. Beim ersten Gassi-Start fragt iOS nach dem Standort."
