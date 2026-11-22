source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
umask 022
setup
X="$T/tools"; B="$T/mnt/backups"
conf() { printf 'BACKUP_DIR="%s"\n%s\n' "$B" "$1" > "$X/dbtools.conf"; }
urun() { rm -f "$T/stdout" "$T/stderr"; ( cd "$T/elsewhere" && "$X/backupAll.sh" "$@" </dev/null >"$T/stdout" 2>"$T/stderr" ); }
export STUB_MOUNTPOINT_LOG="$T/mp.log" STUB_CURL_LOG="$T/curl.log"
reset() { rm -rf "$T/mnt" "$STUB_MOUNTPOINT_LOG" "$STUB_CURL_LOG"; mkdir -p "$T/mnt"; }

# ===== BACKUP_MOUNTPOINT =====
reset; conf 'BACKUP_MOUNTPOINT="'"$T"'/mnt"'
STUB_MOUNTPOINTS="" urun --envs test; rc=$?
ok "Mountpoint gesetzt, kein Mountpoint: Abbruch, nichts geschrieben, Meldung" "[ $rc -eq 1 ] && grep -q 'kein Mountpoint' $T/stderr && [ ! -d $B ] && [ ! -e $B/.last-success ]"
STUB_MOUNTPOINTS="$T/mnt" urun --envs test; rc=$?
ok "Mountpoint gesetzt und echt (BACKUP_DIR ist Unterordner): Backup laeuft, still" "[ $rc -eq 0 ] && [ ! -s $T/stderr ] && ls $B/proj-test-*.sql.gz >/dev/null 2>&1"
reset; conf ''
STUB_MOUNTPOINTS="" urun --envs test; rc=$?
ok "Mountpoint nicht gesetzt: keine Pruefung, mountpoint wird nicht aufgerufen" "[ $rc -eq 0 ] && [ ! -e $STUB_MOUNTPOINT_LOG ]"
reset; conf 'BACKUP_MOUNTPOINT="mnt"'
urun --envs test; rc=$?
ok "Mountpoint relativ: Fehler in der dbtools.conf" "[ $rc -eq 1 ] && grep -q 'absoluter Pfad' $T/stderr"

# ===== .last-success =====
reset; conf ''
urun --envs test; rc=$?
ok "Erfolg: .last-success mit Zeitstempel, Lauf bleibt still" "[ $rc -eq 0 ] && grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$' $B/.last-success && [ ! -s $T/stderr ]"
echo alt > "$B/.last-success"
urun --envs test
ok "zweiter Erfolg ueberschreibt die Statusdatei" "! grep -q alt $B/.last-success"
echo alt > "$B/.last-success"
urun --envs test,gibtsnicht; rc=$?
ok "ein fehlgeschlagener Eintrag: Exit 1, .last-success unveraendert" "[ $rc -eq 1 ] && [ \"\$(cat $B/.last-success)\" = alt ]"
reset
urun --envs gibtsnicht
ok "alles fehlgeschlagen: keine .last-success" "[ ! -e $B/.last-success ]"
reset
urun --envs test --dry-run
ok "--dry-run schreibt keine .last-success" "[ ! -e $B/.last-success ]"

# ===== BACKUP_PING_URL =====
reset; conf 'BACKUP_PING_URL="https://ping.example/abc"'
urun --envs test; rc=$?
ok "Ping nach Erfolg: curl einmal mit URL und Timeout, Lauf still" "[ $rc -eq 0 ] && [ \"\$(wc -l < $STUB_CURL_LOG)\" -eq 1 ] && grep -q 'https://ping.example/abc' $STUB_CURL_LOG && grep -q -- '-m' $STUB_CURL_LOG && [ ! -s $T/stderr ]"
reset
urun --envs test,gibtsnicht; rc=$?
ok "kein Ping bei fehlgeschlagenem Eintrag" "[ $rc -eq 1 ] && [ ! -e $STUB_CURL_LOG ]"
reset
urun --envs test --dry-run
ok "kein Ping im --dry-run" "[ ! -e $STUB_CURL_LOG ]"
reset
STUB_CURL_FAIL=1 urun --envs test; rc=$?
ok "Ping-Fehler: Lauf bleibt erfolgreich (Exit 0), Meldung auf stderr, .last-success da" "[ $rc -eq 0 ] && grep -q 'Ping' $T/stderr && [ -e $B/.last-success ]"
reset; conf ''
urun --envs test
ok "ohne BACKUP_PING_URL: curl nie aufgerufen" "[ ! -e $STUB_CURL_LOG ]"
reset; conf 'BACKUP_PING_URL="-o /etc/x"'
urun --envs test; rc=$?
ok "ungueltige Ping-URL: Fehler, kein Dump" "[ $rc -eq 1 ] && grep -q 'BACKUP_PING_URL' $T/stderr && [ ! -d $B ]"
rm -rf "$T"; exit $PASSFAIL
