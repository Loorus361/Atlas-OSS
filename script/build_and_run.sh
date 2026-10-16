#!/bin/bash
set -euo pipefail
ATLAS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ATLAS_BUILD="/private/tmp/Atlas-build"
ATLAS_MODE="${1:-run}"
case "$ATLAS_MODE" in
  run|--verify|--build-only) ;;
  *) echo "Verwendung: $0 [--verify|--build-only]" >&2; exit 2 ;;
esac
cd "$ATLAS_ROOT"
xcodegen generate
# Signiert mit dem Entwicklerzertifikat (project.yml). Fehlt es (z. B. Agent ohne Schlüsselbund), unsigniert bauen:
# Die App läuft gleich, der Schlüsselbund fragt dann nur wieder nach.
ATLAS_SIGNING=()
if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
  echo "Kein Entwicklerzertifikat gefunden, baue unsigniert." >&2
  ATLAS_SIGNING=(CODE_SIGNING_ALLOWED=NO)
fi
xcodebuild -project Atlas.xcodeproj -scheme Atlas -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$ATLAS_BUILD" ${ATLAS_SIGNING[@]+"${ATLAS_SIGNING[@]}"} build \
  > /private/tmp/Atlas-build.log 2>&1 || { tail -70 /private/tmp/Atlas-build.log; exit 1; }
# Do not remove build/ or local-data/: either may contain exports kept by Carlos.
if pgrep -x Atlas >/dev/null; then
  pkill -TERM -x Atlas
  for attempt in {1..30}; do
    if ! pgrep -x Atlas >/dev/null; then break; fi
    sleep 0.1
  done
  if pgrep -x Atlas >/dev/null; then echo "Atlas ist noch geöffnet; Kopieren abgebrochen." >&2; exit 1; fi
fi
ditto "$ATLAS_BUILD/Build/Products/Debug/Atlas.app" "$ATLAS_ROOT/build/Atlas.app"
if [[ "$ATLAS_MODE" == --build-only ]]; then exit 0; fi
if [[ -n "${ATLAS_TEST_STORE:-}" ]]; then
  open -n "$ATLAS_ROOT/build/Atlas.app" --env "ATLAS_TEST_STORE=$ATLAS_TEST_STORE" --env "ATLAS_NOTES_OFFLINE=1"
else
  open -n "$ATLAS_ROOT/build/Atlas.app"
fi
if [[ "$ATLAS_MODE" == --verify ]]; then
  sleep 1
  pgrep -x Atlas >/dev/null
fi
