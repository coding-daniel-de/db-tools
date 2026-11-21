source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
umask 022
setup
X="$T/tools"; B="$T/backups"; E="$T/etc-db-tools"
# /etc/db-tools/ in der Kopie der Lib in den Wegwerf-Ordner umbiegen
sed -i "s#/etc/db-tools#$E#" "$X/dbtools-lib.sh"
mkdir -p "$E"
rm -f "$X/db_test.conf" "$X/db_other.conf"
printf 'BACKUP_DIR="%s"\n' "$B" > "$X/dbtools.conf"

# Account-Config-Ordner $T/<name>/conf mit den Umgebungen $2... (Namen live, dev ...), PREFIX p-<name>-<env>,
# DB_NAME n<env>. Besitzer im Stub-Map: $1 (Name)
: > "$T/statmap"
mkacc() {
    local name="$1" env; shift
    mkdir -p "$T/$name/conf"
    for env in "$@"; do
        printf 'DB_HOST="h"\nDB_USER="u"\nDB_PASS="p"\nDB_NAME="n%s"\nPREFIX="p-%s-%s"\n' "$env" "$name" "$env" > "$T/$name/conf/db_${env}.conf"
        chmod 600 "$T/$name/conf/db_${env}.conf"
        echo "$T/$name/conf/db_${env}.conf $name 1001" >> "$T/statmap"
    done
}
mkacc kunde1 live dev
mkacc kunde2 live
# Installation gehoert root (Voraussetzung fuer den zentralen Lauf)
for f in "$X" "$X/backupAll.sh" "$X/exportDB.sh" "$X/dbtools-lib.sh"; do echo "$f root 0" >> "$T/statmap"; done
LST="$T/zentral.list"
rootlist() { echo "$1 root 0" >> "$T/statmap"; }
rootlist "$LST"
errs() { cat "$T/stderr"; }
# Normaler User
urun() { rm -f "$T/stdout" "$T/stderr"; ( cd "$T/elsewhere" && "$X/backupAll.sh" "$@" </dev/null >"$T/stdout" 2>"$T/stderr" ); }
# Als root (id-Stub, Besitzer ueber stat-Stub), runuser protokolliert
rrun() { rm -f "$T/stdout" "$T/stderr" "$T/ru.log"; ( cd "$T/elsewhere" && STUB_ID_U=0 STUB_STAT_MAP="$T/statmap" STUB_RUNUSER_LOG="$T/ru.log" "$X/backupAll.sh" "$@" </dev/null >"$T/stdout" 2>"$T/stderr" ); }
gz() { ls $1 >/dev/null 2>&1; }

# ===== Parser, normaler User =====
printf '# Kommentar\n\n  \t\n%s/kunde1/conf\tlive,dev   subdir=k1\n%s/kunde2/conf  live\tsubdir=k2   \n' "$T" "$T" > "$T/u.list"
urun --list "$T/u.list"; rc=$?
ok "User, Liste: mehrere Zeilen, Tabs/Leerzeichen, Kommentare, Leerzeilen, Exit 0 und still" "[ $rc -eq 0 ] && [ ! -s $T/stderr ] && [ ! -s $T/stdout ]"
ok "User mit subdir: BACKUP_DIR/<subdir>/db-dumps/" "gz '$B/k1/db-dumps/p-kunde1-live-*.sql.gz' && gz '$B/k1/db-dumps/p-kunde1-dev-*.sql.gz' && gz '$B/k2/db-dumps/p-kunde2-live-*.sql.gz'"
rm -rf "$B"
printf '%s/kunde1/conf live\n' "$T" > "$T/u.list"
urun --list "$T/u.list"; rc=$?
ok "User ohne subdir: flach in BACKUP_DIR, eine Zeile" "[ $rc -eq 0 ] && gz '$B/p-kunde1-live-*.sql.gz' && [ ! -d $B/db-dumps ]"
rm -rf "$B"
# Kurzzeile (nur Umgebungen, normale Config-Suche) und ~/
mkdir -p "$T/db-tools-conf"; mkacc kurz test
cp "$T/kurz/conf/db_test.conf" "$T/db-tools-conf/"
printf 'test\n' > "$T/u.list"
urun --list "$T/u.list"; rc=$?
ok "Kurzzeile: Umgebung ueber die normale Config-Suche, flach" "[ $rc -eq 0 ] && gz '$B/p-kurz-test-*.sql.gz'"
rm -rf "$B"
printf '~/kunde1/conf live\n' > "$T/u.list"
urun --list "$T/u.list"; rc=$?
ok "~/ wird zum Home aufgeloest (nur lokal)" "[ $rc -eq 0 ] && gz '$B/p-kunde1-live-*.sql.gz'"
rm -rf "$B"
urun --envs live2,test; rc=$?
ok "--envs: Umgebungen direkt (eine fehlt: Exit 1, die andere wird gesichert)" "[ $rc -eq 1 ] && grep -q '1 von 2' $T/stderr && grep -q 'live2' $T/stderr && gz '$B/p-kurz-test-*.sql.gz'"
rm -rf "$B"

# ===== Fehler im Format =====
chk() { # chk "Beschreibung" "Listeninhalt (printf-Format)" "Muster in der Meldung"
    printf "$2" "$T" "$T" > "$T/bad.list"
    urun --list "$T/bad.list"; rc=$?
    ok "$1" "[ $rc -eq 1 ] && grep -q -- '$3' $T/stderr && [ ! -d $B ]"
}
chk "Leerzeichen im Pfad: Fehler mit Zeilennummer und Symlink-Hinweis" '# x\n%s/mein ordner/conf live\n' 'Zeile 2.*Symlink'
chk "unbekannter Schluessel: Fehler mit Zeilennummer und Schluessel" '%s/kunde1/conf live foo=bar\n' 'Zeile 1.*foo'
chk "ungueltiger Umgebungsname: Fehler" '%s/kunde1/conf li..ve\n' 'Zeile 1.*Umgebungsname'
chk "ungueltiger subdir (../): Fehler" '%s/kunde1/conf live subdir=../x\n' "Zeile 1.*subdir"
chk "leerer Name in der Umgebungsliste: Fehler" '%s/kunde1/conf live,,dev\n' "leeren Namen"
chk "relativer Pfad: Fehler" 'kunde1/conf live\n' "absolut"
chk "Pfad ohne Umgebungen: Fehler" '%s/kunde1/conf\n' "Umgebungen"
chk "doppelter Umgebungsname im selben Zielordner: Fehler" '%s/kunde1/conf live\n%s/kunde2/conf live\n' "doppelt.*Zeile 1 und Zeile 2"
printf '%s/kunde1/conf live subdir=a\n%s/kunde2/conf live subdir=b\n' "$T" "$T" > "$T/ok.list"
urun --list "$T/ok.list"; rc=$?
ok "gleicher Umgebungsname in verschiedenen Zielordnern: erlaubt" "[ $rc -eq 0 ]"
rm -rf "$B"
: > "$T/empty.list"; urun --list "$T/empty.list"; rc=$?
ok "leere Liste: Fehler" "[ $rc -eq 1 ] && grep -q 'Nichts zu sichern' $T/stderr"

# ===== Aufruf =====
urun --list "$T/ok.list" --envs test; rc=$?
ok "--list und --envs zusammen: Fehler" "[ $rc -eq 1 ] && grep -q 'gleichzeitig' $T/stderr && [ ! -d $B ]"
urun; rc=$?
ok "weder noch, keine backup.list: Fehler nichts zu sichern" "[ $rc -eq 1 ] && grep -q 'Nichts zu sichern' $T/stderr"
urun --list "$T/gibtsnicht"; rc=$?
ok "--list mit fehlender Datei: Fehler" "[ $rc -eq 1 ] && grep -q 'nicht' $T/stderr"
urun --list; rc=$?
ok "--list ohne Wert: Fehler" "[ $rc -eq 1 ]"
urun --foo; rc=$?
ok "unbekannte Option: Fehler" "[ $rc -eq 1 ] && grep -q 'Unbekannte Option' $T/stderr"
urun --help; rc=$?
ok "--help: Hilfetext mit Schluesselliste, Exit 0" "[ $rc -eq 0 ] && grep -q 'subdir' $T/stdout"
printf '%s/kunde1/conf live\n' "$T" > "$X/backup.list"
urun; rc=$?
ok "ohne Option: backup.list ueber die Config-Suche (Installationsordner)" "[ $rc -eq 0 ] && gz '$B/p-kunde1-live-*.sql.gz'"
rm -rf "$B" "$X/backup.list"
printf '%s/kunde1/conf live\n' "$T" > "$T/db-tools-conf/backup.list"
printf '%s/kunde2/conf live\n' "$T" > "$X/backup.list"
urun; ok "backup.list: erste Fundstelle gewinnt (User-Ordner vor Installation)" "gz '$B/p-kunde1-live-*.sql.gz' && ! gz '$B/p-kunde2-live-*.sql.gz'"
rm -rf "$B" "$X/backup.list" "$T/db-tools-conf/backup.list"

# ===== BACKUP_ENVS =====
printf 'BACKUP_DIR="%s"\nBACKUP_ENVS="live dev kunde2"\n' "$B" > "$X/dbtools.conf"
urun --envs test; rc=$?
ok "BACKUP_ENVS gesetzt: Fehler mit Migrationshinweis (Zeile fuer die backup.list)" "[ $rc -eq 1 ] && grep -q 'live,dev,kunde2' $T/stderr && grep -q 'backup.list' $T/stderr && [ ! -d $B ]"
printf 'BACKUP_DIR="%s"\nBACKUP_ENVS=""\n' "$B" > "$X/dbtools.conf"
urun --envs test; rc=$?
ok "BACKUP_ENVS leer: kein Fehler" "[ $rc -eq 0 ]"
rm -rf "$B"
printf 'BACKUP_DIR="%s"\n' "$B" > "$X/dbtools.conf"

# ===== Suche: /etc/db-tools/ nur fuer root =====
printf '%s/kunde1/conf live\n' "$T" > "$E/backup.list"; rootlist "$E/backup.list"
urun; rc=$?
ok "/etc/db-tools/: als normaler User nicht beruecksichtigt" "[ $rc -eq 1 ] && grep -q 'Nichts zu sichern' $T/stderr && ! grep -q 'etc-db-tools' $T/stderr"
rrun; rc=$?
ok "/etc/db-tools/: als root gefunden" "[ $rc -eq 0 ] && gz '$B/kunde1/db-dumps/p-kunde1-live-*.sql.gz'"
rm -rf "$B"
printf '%s/kunde2/conf live\n' "$T" > "$X/backup.list"
rrun; rc=$?
ok "/etc/db-tools/ ist die letzte Stelle (Installationsordner gewinnt davor)" "[ $rc -eq 1 ] && grep -q 'gehört nicht root' $T/stderr"
rm -f "$X/backup.list" "$E/backup.list"
# dbtools.conf aus /etc/db-tools/: niedrigste Stufe, nur root
printf 'BACKUP_DIR="%s/etc-ziel"\n' "$T" > "$E/dbtools.conf"; rm -f "$X/dbtools.conf"
printf '%s/kunde1/conf live\n' "$T" > "$LST"
rrun --list "$LST"; rc=$?
ok "dbtools.conf aus /etc/db-tools/ gilt fuer root" "[ $rc -eq 0 ] && gz '$T/etc-ziel/kunde1/db-dumps/p-kunde1-live-*.sql.gz'"
urun --list "$T/ok.list"; rc=$?
ok "dbtools.conf aus /etc/db-tools/ gilt nicht fuer normale User" "[ $rc -eq 0 ] && [ ! -d $T/etc-ziel/a ] && gz '$T/sql-dumps/a/db-dumps/p-kunde1-live-*.sql.gz'"
rm -rf "$E/dbtools.conf" "$T/etc-ziel" "$T/sql-dumps"
printf 'BACKUP_DIR="%s"\n' "$B" > "$X/dbtools.conf"

# ===== Zentraler Lauf als root =====
printf '# zentral\n%s/kunde1/conf  live,dev\n%s/kunde2/conf  live  subdir=zwei\n' "$T" "$T" > "$LST"
rrun --list "$LST"; rc=$?
ok "root: Exit 0, still" "[ $rc -eq 0 ] && [ ! -s $T/stderr ] && [ ! -s $T/stdout ]"
ok "root: subdir ohne Angabe = Besitzer, mit Angabe = subdir, unter db-dumps/" "gz '$B/kunde1/db-dumps/p-kunde1-live-*.sql.gz' && gz '$B/kunde1/db-dumps/p-kunde1-dev-*.sql.gz' && gz '$B/zwei/db-dumps/p-kunde2-live-*.sql.gz'"
F=$(ls $B/kunde1/db-dumps/p-kunde1-live-*.sql.gz 2>/dev/null | head -n 1); [ -n "$F" ] || F=/nonexistent
ok "root: Dateiname wie exportDB.sh (<Praefix>-JJJJ-MM-TT-HHUhr.sql.gz)" "[[ \$(basename $F) =~ ^p-kunde1-live-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{2}Uhr\\.sql\\.gz\$ ]]"
ok "root: Datei ist gzip, Inhalt ohne Sandbox-Zeile" "gzip -t $F && zcat $F | grep -q 'CREATE TABLE' && ! zcat $F | grep -q sandbox"
( cd "$T/elsewhere" && "$X/exportDB.sh" test --no-encrypt --out "$T/ref" </dev/null >/dev/null 2>&1 ) ; rm -f "$X/db_test.conf"
ok "root: Export lief per runuser als Besitzer mit --stdout und --conf-dir" "grep -q '^kunde1 .*exportDB.sh live --stdout --conf-dir $T/kunde1/conf' $T/ru.log && grep -q '^kunde1 .*exportDB.sh dev ' $T/ru.log && grep -q '^kunde2 .*exportDB.sh live ' $T/ru.log"
ok "root: Rechte der Dateien (umask 077)" "[ \$(stat -c %a $F) = 600 ]"
rm -rf "$B"

# gleicher Name wie exportDB.sh (Lib-Funktion): direkter Export vs. zentral, gleiche Stunde
mkdir -p "$T/direkt"; ( cd "$T/elsewhere" && "$X/exportDB.sh" live --no-encrypt --out "$T/direkt" --conf-dir "$T/kunde1/conf" </dev/null >/dev/null 2>&1 )
rrun --list "$LST"
ok "Dateiname zentral = Dateiname von exportDB.sh" "[ \$(basename \$(ls $T/direkt/p-kunde1-live-*.gz)) = \$(basename \$(ls $B/kunde1/db-dumps/p-kunde1-live-*.gz)) ]"
rm -rf "$B" "$T/direkt"

# root: Kurzzeile, ~/, --envs nicht erlaubt
printf 'live\n' > "$LST"; rrun --list "$LST"; rc=$?
ok "root: Kurzzeile (nur Umgebungen) ist ein Fehler" "[ $rc -eq 1 ] && grep -q 'Zeile 1' $T/stderr && grep -q 'normaler User' $T/stderr && [ ! -s $T/ru.log ]"
printf '~/kunde1/conf live\n' > "$LST"; rrun --list "$LST"; rc=$?
ok "root: ~/ ist ein Fehler" "[ $rc -eq 1 ] && grep -q 'absoluten Pfad' $T/stderr"
rrun --envs live; rc=$?
ok "root: --envs ist ein Fehler" "[ $rc -eq 1 ] && grep -q 'normaler User' $T/stderr"

# Teilfehler, Teildatei geloescht
printf '%s/kunde1/conf live,dev\n%s/kunde2/conf live\n' "$T" "$T" > "$LST"
STUB_DUMP_FAIL_DB=ndev rrun --list "$LST" ; rc=$?
rm -rf "$B"; STUB_DUMP_FAIL_DB=ndev rrun --list "$LST"; rc=$?
ok "root Teilfehler: Exit 1, Meldung nennt den fehlgeschlagenen Eintrag, die anderen laufen" "[ $rc -eq 1 ] && grep -q '1 von 3' $T/stderr && grep -q 'kunde1/dev' $T/stderr && gz '$B/kunde1/db-dumps/p-kunde1-live-*.sql.gz' && gz '$B/kunde2/db-dumps/p-kunde2-live-*.sql.gz'"
ok "root Teilfehler: Teildatei wurde geloescht" "! gz '$B/kunde1/db-dumps/p-kunde1-dev-*'"
rm -rf "$B"
printf '%s/kunde1/conf live,gibtsnicht\n' "$T" > "$LST"; rrun --list "$LST"; rc=$?
ok "root: fehlende Config ist ein Eintragsfehler, Rest laeuft" "[ $rc -eq 1 ] && grep -q 'gibtsnicht' $T/stderr && gz '$B/kunde1/db-dumps/p-kunde1-live-*.sql.gz'"
rm -rf "$B"
# PREFIX mit Pfadanteilen
mkacc boese live; sed -i 's#^PREFIX=.*#PREFIX="../../x"#' "$T/boese/conf/db_live.conf"
printf '%s/boese/conf live\n' "$T" > "$LST"; rrun --list "$LST"; rc=$?
ok "root: PREFIX mit ../ wird abgelehnt, nichts ausserhalb geschrieben" "[ $rc -eq 1 ] && grep -q 'PREFIX' $T/stderr && [ ! -e $T/x-*.sql.gz ]"
rm -rf "$B"
# Symlink als Config
mkdir -p "$T/lnk/conf"; ln -s "$T/kunde1/conf/db_live.conf" "$T/lnk/conf/db_live.conf"
printf '%s/lnk/conf live\n' "$T" > "$LST"; rrun --list "$LST"; rc=$?
ok "root: Config als Symlink wird abgelehnt" "[ $rc -eq 1 ] && grep -q 'Symlink' $T/stderr"
rm -rf "$B"

# ===== root laedt keine Account-Config per source =====
mkacc nebenwirkung live
printf 'DB_HOST="h"\nDB_USER="u"\nDB_PASS="p"\nDB_NAME="nlive"\nPREFIX="p-nw-live"\n[ -z "$STUB_IN_RUNUSER" ] && touch "%s/pwned-db"\n' "$T" > "$T/nebenwirkung/conf/db_live.conf"
chmod 600 "$T/nebenwirkung/conf/db_live.conf"
printf '[ -z "$STUB_IN_RUNUSER" ] && touch "%s/pwned-dbtools"\n' "$T" > "$T/nebenwirkung/conf/dbtools.conf"
printf '[ -z "$STUB_IN_RUNUSER" ] && touch "%s/pwned-userdir"\n' "$T" > "$T/db-tools-conf/dbtools.conf"
printf '%s/nebenwirkung/conf live\n' "$T" > "$LST"
rrun --list "$LST"; rc=$?
ok "root: Dump trotzdem erstellt (Export als Besitzer)" "[ $rc -eq 0 ] && gz '$B/nebenwirkung/db-dumps/p-nw-live-*.sql.gz'"
ok "root: db_*.conf und dbtools.conf der Accounts und User-Ordner (nicht root-eigen) nie geladen" "[ ! -e $T/pwned-db ] && [ ! -e $T/pwned-dbtools ] && [ ! -e $T/pwned-userdir ]"
urun --list "$LST"
ok "Gegenprobe: als User laedt der Export die Config (Nebeneffekt tritt ein)" "[ -e $T/pwned-db ]"
rm -rf "$B" "$T/pwned-"* "$T/nebenwirkung/conf/dbtools.conf"
echo "$T/db-tools-conf root 0" >> "$T/statmap"
rrun --list "$LST"
ok "Gegenprobe: root-eigener User-Ordner wird geladen" "[ -e $T/pwned-userdir ]"
rm -rf "$B" "$T/pwned-"* "$T/db-tools-conf/dbtools.conf"; sed -i '$d' "$T/statmap"

# ===== Sicherheitspruefungen =====
printf '%s/kunde1/conf live\n' "$T" > "$LST"
echo "$LST kunde1 1001" >> "$T/statmap"
rrun --list "$LST"; rc=$?
ok "Liste gehoert nicht root: Abbruch, nichts gesichert" "[ $rc -eq 1 ] && grep -q 'gehört nicht root' $T/stderr && [ ! -d $B ] && [ ! -s $T/ru.log ]"
sed -i '$d' "$T/statmap"
chmod 664 "$LST"
rrun --list "$LST"; rc=$?
ok "Liste fuer die Gruppe schreibbar: Abbruch" "[ $rc -eq 1 ] && grep -q 'schreibbar' $T/stderr && [ ! -d $B ]"
chmod 644 "$LST"
chmod g+w "$X/dbtools-lib.sh"
rrun --list "$LST"; rc=$?
ok "Lib fuer die Gruppe schreibbar: Abbruch" "[ $rc -eq 1 ] && grep -q 'dbtools-lib.sh' $T/stderr && grep -q 'schreibbar' $T/stderr && [ ! -d $B ]"
chmod g-w "$X/dbtools-lib.sh"
chmod o+w "$X"
rrun --list "$LST"; rc=$?
ok "Installationsordner fuer andere schreibbar: Abbruch" "[ $rc -eq 1 ] && grep -q 'schreibbar' $T/stderr && [ ! -d $B ]"
chmod o-w "$X"
echo "$X/exportDB.sh daniel 1000" >> "$T/statmap"
rrun --list "$LST"; rc=$?
ok "Skript gehoert nicht root: Abbruch, nichts gesichert" "[ $rc -eq 1 ] && grep -q 'exportDB.sh. gehört nicht root' $T/stderr && [ ! -d $B ] && [ ! -s $T/ru.log ]"
sed -i '$d' "$T/statmap"
# gehoert die Lib einem Account (oder sonst nicht root), wird sie gar nicht erst geladen
echo "$X/dbtools-lib.sh kunde1 1001" >> "$T/statmap"; cp "$X/dbtools-lib.sh" "$T/lib.bak"
printf 'touch "%s/pwned-lib"\n' "$T" >> "$X/dbtools-lib.sh"
rrun --list "$LST"; rc=$?
ok "Lib gehoert einem Account: Abbruch vor dem Laden der Lib" "[ $rc -eq 1 ] && grep -q 'dbtools-lib.sh. gehört nicht root' $T/stderr && [ ! -e $T/pwned-lib ]"
cp "$T/lib.bak" "$X/dbtools-lib.sh"; sed -i '$d' "$T/statmap"
rrun --list "$LST"; rc=$?
ok "Gegenprobe: alles in Ordnung, Lauf geht durch" "[ $rc -eq 0 ]"
urun --list "$T/ok.list" ; chmod o+w "$X/dbtools-lib.sh"; urun --list "$T/ok.list"; rc=$?
ok "Pruefungen gelten nur fuer root (User laeuft trotz schreibbarer Lib)" "[ $rc -eq 0 ]"
rm -rf "$T"; exit $PASSFAIL
