#!/usr/bin/env bash
set -euo pipefail
ATLAS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ATLAS_ROOT"
export ATLAS_NOTES_OFFLINE=1
export PYTHONDONTWRITEBYTECODE=1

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

git diff --check
echo "Cloud-Prüfungen bestanden. UNGEBAUT: kein Xcode-/SwiftUI-Build, kein Geräteabgleich."
