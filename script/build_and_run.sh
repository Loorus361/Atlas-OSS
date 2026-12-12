#!/bin/bash
set -euo pipefail
ATLAS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ATLAS_MODE=run
ATLAS_CONFIG=Debug
ATLAS_APP=Atlas
for arg in "$@"; do
  case "$arg" in
    --beta) ATLAS_CONFIG=Beta; ATLAS_APP="Atlas Beta" ;;
    run|--verify|--build-only|--check) ATLAS_MODE="$arg" ;;
    *) echo "Verwendung: $0 [--beta] [--verify|--build-only|--check]" >&2; exit 2 ;;
  esac
done
ATLAS_BUILD="/private/tmp/Atlas-build-$ATLAS_CONFIG"
cd "$ATLAS_ROOT"
xcodegen generate
ATLAS_SCAN_FLAGS=()
if [[ "$ATLAS_CONFIG" == Beta ]]; then source script/beta_scan.sh Atlas/AtlasBeta.entitlements; fi
# Signiert mit dem Entwicklerzertifikat (project.yml). Fehlt es (z. B. Agent ohne Schlüsselbund), unsigniert bauen:
# Ein unsignierter Build ist nur eine Kompilierprüfung; iCloud-Zugriff erfordert gültige Berechtigungen.
ATLAS_SIGNING=()
if [[ "$ATLAS_MODE" == --check ]]; then
  # Nur kompilieren, auch wenn ein neues Beta-Profil noch fehlt. Keine App in build/ ersetzen.
  ATLAS_SIGNING=(CODE_SIGNING_ALLOWED=NO)
elif ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
  if [[ "$ATLAS_CONFIG" == Beta && "$ATLAS_MODE" != --build-only ]]; then
    echo "Ohne Entwicklerzertifikat kann die iCloud-Beta nicht starten; --build-only erlaubt eine reine Kompilierprüfung." >&2
    exit 1
  fi
  echo "Kein Entwicklerzertifikat gefunden, baue unsigniert (kein iCloud-Nachweis)." >&2
  ATLAS_SIGNING=(CODE_SIGNING_ALLOWED=NO)
fi
# -allowProvisioningUpdates: iCloud und stille Mitteilungen brauchen ein automatisch verwaltetes Profil (#102).
xcodebuild -project Atlas.xcodeproj -scheme Atlas -configuration "$ATLAS_CONFIG" ${ATLAS_SCAN_FLAGS[@]+"${ATLAS_SCAN_FLAGS[@]}"} -allowProvisioningUpdates \
  -destination 'platform=macOS' -derivedDataPath "$ATLAS_BUILD" ${ATLAS_SIGNING[@]+"${ATLAS_SIGNING[@]}"} build \
  > /private/tmp/Atlas-build.log 2>&1 || { tail -70 /private/tmp/Atlas-build.log; exit 1; }
if [[ ${#ATLAS_SCAN_FLAGS[@]} -gt 0 ]]; then
  atlas_cleanup_scan_profile
  trap - EXIT
fi
# Do not remove build/ or local-data/: either may contain exports kept by Carlos.
if [[ "$ATLAS_MODE" == --check ]]; then exit 0; fi
if [[ "$ATLAS_MODE" != --build-only ]] && pgrep -x "$ATLAS_APP" >/dev/null; then
  pkill -TERM -x "$ATLAS_APP"
  for attempt in {1..30}; do
    if ! pgrep -x "$ATLAS_APP" >/dev/null; then break; fi
    sleep 0.1
  done
  if pgrep -x "$ATLAS_APP" >/dev/null; then echo "$ATLAS_APP ist noch geöffnet; Kopieren abgebrochen." >&2; exit 1; fi
fi
# Erst vollständig kopieren, dann genau dieses App-Paket austauschen. Direktes ditto
# über die alte App behält entfernte Ressourcen und macht dadurch die Signatur ungültig.
mkdir -p "$ATLAS_ROOT/build"
STAGE="$(mktemp -d "$ATLAS_ROOT/build/.atlas-install.XXXXXX")"
# Auch bei abgebrochenem Kopieren nur die eigene temporäre Kopie entfernen.
trap 'rm -rf -- "$STAGE/$ATLAS_APP.app"; rmdir "$STAGE" 2>/dev/null || true' EXIT
TARGET="$ATLAS_ROOT/build/$ATLAS_APP.app"
ditto "$ATLAS_BUILD/Build/Products/$ATLAS_CONFIG/$ATLAS_APP.app" "$STAGE/$ATLAS_APP.app"
if [[ ${#ATLAS_SIGNING[@]} == 0 ]]; then
  codesign --verify --deep --strict "$STAGE/$ATLAS_APP.app"
fi
if [[ -L "$TARGET" || ( -e "$TARGET" && ! -f "$TARGET/Contents/Info.plist" ) ]]; then
  echo "Unerwartetes Ziel $TARGET. Kopieren abgebrochen." >&2
  exit 1
fi
if [[ -d "$TARGET" ]]; then
  /usr/bin/swift - "$TARGET" "$STAGE/$ATLAS_APP.app" <<'SWIFT'
import Foundation
let target = URL(fileURLWithPath: CommandLine.arguments[1])
let replacement = URL(fileURLWithPath: CommandLine.arguments[2])
_ = try FileManager.default.replaceItemAt(target, withItemAt: replacement, options: .usingNewMetadataOnly)
SWIFT
else
  mv "$STAGE/$ATLAS_APP.app" "$TARGET"
fi
rmdir "$STAGE"
trap - EXIT
if [[ "$ATLAS_MODE" == --build-only ]]; then exit 0; fi
if [[ -n "${ATLAS_TEST_STORE:-}" ]]; then
  # Eigene Prüfspeicher immer explizit weitergeben; reguläre Prüfungen bleiben offline.
  ATLAS_OFFLINE=1
  ATLAS_EXTRA_ENV=()
  if [[ "$ATLAS_CONFIG" == Beta && "${ATLAS_NOTES_OFFLINE:-}" != 1 && "${ATLAS_BETA_CLOUD_TEST:-}" == 1 &&
        -n "${ATLAS_BETA_CLOUD_ZONE:-}" && "$ATLAS_BETA_CLOUD_ZONE" != Atlas ]]; then
    ATLAS_OFFLINE=0
    ATLAS_EXTRA_ENV=(--env "ATLAS_BETA_CLOUD_TEST=1" --env "ATLAS_BETA_CLOUD_ZONE=$ATLAS_BETA_CLOUD_ZONE")
  fi
  open -n "$ATLAS_ROOT/build/$ATLAS_APP.app" --env "ATLAS_TEST_STORE=$ATLAS_TEST_STORE" --env "ATLAS_NOTES_OFFLINE=$ATLAS_OFFLINE" ${ATLAS_EXTRA_ENV[@]+"${ATLAS_EXTRA_ENV[@]}"}
else
  open -n "$ATLAS_ROOT/build/$ATLAS_APP.app"
fi
if [[ "$ATLAS_MODE" == --verify ]]; then
  sleep 1
  pgrep -x "$ATLAS_APP" >/dev/null
fi
