#!/usr/bin/env bash
set -euo pipefail
ATLAS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ATLAS_ROOT"
export ATLAS_NOTES_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1

echo "Python: Gassi-Import mit erfundenen Daten"
(cd script/gassi-import && python3 -m unittest)

echo "Syntax: versionierte Shell-, Python- und JSON-Dateien"
python3 - <<'PY'
import ast
import json
import pathlib
import subprocess

for name in subprocess.check_output(["git", "ls-files", "-z"]).decode().split("\0"):
    path = pathlib.Path(name)
    if not path.is_file():
        continue
    if path.suffix == ".sh":
        subprocess.run(["bash", "-n", str(path)], check=True)
    elif path.suffix == ".py":
        ast.parse(path.read_text(), filename=name)
    elif path.suffix == ".json":
        json.loads(path.read_text())
PY

echo "SQL: Notizen, Gassi-Herkunft (008), Migration und Rollenrechte in flüchtiger PGlite-Datenbank"
ATLAS_PGLITE="$ATLAS_ROOT/script/cloud/node_modules/@electric-sql/pglite"
if [[ ! -d "$ATLAS_PGLITE" ]]; then
  echo "SQL-Testabhängigkeit fehlt. Zuerst ./script/cloud_setup.sh ausführen." >&2
  exit 1
fi
node server/notes-pilot/verify-note-tags.mjs "$ATLAS_PGLITE"
node server/notes-pilot/verify-gassi-nachtrag.mjs "$ATLAS_PGLITE"
git diff --check
echo "Cloud-Prüfungen bestanden. UNGEBAUT: kein Xcode-/SwiftUI-Build, kein Geräteabgleich."
