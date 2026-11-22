source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
umask 022
setup
X="$T/tools"; B="$T/backups"
rm -f "$X/db_test.conf" "$X/db_other.conf"
# Gleiche Konten wie test_backuplist.sh: Besitzer ueber den stat-Stub, root ueber den id-Stub
: > "$T/statmap"
mkdir -p "$T/kunde1/conf"
printf 'DB_HOST="h"\nDB_USER="u"\nDB_PASS="p"\nDB_NAME="nlive"\nPREFIX="p-kunde1-live"\n' > "$T/kunde1/conf/db_live.conf"
chmod 600 "$T/kunde1/conf/db_live.conf"
echo "$T/kunde1/conf/db_live.conf kunde1 1001" >> "$T/statmap"
for f in "$X" "$X/backupAll.sh" "$X/exportDB.sh" "$X/dbtools-lib.sh"; do echo "$f root 0" >> "$T/statmap"; done
LST="$T/zentral.list"; echo "$LST root 0" >> "$T/statmap"

# Schluesselbunde in eigenen GNUPGHOME-Ordnern, das echte Schluesselbund wird nie angefasst. Bewusst unter
# /tmp mit kurzem Pfad (Unix-Sockets des gpg-agent haben eine Pfadlaenge-Grenze).
G=$(mktemp -d /tmp/dbt-gpg.XXXXXX); chmod 700 "$G"
trap 'for d in "$G"/*; do GNUPGHOME="$d" gpgconf --kill all 2>/dev/null; done; rm -rf "$G"' EXIT
gh() { local h="$1"; shift; GNUPGHOME="$G/$h" gpg --batch --quiet --pinentry-mode loopback --passphrase '' "$@"; }
for h in gen srv ka kb; do mkdir -m 700 "$G/$h"; done
gh gen --quick-gen-key a@test.local default default never 2>/dev/null
gh gen --quick-gen-key b@test.local default default never 2>/dev/null
# Abgelaufener Schluessel: 2020 erzeugt, nach einem Tag abgelaufen
gh gen --faked-system-time 20200101T000000 --quick-gen-key old@test.local default default 1d 2>/dev/null
# srv (= Schluesselbund von root auf dem Server): nur oeffentliche Schluessel von a, b, old
for u in a b old; do gh gen --export "$u@test.local" | gh srv --import 2>/dev/null; done
# ka/kb: je nur der private Schluessel (zwei Personen, zwei Rechner)
gh gen --export-secret-keys a@test.local | gh ka --import 2>/dev/null
gh gen --export-secret-keys b@test.local | gh kb --import 2>/dev/null
ok "Testschluessel angelegt (srv: 3 oeffentliche, ka/kb je ein privater)" "[ \$(gh srv --list-keys 2>/dev/null | grep -c '^pub') -eq 3 ] && gh ka --list-secret-keys 2>/dev/null | grep -q a@test.local && ! gh srv --list-secret-keys 2>/dev/null | grep -q '^sec'"
export GNUPGHOME="$G/srv"

conf() { printf 'BACKUP_DIR="%s"\n%s\n' "$B" "$1" > "$X/dbtools.conf"; }
rrun() { rm -f "$T/stdout" "$T/stderr"; ( cd "$T/elsewhere" && STUB_ID_U=0 STUB_STAT_MAP="$T/statmap" "$X/backupAll.sh" "$@" </dev/null >"$T/stdout" 2>"$T/stderr" ); }
urun() { rm -f "$T/stdout" "$T/stderr"; ( cd "$T/elsewhere" && "$X/backupAll.sh" "$@" </dev/null >"$T/stdout" 2>"$T/stderr" ); }
setlist() { printf '%s/kunde1/conf live %s\n' "$T" "$1" > "$LST"; }
D="$B/kunde1/db-dumps"
# Entschluesseln mit dem Schluesselbund $1: Inhalt des (einzigen) Dumps
plain() { GNUPGHOME="$G/$1" gpg --batch --quiet --decrypt "$D"/p-kunde1-live-*.sql.gz.gpg 2>/dev/null | gunzip 2>/dev/null; }
fresh() { rm -rf "$B"; }

# ===== Ohne Einstellung: unverschluesselt wie bisher =====
fresh; conf ''; setlist ''
rrun --list "$LST"; rc=$?
ok "ohne Einstellung: unverschluesselt (.sql.gz), still" "[ $rc -eq 0 ] && ls $D/p-kunde1-live-*.sql.gz >/dev/null 2>&1 && ! ls $D/*.gpg >/dev/null 2>&1 && [ ! -s $T/stderr ]"

# ===== Ein Empfaenger =====
fresh; conf 'BACKUP_GPG_RECIPIENTS="a@test.local"'
rrun --list "$LST"; rc=$?
ok "ein Empfaenger: Datei <Praefix>-JJJJ-MM-TT-HHUhr.sql.gz.gpg, keine unverschluesselte Datei" "[ $rc -eq 0 ] && [ \$(ls $D | wc -l) -eq 1 ] && [[ \$(ls $D) =~ ^p-kunde1-live-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{2}Uhr\\.sql\\.gz\\.gpg\$ ]] && [ ! -s $T/stderr ]"
ok "ein Empfaenger: Entschluesseln mit dem privaten Schluessel von a, Inhalt stimmt" "plain ka | grep -q 'CREATE TABLE t' && plain ka | grep -q 'INSERT INTO t'"
ok "ein Empfaenger: b kann nicht lesen, der Server (nur oeffentlicher Schluessel) auch nicht" "[ -z \"\$(plain kb)\" ] && [ -z \"\$(plain srv)\" ]"
ok "Rechte 600 (umask 077)" "[ \$(stat -c %a $D/*.gpg) = 600 ]"

# ===== Zwei Empfaenger =====
fresh; conf 'BACKUP_GPG_RECIPIENTS="a@test.local,b@test.local"'
rrun --list "$LST"; rc=$?
ok "zwei Empfaenger: jeder entschluesselt mit seinem eigenen privaten Schluessel" "[ $rc -eq 0 ] && plain ka | grep -q 'CREATE TABLE t' && plain kb | grep -q 'CREATE TABLE t'"

# ===== Fehlender Empfaenger: Fehler vor dem ersten Dump =====
fresh; conf 'BACKUP_GPG_RECIPIENTS="a@test.local,c@test.local"'
rrun --list "$LST"; rc=$?
ok "fehlender Empfaenger: Exit 1, Meldung mit Empfaenger und Hinweis auf gpg --import" "[ $rc -eq 1 ] && grep -q 'c@test.local' $T/stderr && grep -q 'gpg --import' $T/stderr"
ok "fehlender Empfaenger: kein Dump, auch keine unverschluesselte Datei" "[ ! -e $B ] || [ -z \"\$(ls -A $B/kunde1/db-dumps 2>/dev/null)\" ]"
fresh; conf 'BACKUP_GPG_RECIPIENTS="old@test.local"'
rrun --list "$LST"; rc=$?
ok "abgelaufener Schluessel: Fehler vor dem Dump, nichts abgelegt" "[ $rc -eq 1 ] && grep -q 'old@test.local' $T/stderr && [ ! -e $B/kunde1 ]"
# Zwei Eintraege, nur der zweite hat einen fehlenden Empfaenger: auch der erste wird nicht gesichert
fresh; conf ''
printf '%s/kunde1/conf live gpg=a@test.local\n%s/kunde1/conf live subdir=zwei gpg=c@test.local\n' "$T" "$T" > "$LST"
rrun --list "$LST"; rc=$?
ok "Pruefung vor dem ersten Dump: ein fehlender Empfaenger im zweiten Eintrag stoppt alles" "[ $rc -eq 1 ] && [ ! -e $B ]"

# ===== Liste vor Conf =====
fresh; conf 'BACKUP_GPG_RECIPIENTS="a@test.local"'; setlist 'gpg=none'
rrun --list "$LST"; rc=$?
ok "gpg=none bei gesetztem Standard: unverschluesselt" "[ $rc -eq 0 ] && ls $D/p-kunde1-live-*.sql.gz >/dev/null 2>&1 && ! ls $D/*.gpg >/dev/null 2>&1"
fresh; conf 'BACKUP_GPG_RECIPIENTS="a@test.local"'; setlist 'gpg=b@test.local'
rrun --list "$LST"; rc=$?
ok "gpg=<empfaenger> in der Liste ueberschreibt den Conf-Wert (nur b, nicht a)" "[ $rc -eq 0 ] && plain kb | grep -q 'CREATE TABLE t' && [ -z \"\$(plain ka)\" ]"
fresh; conf ''; setlist 'gpg=a@test.local'
rrun --list "$LST"; rc=$?
ok "gpg= in der Liste ohne Conf-Wert: verschluesselt" "[ $rc -eq 0 ] && plain ka | grep -q 'CREATE TABLE t'"

# ===== Ungueltige Werte =====
fresh; conf ''; setlist 'gpg=a@test.local,,b@test.local'
rrun --list "$LST"; rc=$?
ok "Liste: leerer Empfaenger ist ein Fehler" "[ $rc -eq 1 ] && grep -q 'Zeile 1' $T/stderr && [ ! -e $B ]"
setlist 'gpg=--evil'
rrun --list "$LST"; rc=$?
ok "Liste: Empfaenger mit - am Anfang ist ein Fehler" "[ $rc -eq 1 ] && grep -q 'ungültig' $T/stderr"
setlist ''; conf 'BACKUP_GPG_RECIPIENTS="a@test.local, b@test.local"'
rrun --list "$LST"; rc=$?
ok "Conf: Leerzeichen in BACKUP_GPG_RECIPIENTS ist ein Fehler" "[ $rc -eq 1 ] && grep -q 'BACKUP_GPG_RECIPIENTS' $T/stderr && [ ! -e $B ]"

# ===== Normaler User: verschluesselt mit dem Schluesselbund des Users =====
fresh; conf 'BACKUP_GPG_RECIPIENTS="a@test.local,b@test.local"'
mkdir -p "$T/db-tools-conf"; cp "$T/kunde1/conf/db_live.conf" "$T/db-tools-conf/"
urun --envs live; rc=$?
UF=$(ls $B/p-kunde1-live-*.sql.gz.gpg 2>/dev/null | head -n 1)
ok "normaler User: flach in BACKUP_DIR, .sql.gz.gpg, keine unverschluesselte Datei, still" "[ $rc -eq 0 ] && [ -n '$UF' ] && [ \$(ls $B | wc -l) -eq 1 ] && [ ! -s $T/stderr ] && [ \$(stat -c %a $UF) = 600 ]"
ok "normaler User: a und b entschluesseln, Inhalt stimmt" "GNUPGHOME=$G/ka gpg --batch -q -d $UF 2>/dev/null | gunzip | grep -q 'CREATE TABLE t' && GNUPGHOME=$G/kb gpg --batch -q -d $UF 2>/dev/null | gunzip | grep -q 'INSERT INTO t'"
fresh; conf 'BACKUP_GPG_RECIPIENTS="a@test.local,c@test.local"'
urun --envs live; rc=$?
ok "normaler User, fehlender Empfaenger: Fehler vor dem Dump, nichts abgelegt" "[ $rc -eq 1 ] && grep -q 'c@test.local' $T/stderr && [ ! -e $B ]"
fresh; conf 'BACKUP_GPG_RECIPIENTS="a@test.local"'; printf '%s/kunde1/conf live gpg=none subdir=s\n' "$T" > "$T/u.list"
urun --list "$T/u.list"; rc=$?
ok "normaler User: gpg=none in der Liste, unverschluesselt" "[ $rc -eq 0 ] && ls $B/s/db-dumps/p-kunde1-live-*.sql.gz >/dev/null 2>&1 && ! ls $B/s/db-dumps/*.gpg >/dev/null 2>&1"
urun --envs live --dry-run; rc=$?
ok "--dry-run prueft die Schluessel nicht (kein Export)" "[ $rc -eq 0 ]"

# ===== Housekeeping erkennt .sql.gz.gpg =====
fresh; mkdir -p "$B"; conf 'KEEP_LAST=1'
for d in 2026-01-01 2026-01-02 2026-01-03; do : > "$B/p-kunde1-live-$d-02Uhr.sql.gz.gpg"; done
printf 'DB_HOST="h"\nDB_USER="u"\nDB_PASS="p"\nDB_NAME="n"\nPREFIX="p-kunde1-live"\n' > "$X/db_live.conf"; chmod 600 "$X/db_live.conf"
urun --envs live --dry-run; rc=$?
ok "Housekeeping: .sql.gz.gpg wird erkannt (die 2 aelteren wuerden geloescht, der neueste bleibt)" "[ $rc -eq 0 ] && grep -q 'würde löschen: .*2026-01-01-02Uhr.sql.gz.gpg' $T/stdout && grep -q 'würde löschen: .*2026-01-02-02Uhr.sql.gz.gpg' $T/stdout && ! grep -q '2026-01-03' $T/stdout"

# ===== Import und decrypt: asymmetrisch =====
fresh; conf 'BACKUP_GPG_RECIPIENTS="a@test.local"'; setlist ''
rrun --list "$LST"
mkdir -p "$T/dec"; F=$(ls $D/*.gpg)
( cd "$T/dec" && GNUPGHOME="$G/ka" "$X/decryptDB.sh" "$F" --gunzip </dev/null >"$T/dec.out" 2>&1 ); rc=$?
OUTF=$(ls "$T/dec"/*.sql 2>/dev/null | head -n 1)
ok "decryptDB.sh: asymmetrischer Dump wird mit dem privaten Schluessel ohne Passwortabfrage entschluesselt" "[ $rc -eq 0 ] && [ -n '$OUTF' ] && grep -q 'CREATE TABLE t' '$OUTF' && grep -q 'Asymmetrisch' $T/dec.out"
rm -rf "$T/dec"; mkdir -p "$T/dec"
( cd "$T/dec" && GNUPGHOME="$G/kb" "$X/decryptDB.sh" "$F" --gunzip </dev/null >"$T/dec.out" 2>&1 ); rc=$?
ok "decryptDB.sh: ohne passenden privaten Schluessel Fehler, keine Ergebnisdatei" "[ $rc -ne 0 ] && grep -q 'Schlüssel' $T/dec.out && [ -z \"\$(ls -A $T/dec)\" ]"
# --latest findet .gpg im Dump-Ordner (Quelle: BACKUP_DIR/<subdir>/db-dumps als DUMP_DIR)
conf "DUMP_DIR=\"$D\""
rm -rf "$T/dec"; mkdir -p "$T/dec"
printf 'DB_HOST="h"\nDB_USER="u"\nDB_PASS="p"\nDB_NAME="n"\nPREFIX="p-kunde1-live"\n' > "$X/db_live.conf"
( cd "$T/dec" && GNUPGHOME="$G/ka" "$X/decryptDB.sh" --from live --latest --gunzip </dev/null >"$T/dec.out" 2>&1 ); rc=$?
ok "decryptDB.sh --latest findet den .sql.gz.gpg im Dump-Ordner" "[ $rc -eq 0 ] && ls $T/dec/*.sql >/dev/null 2>&1"

exit $PASSFAIL
