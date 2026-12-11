#!/bin/bash
# Befüllt Atlas Beta auf iPhone neu (Issue #12). Ersetzt dabei den gesamten Beta-Datenstand.
#   ./script/beta_daten.sh kopie   → aktuelle Daten aus Atlas als Kopie übernehmen (Atlas wird nur gelesen)
#   ./script/beta_daten.sh leer    → Beta zurücksetzen, ohne Daten
# Richtung immer nur Atlas → Beta. In den Speicher von Atlas schreibt dieses Skript nie.
set -euo pipefail
DEVICE="${ATLAS_DEVICE:?ATLAS_DEVICE muss gesetzt sein}"   # iPhone
PROD=org.example.Atlas.iPhonePrototype
BETA=org.example.Atlas.iPhonePrototype.beta
STORES="Rosie/rosie Gassi/gassi Pflege/pflege Privat/privat Gesundheit/gesundheit"
MODE="${1:-}"
[ "$MODE" = kopie ] || [ "$MODE" = leer ] || { echo "Aufruf: $0 kopie|leer"; exit 1; }

WORK="$(mktemp -d /private/tmp/atlas-beta-daten.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
STAGE="$WORK/Application Support"
mkdir -p "$STAGE"
# Herkunftsvermerk; zugleich nötig, weil devicectl keine leeren Ordner überträgt.
echo "Atlas Beta, Datenstand „$MODE“ vom $(date '+%d.%m.%Y %H:%M')" > "$STAGE/beta-datenstand.txt"

json() { xcrun devicectl "$@" --device "$DEVICE" -q -j - 2>/dev/null; }
app_url() {
  json device info apps --bundle-id "$1" | python3 -c '
import json, sys
apps = json.load(sys.stdin)["result"]["apps"]
print(apps[0]["url"] if apps else "")'
}

BETA_URL="$(app_url "$BETA")"
[ -n "$BETA_URL" ] || { echo "Atlas Beta ist nicht installiert (./script/install_iphone.sh beta). Nichts geändert."; exit 1; }

if [ "$MODE" = kopie ]; then
  for store in $STORES; do
    dir="${store%/*}"; file="${store#*/}.sqlite"
    mkdir -p "$WORK/raw/$dir" "$STAGE/$dir"
    xcrun devicectl device copy from --device "$DEVICE" -q --domain-type appDataContainer --domain-identifier "$PROD" \
      --source "Library/Application Support/$dir/$file" --destination "$WORK/raw/$dir/$file"
    # Saubere Einzeldatei; die Prüfung fängt eine Kopie ab, die mitten in einem Schreibvorgang entstand.
    sqlite3 -readonly "$WORK/raw/$dir/$file" "VACUUM INTO '$STAGE/$dir/$file'"
    check="$(sqlite3 -readonly "$STAGE/$dir/$file" 'pragma integrity_check')"
    [ "$check" = ok ] || { echo "Kopie von $dir/$file ist fehlerhaft ($check). Beta unverändert."; exit 1; }
    echo "$dir/$file: $(du -h "$STAGE/$dir/$file" | cut -f1) übernommen"
  done
  # Bewusst nicht übernommen: gassi.sqlite.runtime (laufende Runde von Atlas) und Einstellungen wie Erinnerungen.
fi

# Beta beenden, damit sie die Dateien nicht gerade geöffnet hat.
for pid in $(json device info processes | python3 -c '
import json, sys
url = sys.argv[1]
for p in json.load(sys.stdin)["result"]["runningProcesses"]:
    if p.get("executable", "").startswith(url): print(p["processIdentifier"])' "$BETA_URL"); do
  xcrun devicectl device process terminate --device "$DEVICE" -q --pid "$pid" || true
done
sleep 1

# Vorhandenen Ordner ganz ersetzen; beim ersten Mal (Beta noch nie gestartet) gibt es ihn noch nicht.
REPLACE=false
xcrun devicectl device info files --device "$DEVICE" -q --domain-type appDataContainer --domain-identifier "$BETA" \
  --subdirectory "Library/Application Support" >/dev/null 2>&1 && REPLACE=true
xcrun devicectl device copy to --device "$DEVICE" -q --domain-type appDataContainer --domain-identifier "$BETA" \
  --source "$STAGE" --destination "Library/Application Support" --remove-existing-content "$REPLACE"
echo "Atlas Beta neu befüllt ($MODE). Atlas selbst ist unverändert."
