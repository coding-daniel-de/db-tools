#!/bin/bash
# SQL auf einer Datenbank-Umgebung ausführen, mit den Zugangsdaten aus db_<umgebung>.conf (inkl. SSH-Tunnel).
# Ohne Statement: interaktive mysql-Shell. Es gibt keine Schreibsperre und keine Protokollierung (Entscheidung).
# Nutzung: sqlDB.sh <umgebung> [statement] [--file datei.sql] [--configs]

# Hilfe zuerst, bevor Configs gelesen oder Verbindungen geöffnet werden
for ARG in "$@"; do
    case "$ARG" in
        -h|--help)
            cat <<'HILFE'
db-sql: SQL auf einer Datenbank-Umgebung ausführen

Nutzung:
  db-sql <umgebung> [statement] [optionen]

Ohne Statement und ohne --file öffnet sich die interaktive mysql-Shell.
Keine Schreibsperre: Was du eingibst, läuft sofort.

Optionen:
  --file <datei.sql>   Statements aus dieser Datei ausführen
  --configs            vorhandene Umgebungen anzeigen
  -h, --help           diese Hilfe

Beispiele:
  db-sql live
  db-sql live "SELECT COUNT(*) FROM pages"
  db-sql dev --file aenderung.sql
  echo "SHOW TABLES" | db-sql dev
HILFE
            exit 0
            ;;
    esac
done

# Optionen (--...) an beliebiger Stelle herausnehmen, danach gelten nur noch die Positionsparameter
SQL_FILE=""
SHOW_CONFIGS=0
POSITIONAL=()
while [ $# -gt 0 ]; do
    case "$1" in
        --configs)
            SHOW_CONFIGS=1
            ;;
        --file|--file=*)
            if [ "$1" = "--file" ]; then
                VALUE="$2"
                [ $# -ge 2 ] && shift
            else
                VALUE="${1#--file=}"
            fi
            if [ -z "$VALUE" ] || [[ "$VALUE" == --* ]]; then
                echo "Fehler: --file braucht einen Dateinamen (z. B. --file patch.sql)!"
                exit 1
            fi
            SQL_FILE="$VALUE"
            ;;
        --*)
            echo "Fehler: Unbekannte Option '${1}'!"
            exit 1
            ;;
        *)
            POSITIONAL+=("$1")
            ;;
    esac
    shift
done
set -- "${POSITIONAL[@]}"

# Ordner dieses Skripts ermitteln, damit der Aufruf aus jedem Ordner (und per Symlink) funktioniert
SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
source "${SCRIPT_DIR}/dbtools-lib.sh" || exit 1

# --configs: die Datenbank-Umgebungen zeigen, die dieser Befehl annimmt
if [ "$SHOW_CONFIGS" -eq 1 ]; then
    print_configs db
    exit 0
fi

if [ -z "$1" ]; then
    echo "Fehler: Bitte gib die Umgebung an!"
    echo "Nutzung: $0 <umgebung> [statement] [--file datei.sql] [--configs]"
    echo "Beispiel: $0 live                          (interaktive mysql-Shell)"
    echo "Beispiel: $0 live \"SELECT COUNT(*) FROM pages\"   (ein Statement ausführen)"
    echo "Beispiel: $0 live --file aenderung.sql     (Datei ausführen)"
    echo "Beispiel: echo \"SHOW TABLES\" | $0 live    (Statements von der Standardeingabe)"
    echo "Beispiel: $0 --configs                     (vorhandene Umgebungen anzeigen)"
    echo
    print_configs db
    exit 1
fi

if [ $# -gt 2 ]; then
    echo "Fehler: Zu viele Parameter ('${3}')! Erlaubt sind die Umgebung und optional ein Statement in Anführungszeichen."
    exit 1
fi

if [ -n "$2" ] && [ -n "$SQL_FILE" ]; then
    echo "Fehler: Statement und --file lassen sich nicht kombinieren!"
    exit 1
fi

if [ -n "$SQL_FILE" ] && [ ! -f "$SQL_FILE" ]; then
    echo "Fehler: Die Datei '${SQL_FILE}' gibt es nicht!"
    exit 1
fi

ENV=$1
CONF_FILE=$(find_conf "db_${ENV}.conf")
if [ -z "$CONF_FILE" ]; then
    echo "Fehler: Konfigurationsdatei 'db_${ENV}.conf' wurde nicht gefunden (gesucht in $(conf_search_text))!"
    exit 1
fi

if ! command -v mysql >/dev/null 2>&1; then
    echo "Fehler: Der mysql-Client wird benötigt, ist aber nicht installiert!"
    exit 1
fi

# Konfiguration einlesen (öffnet bei Bedarf den SSH-Tunnel, der am Ende per EXIT-Trap schließt)
load_db_conf "$CONF_FILE" || exit 1

# Passwort sicher bereitstellen (nie als Argument, sonst per ps sichtbar)
export MYSQL_PWD="$DB_PASS"

MYSQL_CMD=(mysql -h "$DB_HOST" "${DB_PORT_ARGS[@]}" -u "$DB_USER")

# Ausgabe als Tabelle, wenn sie im Terminal landet (mysql tut das von sich aus nur in der interaktiven Shell)
[ -t 1 ] && MYSQL_CMD+=(-t)

MYSQL_CMD+=("$DB_NAME")

if [ -n "$2" ]; then
    "${MYSQL_CMD[@]}" -e "$2"
elif [ -n "$SQL_FILE" ]; then
    "${MYSQL_CMD[@]}" < "$SQL_FILE"
else
    # Terminal: interaktive Shell, sonst liest mysql die Statements von der Standardeingabe
    "${MYSQL_CMD[@]}"
fi
RC=$?
unset MYSQL_PWD
exit $RC
