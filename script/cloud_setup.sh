#!/usr/bin/env bash
set -euo pipefail
ATLAS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
for tool in git python3 node npm; do
  command -v "$tool" >/dev/null || { echo "Fehlendes Werkzeug: $tool" >&2; exit 1; }
done
python3 -c 'import sys; assert sys.version_info >= (3, 11), "Python 3.11 oder neuer erforderlich"'
node -e 'if (Number(process.versions.node.split(".")[0]) < 20) throw new Error("Node 20 oder neuer erforderlich")'
ATLAS_NPM_CACHE="$(mktemp -d "${TMPDIR:-/tmp}/atlas-npm.XXXXXX")"
trap 'rm -rf "$ATLAS_NPM_CACHE"' EXIT
npm ci --cache "$ATLAS_NPM_CACHE" --prefix "$ATLAS_ROOT/script/cloud" --ignore-scripts --no-audit --no-fund
echo "Cloud-Prüfungen eingerichtet: ./script/cloud_check.sh"
if ! command -v swift >/dev/null; then
  echo "Swift fehlt. App-Build und Swift-Tests folgen am Mac mit Xcode 27 / Swift 6.4."
fi
