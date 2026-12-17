source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
setup
D="$T/sql-dumps"
export STUB_DB_ARGS="$T/db-args"
run() { ( cd "$T/elsewhere" && "$T/tools/exportDB.sh" test "$@" ); }
imp() { ( cd "$T/elsewhere" && "$T/tools/importDB.sh" "$@" ); }
reset() { rm -rf "$D" "$T/db-args" "$T/out" "$T/ddev-args"; }

reset; echo n | run --tables tt_content,sys_file_reference,sys_file >$T/out 2>&1; rc=$?
F=$(ls $D/proj-test-*Uhr-tabellen.sql.gz 2>/dev/null)
ok "--tables: Teil-Dump mit eigenem Namen, Exit 0" "[ $rc -eq 0 ] && [[ \"\$(basename '$F')\" =~ ^proj-test-[0-9]{4}(-[0-9]{2}){3}Uhr-tabellen\.sql\.gz$ ]]"
ok "--tables: Namen gehen hinter der DB an mysqldump" "grep -q -- '--opt n tt_content sys_file_reference sys_file$' $T/db-args"
echo n | run --tables pages >/dev/null 2>&1
echo n | run --tables pages >/dev/null 2>&1
ok "weitere Teil-Dumps in derselben Stunde: -2 und -3" "ls $D/*Uhr-tabellen-2.sql.gz $D/*Uhr-tabellen-3.sql.gz >/dev/null 2>&1 && [ \"\$(ls $D | wc -l)\" -eq 3 ]"
reset; echo n | run --tables=pages >$T/out 2>&1
ok "--tables=wert" "grep -q -- '--opt n pages$' $T/db-args"
reset; echo n | run >$T/out 2>&1
ok "ohne --tables: ganze DB" "grep -q -- '--opt n$' $T/db-args"
for bad in 'pages,,tt_content' 'pages;ls' 'pages tt_content' ''; do
    reset; echo n | run "--tables=$bad" >$T/out 2>&1; rc=$?
    ok "ungueltig '$bad': Abbruch vor mysqldump" "[ $rc -ne 0 ] && [ ! -e $T/db-args ] && [ ! -e $D ]"
done
reset; run --tables >$T/out 2>&1; rc=$?
ok "--tables ohne Wert: Fehler" "[ $rc -ne 0 ] && grep -q 'braucht Tabellennamen' $T/out"
reset; echo n | STUB_DUMP_FAIL=1 run --tables fehlt >$T/out 2>&1; rc=$?
ok "mysqldump scheitert: Exit 1, keine Datei" "[ $rc -eq 1 ] && [ -z \"\$(ls $D 2>/dev/null)\" ]"

# Import
reset; mkdir -p "$D"
P="$D/proj-test-2026-12-17-10Uhr-tabellen-2.sql.gz"
echo 'SELECT 1;' | gzip > "$P"
echo y | imp test "$P" >$T/out 2>&1; rc=$?
ok "Import ohne --patch: gesperrt, DB nicht angefasst" "[ $rc -ne 0 ] && grep -q 'Teil-Dump' $T/out && [ ! -e $T/db-args ]"
echo y | ( cd "$T/meinprojekt" && "$T/tools/importDB.sh" ddev "$P" ) >$T/out 2>&1; rc=$?
ok "Import nach ddev ohne --patch: gesperrt" "[ $rc -ne 0 ] && grep -q 'Teil-Dump' $T/out && [ ! -e $T/ddev-args ]"
imp test --latest </dev/null >$T/out 2>&1; rc=$?
ok "--latest findet keinen Teil-Dump" "[ $rc -ne 0 ] && grep -q 'Kein Dump' $T/out"
( cd "$T/meinprojekt" && "$T/tools/importDB.sh" ddev </dev/null ) >$T/out 2>&1; rc=$?
ok "ungefilterte ddev-Liste zeigt keinen Teil-Dump" "[ $rc -ne 0 ] && ! grep -q 'tabellen-' $T/out"
OLD="$D/proj-test.tabellen-2026-12-17-10-11-12.sql.gz"
cp "$P" "$OLD"
echo y | imp test "$OLD" >$T/out 2>&1; rc=$?
ok "fruehere Namensform bleibt gesperrt" "[ $rc -ne 0 ] && grep -q 'Teil-Dump' $T/out"
FULL="$D/proj-test-2026-12-16-10Uhr.sql.gz"
cp "$P" "$FULL"; touch -d '2026-12-16' "$FULL"
echo n | imp test --latest >$T/out 2>&1
ok "--latest nimmt den aelteren vollen Dump, nicht den neueren Teil-Dump" "grep -q 'Verwende Dump: $FULL' $T/out"
echo n | imp test "$P" --patch >$T/out 2>&1
ok "Import mit --patch kommt bis zur Sicherheitsabfrage" "grep -q 'werden auf der Datenbank' $T/out && ! grep -q 'Teil-Dump (nur' $T/out"

# ddev
reset; ( cd "$T/meinprojekt" && echo n | "$T/tools/exportDB.sh" ddev --tables pages,tt_content ) >$T/out 2>&1; rc=$?
F=$(ls $D/meinprojekt-ddev-*Uhr-tabellen.sql.gz 2>/dev/null)
ok "ddev --tables: mysqldump im Container, Teil-Dump" "[ $rc -eq 0 ] && [ -n '$F' ] && gunzip -c '$F' | grep -q ddev_part && [ \"\$(cat $T/ddev-args)\" = 'exec -s db mysqldump --opt db pages tt_content' ]"
reset; ( cd "$T/meinprojekt" && echo n | "$T/tools/exportDB.sh" ddev --tables pages --dry-run ) >$T/out 2>&1
ok "ddev --tables --dry-run: zeigt den Befehl" "grep -q 'ddev exec -s db mysqldump --opt db pages | sed' $T/out && [ ! -e $T/ddev-args ]"
rm -rf "$T"; exit $PASSFAIL
