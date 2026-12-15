source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
setup
export STUB_DB_ARGS="$T/db.args" STUB_SSH_LOG="$T/ssh.log"
S="$T/tools/sqlDB.sh"
printf 'DB_HOST="h"\nDB_USER="u"\nDB_PASS="geheim123"\nDB_NAME="n"\nPREFIX="proj-sql"\nDB_PORT="3310"\n' > "$T/tools/db_port.conf"
printf 'DB_HOST="egal"\nDB_USER="u"\nDB_PASS="p"\nDB_NAME="n"\nPREFIX="proj-tun"\nSSH_TUNNEL="srvalias"\n' > "$T/tools/db_tun.conf"

# --- Statement ---
export STUB_MYSQL_TABLES="a\tb"
"$S" test "SELECT 1" </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: Statement -> Exit 0, Ausgabe des Clients" "[ $rc -eq 0 ] && grep -q 'a' $T/out"
ok "sql: mysql mit Host, User, DB-Name und -e" "grep -q 'mysql -h h -u u n -e SELECT 1' $T/db.args"
ok "sql: Passwort nie als Argument" "! grep -q geheim123 $T/db.args && ! grep -q ' -p' $T/db.args"
unset STUB_MYSQL_TABLES

# --- Port ---
rm -f "$T/db.args"
"$S" port "SELECT 1" </dev/null >"$T/out" 2>&1
ok "sql: DB_PORT -> -P" "grep -q 'mysql -h h -P 3310 -u u n' $T/db.args"

# --- Datei und Stdin ---
printf 'SELECT 2;\n' > "$T/q.sql"
"$S" test --file "$T/q.sql" </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: --file wird an mysql gereicht" "[ $rc -eq 0 ] && grep -q 'SELECT 2' $T/mysql-in.sql"
"$S" test --file="$T/q.sql" </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: --file=datei geht auch" "[ $rc -eq 0 ]"
echo 'SHOW TABLES;' | "$S" test >"$T/out" 2>&1; rc=$?
ok "sql: Stdin wird an mysql gereicht" "[ $rc -eq 0 ] && grep -q 'SHOW TABLES' $T/mysql-in.sql"

# --- Fehler ---
"$S" test --file "$T/gibtsnicht.sql" </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: fehlende Datei -> Fehler" "[ $rc -ne 0 ] && grep -q 'gibt es nicht' $T/out"
"$S" test "SELECT 1" --file "$T/q.sql" </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: Statement plus --file -> Fehler" "[ $rc -ne 0 ] && grep -q 'nicht kombinieren' $T/out"
"$S" test --bogus </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: unbekannte Option -> Fehler" "[ $rc -ne 0 ] && grep -q 'Unbekannte Option' $T/out"
"$S" test a b </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: zu viele Parameter -> Fehler" "[ $rc -ne 0 ] && grep -q 'Zu viele' $T/out"
"$S" gibtsnicht "SELECT 1" </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: unbekannte Umgebung -> Fehler mit Suchorten" "[ $rc -ne 0 ] && grep -q 'nicht gefunden' $T/out"
"$S" </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: ohne Umgebung -> Hilfe mit Umgebungsliste" "[ $rc -ne 0 ] && grep -q 'Nutzung' $T/out && grep -q 'test' $T/out"
"$S" --configs </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: --configs zeigt Umgebungen ohne Passwort" "[ $rc -eq 0 ] && grep -q 'test' $T/out && ! grep -q geheim123 $T/out"
STUB_MYSQL_FAIL=1 STUB_MYSQL_QUERY_FAIL=1 "$S" test "SELECT 1" </dev/null >"$T/out" 2>&1; rc=$?
ok "sql: Fehler von mysql wird als Exit-Code durchgereicht" "[ $rc -ne 0 ]"

# --- Tunnel ---
rm -f "$T/db.args" "$T/ssh.log"
"$S" tun "SELECT 1" </dev/null >"$T/out" 2>&1
ok "sql: Tunnel -> 127.0.0.1:3307, am Ende geschlossen" "grep -q 'mysql -h 127.0.0.1 -P 3307 ' $T/db.args && grep -q 'TUNNEL-EXIT' $T/ssh.log"
rm -rf "$T"
exit $PASSFAIL
