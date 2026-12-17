#!/bin/bash
# --help und -h bei allen Befehlen: Exit 0, Hilfetext, keine Verbindung und kein Client-Aufruf
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
setup
export STUB_DB_ARGS="$T/db.args" STUB_SSH_LOG="$T/ssh.log"
mkdir -p "$T/tools/lib"
cp "$REPO/install.sh" "$T/tools/"
cp "$REPO/lib/shell-setup.sh" "$T/tools/lib/"

for script in exportDB importDB decryptDB sqlDB sendDB fetchDB configsDB initConfigDB backupAll install; do
    for flag in --help -h; do
        "$T/tools/$script.sh" "$flag" </dev/null >"$T/out" 2>&1; rc=$?
        ok "help: $script.sh $flag -> Exit 0 mit Nutzung" "[ $rc -eq 0 ] && grep -q 'Nutzung' $T/out"
    done
done

"$T/tools/sqlDB.sh" test "DELETE FROM pages" --help </dev/null >"$T/out" 2>&1
ok "help: --help hinter einem Statement führt nichts aus" "[ ! -s $T/db.args ] && [ ! -s $T/mysql-in.sql ]"
"$T/tools/exportDB.sh" test --help </dev/null >"$T/out" 2>&1
ok "help: --help hinter einer Umgebung exportiert nichts" "[ ! -e $T/sql-dumps ]"
ok "help: keine SSH-Verbindung" "[ ! -s $T/ssh.log ]"
rm -rf "$T"
exit $PASSFAIL
