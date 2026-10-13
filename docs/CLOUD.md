# Atlas in der Cloud

Die Linux-Umgebung dient Codearbeit und isolierten Prüfungen. App-Builds, SwiftUI-Vorschauen und die
Installation von Atlas Beta bleiben bei Xcode 27 / Swift 6.4 auf dem Mac. Die vorhandene Mac-Run-Aktion
in `.codex/environments/environment.toml` bleibt dafür erhalten.

## Einrichtung

In der Cloud-Konfiguration `Loorus361/Atlas-OSS` als Repository verbinden. Im Repository-Verzeichnis als
Setup-Befehl `./script/cloud_setup.sh` und als Prüfaktion `./script/cloud_check.sh` hinterlegen.
Das Setup benötigt Git, Python ≥ 3.11 und Node ≥ 20 mit npm. Es installiert ausschließlich die im
Lockfile festgelegte PGlite-Testabhängigkeit. Wiederholte Aufrufe sind möglich.

Die aktuelle Basisumgebung enthält Python 3.12 und Node 24. Für das Setup werden GitHub (Checkout)
und die npm-Registry (Testabhängigkeit) benötigt. Die Prüfaktion selbst benötigt keinen Netzzugang.
Produktionszugänge, SSH-Schlüssel, `*.local.xcconfig` und private Importdateien sind nicht erforderlich.

## Prüfungen

- Python-Tests der Gassi-Übernahme mit erfundenen Daten.
- Syntax der versionierten Shell-, Python- und JSON-Dateien; Whitespace-Fehler im Diff.
- Notizen-Migrationen 001, 002 und 007 samt Konflikten, Papierkorb und Rollenrechten in einer flüchtigen
  PGlite-Datenbank. Das bestätigt keinen HTTP-, Realtime- oder Geräteabgleich und nicht alle Servermigrationen.

`ATLAS_NOTES_OFFLINE=1` ist während der Prüfaktion gesetzt. Es werden keine Server-Skripte gestartet,
keine Produktionsdaten kopiert und keine Migrationen auf example-host ausgeführt.

## Swift und Übergabe an den Mac

`Package.swift` verlangt Swift-Tools 6.4. Eine Linux-Toolchain ist optional; ihre Installation allein
belegt weder die Linux-Kompatibilität aller Pakete noch einen App-Build. Deployment Targets und
Apple-Funktionen werden für Cloud-Prüfungen nicht abgesenkt oder entfernt.

PRs aus der Cloud nennen die tatsächlich ausgeführten Prüfungen und **„Ungebaut: Xcode erforderlich“**.
Am Mac folgen die betroffenen Swift-Tests, `./script/build_and_run.sh --build-only` und gegebenenfalls
`./script/install_iphone.sh beta`. Bedienprüfungen verwenden die in `AGENTS.md` festgelegten isolierten
Datenpfade; iPhone-Bedienprüfungen übernimmt Carlos in Atlas Beta.
