# Gemeinsame Testhilfen, wird von den test_*.sh per source geladen.
# Die Tests brauchen keine echte Datenbank: mysql, mysqldump und ddev werden durch Stubs
# sowie ssh und scp (gegen einen Ordner $T/remote als Server-Home) aus tests/stubs ersetzt, gearbeitet wird in einem Wegwerf-Ordner.

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$TESTS_DIR")"
STUBS="$TESTS_DIR/stubs"
PASSFAIL=0

# Wegwerf-Umgebung anlegen: $T/tools (Kopie der Skripte samt Test-Configs),
# $T/elsewhere (fremder Arbeitsordner), $T/sql-dumps (Standard-Dump-Ordner)
setup() {
    T=$(mktemp -d "${TMPDIR:-/tmp}/dbtools-test.XXXXXX")
    mkdir -p "$T/tools" "$T/elsewhere"
    cp "$REPO/exportDB.sh" "$REPO/importDB.sh" "$REPO/decryptDB.sh" "$REPO/backupAll.sh" "$REPO/sqlDB.sh" "$REPO/sendDB.sh" "$REPO/fetchDB.sh" "$REPO/configsDB.sh" "$REPO/initConfigDB.sh" "$REPO/dbtools-lib.sh" "$REPO/dbtools-completion.sh" "$T/tools/"
    printf 'DB_HOST="h"\nDB_USER="u"\nDB_PASS="p"\nDB_NAME="n"\nPREFIX="proj-test"\n' > "$T/tools/db_test.conf"
    printf 'DB_HOST="h"\nDB_USER="u"\nDB_PASS="p"\nDB_NAME="n2"\nPREFIX="proj-other"\n' > "$T/tools/db_other.conf"
    # DDEV-Projekt-Root fuer den ddev-Export (Ordnername ergibt den PREFIX)
    mkdir -p "$T/meinprojekt/.ddev" "$T/meinprojekt/public"
    touch "$T/meinprojekt/.ddev/config.yaml"
    # Standard-Dump-Ordner ist $HOME/sql-dumps: HOME in den Wegwerf-Ordner legen, damit die
    # Tests nie im echten Home schreiben
    export HOME="$T"
    export PATH="$STUBS:$PATH"
    export STUB_MYSQL_OUT="$T/mysql-in.sql" STUB_MYSQL_QUERIES="$T/mysql-queries"
    export STUB_REMOTE="$T/remote"; mkdir -p "$STUB_REMOTE"
    export STUB_DDEV_OUT="$T/ddev-in.sql" STUB_DDEV_ARGS="$T/ddev-args"
    unset STUB_ID_U STUB_STAT_MAP STUB_RUNUSER_LOG STUB_DUMP_FAIL STUB_DUMP_FAIL_DB STUB_DUMP_SLEEP STUB_MYSQL_FAIL STUB_MYSQL_QUERY_FAIL STUB_MYSQL_QUERY_FAIL_AT STUB_MYSQL_TABLES STUB_MYSQL_TABLES_LATER STUB_DDEV_FAIL
}

# ok "Beschreibung" "Bedingung": Bedingung per eval auswerten und Ergebnis ausgeben
ok() {
    if eval "$2"; then
        echo "PASS: $1"
    else
        echo "FAIL: $1"
        PASSFAIL=1
    fi
}
