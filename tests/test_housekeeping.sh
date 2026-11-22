source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
umask 022
setup
X="$T/tools"; B="$T/backups"
# Umgebungen test (PREFIX proj-test) und other (PREFIX proj-other) liegen in $X (Config-Suche)
printf '' > "$X/dbtools.conf"
conf() { printf 'BACKUP_DIR="%s"\n%s\n' "$B" "$1" > "$X/dbtools.conf"; }
urun() { rm -f "$T/stdout" "$T/stderr"; ( cd "$T/elsewhere" && "$X/backupAll.sh" "$@" </dev/null >"$T/stdout" 2>"$T/stderr" ); }

# Taegliche Dumps (02 Uhr) von $2 bis $3 (Datum JJJJ-MM-TT) mit Praefix $1 in $B. mtime absichtlich "jetzt":
# das Datum muss aus dem Namen kommen.
mkdumps() {
    local d="$2"
    mkdir -p "$B"
    while [ "$(date -d "$d" +%s)" -le "$(date -d "$3" +%s)" ]; do
        : > "$B/$1-$d-02Uhr.sql.gz"
        d=$(date -d "$d + 1 day" +%F)
    done
}
# Verbleibende Daten (JJJJ-MM-TT) der Dumps mit Praefix $1 nach einem Lauf, in einer Zeile
left() { ls "$B" | sed -n "s/^$1-\([0-9-]\{10\}\)-[0-9][0-9]Uhr\.sql\.gz$/\1/p" | sort | paste -sd' '; }
reset() { rm -rf "$B"; mkdumps proj-test 2026-06-01 2026-09-30; }

# ===== Ohne KEEP_*: nichts wird geloescht =====
reset; conf ''
n0=$(ls "$B" | wc -l)
urun --envs test; rc=$?
ok "ohne KEEP_*: nichts geloescht (alte Dumps bleiben, neuer kommt dazu)" "[ $rc -eq 0 ] && [ $(ls $B | wc -l) -eq $((n0 + 1)) ]"
ok "ohne KEEP_*: still" "[ ! -s $T/stdout ] && [ ! -s $T/stderr ]"
conf 'KEEP_DAILY=0
KEEP_WEEKLY=""
KEEP_LAST=0'
urun --envs test
ok "alle KEEP_* leer oder 0: nichts geloescht" "[ $(ls $B | wc -l) -eq $((n0 + 1)) ]"

# ===== Regeln einzeln (--dry-run, Daten 2026-06-01 bis 2026-09-30, Mittwoch) =====
dry() { reset; conf "$1"; urun --envs test --dry-run; rc=$?; }
rest() { # Verbleibende Daten = alle minus die genannten
    local gone; gone=$(sed -n 's/^würde löschen: .*proj-test-\([0-9-]\{10\}\)-.*/\1/p' "$T/stdout" | sort)
    comm -23 <(left proj-test | tr ' ' '\n') <(printf '%s\n' "$gone") | paste -sd' '
}
dry 'KEEP_DAILY=3'
ok "KEEP_DAILY=3: die 3 neuesten Tage" "[ '$(rest)' = '2026-09-28 2026-09-29 2026-09-30' ]"
dry 'KEEP_WEEKLY=2'
ok "KEEP_WEEKLY=2: neuester Dump der 2 juengsten ISO-Wochen" "[ '$(rest)' = '2026-09-27 2026-09-30' ]"
dry 'KEEP_MONTHLY=2'
ok "KEEP_MONTHLY=2: neuester Dump der 2 juengsten Monate" "[ '$(rest)' = '2026-08-31 2026-09-30' ]"
dry 'KEEP_YEARLY=1'
ok "KEEP_YEARLY=1: neuester Dump des Jahres" "[ '$(rest)' = '2026-09-30' ]"
dry 'KEEP_LAST=2'
ok "KEEP_LAST=2: die 2 neuesten" "[ '$(rest)' = '2026-09-29 2026-09-30' ]"
dry 'KEEP_DAILY=2
KEEP_WEEKLY=2
KEEP_MONTHLY=3'
ok "kombiniert: ein Dump bleibt, wenn eine Regel ihn waehlt" "[ '$(rest)' = '2026-07-31 2026-08-31 2026-09-27 2026-09-29 2026-09-30' ]"
ok "dry-run: nichts geloescht, Dateien genannt" "[ $rc -eq 0 ] && [ $(left proj-test | wc -w) -eq 122 ] && grep -q 'würde löschen: $B/proj-test-2026-06-01-02Uhr.sql.gz' $T/stdout && grep -q 'Trockenlauf: 117 Datei' $T/stdout"
ok "dry-run: kein Export (kein neuer Dump)" "[ \$(ls $B | wc -l) -eq 122 ]"
dry ''
ok "dry-run ohne KEEP_*: Hinweis, nichts zu loeschen" "[ $rc -eq 0 ] && grep -q 'Housekeeping ist aus' $T/stdout && grep -q '0 Datei' $T/stdout"

# ===== Luecke: es zaehlen Zeitraeume mit Backups =====
rm -rf "$B"; mkdumps proj-test 2026-09-01 2026-09-10; mkdumps proj-test 2026-09-29 2026-09-30
conf 'KEEP_DAILY=3'; urun --envs test --dry-run
ok "Luecke von 18 Tagen: keine zusaetzlichen Staende geloescht (3 Tage mit Backup bleiben)" "[ '$(rest)' = '2026-09-10 2026-09-29 2026-09-30' ]"
conf 'KEEP_WEEKLY=3'; urun --envs test --dry-run
ok "Luecke: Wochen ohne Backup zaehlen nicht mit" "[ '$(rest)' = '2026-09-06 2026-09-10 2026-09-30' ]"

# ===== Neuester Dump bleibt immer =====
rm -rf "$B"; mkdumps proj-test 2020-01-01 2020-03-01
conf 'KEEP_DAILY=1'; urun --envs test --dry-run
ok "nur alte Dateien, KEEP_DAILY=1: der neueste Dump bleibt" "[ '$(rest)' = '2020-03-01' ]"
conf 'KEEP_YEARLY=1'; urun --envs test --dry-run
ok "Datum aus dem Namen, nicht aus mtime (mtime ist heute)" "[ '$(rest)' = '2020-03-01' ]"

# ===== Echter Lauf, Fehlschlag, Fremdes =====
rm -rf "$B"; mkdumps proj-test 2020-01-01 2020-01-05
conf 'KEEP_DAILY=1'
STUB_DUMP_FAIL=1 urun --envs test; rc=$?
ok "fehlgeschlagener Dump: Exit 1 und fuer die Umgebung nichts geloescht" "[ $rc -eq 1 ] && [ \$(left proj-test | wc -w) -eq 5 ]"
urun --envs test; rc=$?
ok "erfolgreicher Dump: alte Staende weg, neuer Dump bleibt, still" "[ $rc -eq 0 ] && [ \$(left proj-test | wc -w) -eq 1 ] && [ ! -s $T/stdout ] && [ ! -s $T/stderr ]"

rm -rf "$B"; mkdumps proj-test 2020-01-01 2020-01-03; mkdumps proj-other 2020-01-01 2020-01-03
: > "$B/notizen.txt"; : > "$B/proj-test-2020-01-01-02Uhr.sql"; : > "$B/proj-test-extra-2020-01-01-02Uhr.sql.gz"
: > "$B/proj-test-2020-13-45-02Uhr.sql.gz"; : > "$B/proj-test-2020-01-01-27Uhr.sql.gz"; : > "$B/proj-test-2020-01-01-02Uhr.sql.gz.bak"
mkdir "$B/proj-test-2020-01-02-03Uhr.sql.gz.d"; ln -s notizen.txt "$B/proj-test-2020-01-04-02Uhr.sql.gz"
conf 'KEEP_LAST=1'; urun --envs test; rc=$?
ok "eigene alte Dumps der Umgebung geloescht (nur der neue bleibt, Symlink zaehlt nicht)" "[ $rc -eq 0 ] && [ \$(find $B -maxdepth 1 -type f -name 'proj-test-20*Uhr.sql.gz' | wc -l) -eq 3 ]"
ok "Dumps anderer Umgebung bleiben" "[ \$(left proj-other | wc -w) -eq 3 ]"
ok "fremde Dateien, falsche Endungen, ungueltige Daten, Ordner, Symlinks bleiben" "[ -f $B/notizen.txt ] && [ -f $B/proj-test-2020-01-01-02Uhr.sql ] && [ -f $B/proj-test-extra-2020-01-01-02Uhr.sql.gz ] && [ -f $B/proj-test-2020-13-45-02Uhr.sql.gz ] && [ -f $B/proj-test-2020-01-01-27Uhr.sql.gz ] && [ -f $B/proj-test-2020-01-01-02Uhr.sql.gz.bak ] && [ -d $B/proj-test-2020-01-02-03Uhr.sql.gz.d ] && [ -L $B/proj-test-2020-01-04-02Uhr.sql.gz ]"

# Pro Umgebung gerechnet: beide Umgebungen in einem Lauf, jede behaelt ihre 1 neueste
rm -rf "$B"; mkdumps proj-test 2020-01-01 2020-01-03; mkdumps proj-other 2020-01-01 2020-01-03
conf 'KEEP_LAST=1'; urun --envs test,other
ok "live und dev zaehlen nicht zusammen: je Umgebung 1 (neuer Dump)" "[ \$(left proj-test | wc -w) -eq 1 ] && [ \$(left proj-other | wc -w) -eq 1 ]"

# ===== Liste: Schluessel, Vorrang, keep=none =====
reset; conf 'KEEP_DAILY=3
KEEP_WEEKLY=2'
printf '%s test keep_daily=1\n' "$X" > "$T/k.list"
urun --list "$T/k.list" --dry-run
ok "keep_daily in der Liste ueberschreibt nur diesen Wert (weekly aus der Conf bleibt)" "[ '$(rest)' = '2026-09-27 2026-09-30' ]"
printf '%s test keep=none\n' "$X" > "$T/k.list"
urun --list "$T/k.list" --dry-run
ok "keep=none: Housekeeping fuer den Eintrag aus" "grep -q 'Housekeeping ist aus' $T/stdout && ! grep -q 'würde löschen' $T/stdout"
conf 'KEEP_DAILY=3'
printf '%s test keep_daily=0\n' "$X" > "$T/k.list"
urun --list "$T/k.list" --dry-run
ok "keep_daily=0 in der Liste schaltet die Regel aus" "grep -q 'Housekeeping ist aus' $T/stdout"
conf ''
printf '%s test keep_last=2\n' "$X" > "$T/k.list"
urun --list "$T/k.list" --dry-run
ok "Liste schaltet Housekeeping ein, auch wenn die Conf nichts setzt" "[ '$(rest)' = '2026-09-29 2026-09-30' ]"
printf '%s test keep_daily=abc\n' "$X" > "$T/k.list"; urun --list "$T/k.list"; rc=$?
ok "keep_daily=abc in der Liste: Fehler mit Zeilennummer" "[ $rc -eq 1 ] && grep -q 'Zeile 1.*keep_daily' $T/stderr"
printf '%s test keep=all\n' "$X" > "$T/k.list"; urun --list "$T/k.list"; rc=$?
ok "keep=all: Fehler (nur none erlaubt)" "[ $rc -eq 1 ] && grep -q 'Zeile 1.*keep' $T/stderr"
conf 'KEEP_DAILY=viele'; urun --envs test; rc=$?
ok "KEEP_DAILY=viele in der Conf: Fehler, nichts gelöscht/gesichert" "[ $rc -eq 1 ] && grep -q 'KEEP_DAILY' $T/stderr"
ok "Hilfe nennt --dry-run und KEEP_" "$X/backupAll.sh --help | grep -q -- '--dry-run' && $X/backupAll.sh --help | grep -q 'KEEP_DAILY'"

# ===== Zentral als root: Ablage <subdir>/db-dumps, Einstellungen nur aus root-Dateien =====
: > "$T/statmap"
mkdir -p "$T/kunde1/conf"
printf 'DB_HOST="h"\nDB_USER="u"\nDB_PASS="p"\nDB_NAME="nl"\nPREFIX="p-kunde1-live"\n' > "$T/kunde1/conf/db_live.conf"; chmod 600 "$T/kunde1/conf/db_live.conf"
printf 'KEEP_LAST=100\n' > "$T/kunde1/conf/dbtools.conf"   # Account-Config darf nichts ausloesen/verhindern
echo "$T/kunde1/conf/db_live.conf kunde1 1001" >> "$T/statmap"
for f in "$X" "$X/backupAll.sh" "$X/exportDB.sh" "$X/dbtools-lib.sh" "$T/z.list"; do echo "$f root 0" >> "$T/statmap"; done
printf '%s/kunde1/conf live\n' "$T" > "$T/z.list"
rm -rf "$B"; mkdir -p "$B/kunde1/db-dumps"
for d in 2020-01-01 2020-01-02 2020-01-03; do : > "$B/kunde1/db-dumps/p-kunde1-live-$d-02Uhr.sql.gz"; done
conf 'KEEP_LAST=1'
rm -f "$T/stdout" "$T/stderr"
( cd "$T/elsewhere" && STUB_ID_U=0 STUB_STAT_MAP="$T/statmap" STUB_RUNUSER_LOG="$T/ru.log" "$X/backupAll.sh" --list "$T/z.list" </dev/null >"$T/stdout" 2>"$T/stderr" ); rc=$?
ok "root: Housekeeping in <subdir>/db-dumps, KEEP aus root-Datei, Account-Conf wirkt nicht" "[ $rc -eq 0 ] && [ \$(ls $B/kunde1/db-dumps | wc -l) -eq 1 ] && [ ! -s $T/stderr ]"

[ "$PASSFAIL" -eq 0 ]
