#!/usr/bin/env bash
set -euo pipefail
ATLAS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
for tool in git python3; do
  command -v "$tool" >/dev/null || { echo "Fehlendes Werkzeug: $tool" >&2; exit 1; }
done
python3 -c 'import sys; assert sys.version_info >= (3, 11), "Python 3.11 oder neuer erforderlich"'
echo "Cloud-Prüfungen eingerichtet: ./script/cloud_check.sh"
if ! command -v swift >/dev/null; then
  echo "Swift fehlt. App-Build und Swift-Tests folgen am Mac mit Xcode 27 / Swift 6.4."
fi
