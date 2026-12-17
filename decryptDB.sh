#!/bin/bash

# Kurzform für "importDB.sh decrypt": Dump nur entschlüsseln (und mit --gunzip entpacken).
# Nutzung: ./decryptDB.sh [dateiname] [--from quell-umgebung] [--latest] [--gunzip]

# Hilfe zuerst, bevor Configs gelesen oder Verbindungen geöffnet werden
for ARG in "$@"; do
    case "$ARG" in
        -h|--help)
            cat <<'HILFE'
db-decrypt: verschlüsselten Dump entschlüsseln (Kurzform für "db-import decrypt")

Nutzung:
  db-decrypt [datei] [optionen]

Ohne Datei erscheint eine Liste der Dumps. Das Ergebnis landet im aktuellen Ordner.

Optionen:
  --from <umgebung>    Liste auf die Dumps dieser Umgebung eingrenzen
  --latest             ohne Liste den neuesten Dump nehmen
  --gunzip             zusätzlich entpacken
  --configs            vorhandene Umgebungen anzeigen
  -h, --help           diese Hilfe

Beispiele:
  db-decrypt
  db-decrypt --from live --latest --gunzip
HILFE
            exit 0
            ;;
    esac
done

# Ordner des Skripts über den echten Pfad ermitteln (auch wenn es per Symlink aufgerufen wird)
SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

exec "${SCRIPT_DIR}/importDB.sh" decrypt "$@"
