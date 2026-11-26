#!/bin/bash
# Sichert Datenbank-Umgebungen nach BACKUP_DIR, gedacht für Cron. Bei Erfolg komplett still, bei
# Fehlern Meldung auf stderr und Exit 1 (Cron schickt dann eine Mail an MAILTO). Ein fehlgeschlagener
# Eintrag stoppt die anderen nicht.
# Optional: BACKUP_MOUNTPOINT (Abbruch, wenn der Pfad kein Mountpoint ist), Statusdatei BACKUP_DIR/.last-success
# und BACKUP_PING_URL (Ping nach einem vollständig erfolgreichen Lauf).
# Räumt nach einem erfolgreichen Dump alte Dumps der Umgebung auf (Housekeeping, nur wenn ein KEEP_*
# gesetzt ist, sonst wird nie etwas gelöscht).
# Nutzung: backupAll.sh [--list datei | --envs a,b] [--dry-run]   (Hilfe: --help)

# Dumps und Ordner nur für den Besitzer, in allen Modi. Kein chown/chmod im Skript.
umask 077

# Cron startet mit PATH=/usr/bin:/bin, runuser liegt aber in /usr/sbin. Die sbin-Ordner hinten
# anhängen (der übergebene PATH hat Vorrang).
PATH="${PATH:+$PATH:}/usr/local/sbin:/usr/sbin:/sbin"
export PATH

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

usage() {
    cat <<EOF
Nutzung: $0 [--list datei | --envs a,b] [--dry-run] [--help]

  --list datei   Backup-Liste verwenden (statt backup.list aus der Config-Suche)
  --envs a,b     Umgebungen direkt angeben (Namen der db_<name>.conf), ohne Liste.
                 Nur als normaler User.
  (ohne beides)  backup.list über die Config-Suche (~/db-tools-conf/, conf/, Installations-
                 ordner, als root zuletzt /etc/db-tools/). Findet sich keine: Fehler.

  --dry-run      Kein Export, es wird nichts gelöscht. Zeigt, welche der vorhandenen Dumps das
                 Housekeeping löschen würde. Empfohlen beim ersten Einschalten von KEEP_*.

--list und --envs zusammen ist ein Fehler.

Housekeeping (alte Dumps löschen): nur aktiv, wenn in der dbtools.conf mindestens eines von
KEEP_DAILY, KEEP_WEEKLY, KEEP_MONTHLY, KEEP_YEARLY, KEEP_LAST größer 0 ist (leer oder 0: Regel aus).
Pro Umgebung und Zielordner bleibt von den N jüngsten Tagen/ISO-Wochen/Monaten/Jahren mit Backup je
das neueste, dazu bei KEEP_LAST die N neuesten. Ein Dump bleibt, wenn eine Regel ihn auswählt. Der
neueste Dump bleibt immer, und nach einem fehlgeschlagenen Dump wird für die Umgebung nichts gelöscht.
Achtung: Wer nur KEEP_DAILY=14 setzt, löscht alles, was älter als 14 Tage ist. In der Liste ändern
keep_daily=, keep_weekly=, keep_monthly=, keep_yearly=, keep_last= einzelne Werte, keep=none schaltet
das Housekeeping für den Eintrag ab.

Verschlüsselung (optional, asymmetrisch mit GPG, Schlüsselbund des laufenden Users, als root des zentralen Laufs): BACKUP_GPG_RECIPIENTS
in der dbtools.conf (Empfänger mit Komma, ohne Leerzeichen, Verweise auf Schlüssel im GPG-Schlüsselbund
von root). In der Liste überschreibt gpg=<empfänger,...> den Standard, gpg=none schaltet sie für den
Eintrag ab. Vor dem ersten Dump wird geprüft, ob alle Schlüssel nutzbar sind, sonst Abbruch ohne Dump.

Betrieb (alles in der dbtools.conf, optional):
  BACKUP_MOUNTPOINT  Ist es gesetzt, bricht das Skript ab, wenn der Pfad kein Mountpoint ist (mountpoint -q),
                     damit bei fehlendem Mount nicht still auf die lokale Platte geschrieben wird.
                     BACKUP_DIR darf ein Unterordner des Mounts sein. Nicht gesetzt: keine Prüfung.
  BACKUP_PING_URL    Nach einem vollständig erfolgreichen Lauf per curl aufrufen (Timeout 10 s). Ein
                     fehlgeschlagener Ping macht den Lauf nicht rot, nur eine Meldung auf stderr.
Nach jedem vollständig erfolgreichen Lauf (kein fehlgeschlagener Eintrag, kein --dry-run) wird der
Zeitstempel in BACKUP_DIR/.last-success geschrieben (immer, ohne Einstellung).

Format der Liste: eine Zeile pro Eintrag, Leerzeichen/Tabs trennen die Felder, # und Leerzeilen
werden ignoriert.
  <config-ordner>  <env,env,...>  [schlüssel=wert ...]
  <env,env,...>                   (nur ein Feld: Umgebungen aus der normalen Config-Suche, nur als User)
Schlüssel: ${!LIST_KEYS[*]}
Pfade ohne Leerzeichen, absolut oder mit ~/ (nur als normaler User).

Als root (zentraler Lauf) läuft der Export pro Eintrag mit den Rechten des Config-Besitzers,
root komprimiert und schreibt nach BACKUP_DIR/<subdir>/db-dumps/ (subdir ohne Angabe: Besitzer).
Als normaler User landen die Dumps flach in BACKUP_DIR, mit subdir in BACKUP_DIR/<subdir>/db-dumps/.

Beispiele:
  $0 --list /etc/db-tools/backup.list
  $0 --envs live,dev
  $0 --list /etc/db-tools/backup.list --dry-run
EOF
}

# Erlaubte Schlüssel der backup.list mit Prüfart. Jeder Teil trägt hier seine Schlüssel ein
# (keep*, gpg). Prüfarten: name (A-Za-z0-9_-), none (nur der Wert "none"), uint (ganze Zahl ab 0), recipients (GPG-Empfänger mit Komma, oder none), siehe list_key_check.
declare -A LIST_KEYS=(
    [subdir]=name
    [keep]=none
    [keep_daily]=uint
    [keep_weekly]=uint
    [keep_monthly]=uint
    [keep_yearly]=uint
    [keep_last]=uint
    [gpg]=recipients
)

# --- Optionen ---
LIST_FILE=""
ENVS_ARG=""
HAVE_LIST=0
HAVE_ENVS=0
DRY_RUN=0
while [ $# -gt 0 ]; do
    case "$1" in
        --list)
            HAVE_LIST=1; LIST_FILE="$2"
            [ $# -gt 0 ] && shift
            ;;
        --list=*)
            HAVE_LIST=1; LIST_FILE="${1#--list=}"
            ;;
        --envs)
            HAVE_ENVS=1; ENVS_ARG="$2"
            [ $# -gt 0 ] && shift
            ;;
        --envs=*)
            HAVE_ENVS=1; ENVS_ARG="${1#--envs=}"
            ;;
        --dry-run)
            DRY_RUN=1
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --*)
            echo "Fehler: Unbekannte Option '${1}'!" >&2
            exit 1
            ;;
        *)
            echo "Fehler: Unerwartetes Argument '${1}' (Umgebungen mit --envs, Liste mit --list)!" >&2
            exit 1
            ;;
    esac
    shift
done
if [ "$HAVE_LIST" -eq 1 ] && [ -z "$LIST_FILE" ]; then
    echo "Fehler: --list braucht eine Datei!" >&2
    exit 1
fi
if [ "$HAVE_ENVS" -eq 1 ] && [ -z "$ENVS_ARG" ]; then
    echo "Fehler: --envs braucht eine kommagetrennte Liste von Umgebungen!" >&2
    exit 1
fi
if [ "$HAVE_LIST" -eq 1 ] && [ "$HAVE_ENVS" -eq 1 ]; then
    echo "Fehler: --list und --envs gleichzeitig geht nicht, bitte nur eines angeben!" >&2
    exit 1
fi

# Installation prüfen, bevor irgendetwas davon geladen wird (als root): Ordner, Skripte und Lib müssen
# root gehören und dürfen für Gruppe und andere nicht schreibbar sein, sonst könnte jemand anderes
# Code als root ausführen lassen. Bewusst vor dem source und ohne die Lib (stat/id direkt).
if [ "$(id -u)" = "0" ]; then
    INSTALL_ERRORS=()
    for f in "$SCRIPT_DIR" "${SCRIPT_DIR}/backupAll.sh" "${SCRIPT_DIR}/exportDB.sh" "${SCRIPT_DIR}/dbtools-lib.sh"; do
        f=$(readlink -f "$f")
        f_uid=$(stat -c %u -- "$f" 2>/dev/null)
        f_mode=$(stat -c %a -- "$f" 2>/dev/null)
        if [ "$f_uid" != "0" ]; then
            INSTALL_ERRORS+=("'${f}' gehört nicht root. Abhilfe: chown -R root:root '${SCRIPT_DIR}'")
        fi
        if [ $((8#${f_mode:-777} & 8#022)) -ne 0 ]; then
            INSTALL_ERRORS+=("'${f}' ist für Gruppe oder andere schreibbar (Rechte ${f_mode:-unbekannt}). Abhilfe: chmod -R go-w '${SCRIPT_DIR}'")
        fi
    done
    if [ "${#INSTALL_ERRORS[@]}" -gt 0 ]; then
        echo "Fehler: Die Installation ist für den zentralen Lauf als root nicht sicher (sie muss root gehören und darf nur root beschreibbar sein), Abbruch:" >&2
        printf '  %s\n' "${INSTALL_ERRORS[@]}" >&2
        exit 1
    fi
fi

source "${SCRIPT_DIR}/dbtools-lib.sh" || exit 1

resolve_dirs

if is_root; then ROOT=1; else ROOT=0; fi

if [ -n "$BACKUP_ENVS" ]; then
    echo "Fehler: BACKUP_ENVS in der dbtools.conf wird nicht mehr unterstützt." >&2
    echo "Bitte die Umgebungen in eine backup.list übernehmen (z. B. in ~/db-tools-conf/backup.list)" >&2
    echo "mit der Zeile (Komma statt Leerzeichen): $(echo $BACKUP_ENVS | tr ' ' ',')" >&2
    echo "und BACKUP_ENVS aus der dbtools.conf entfernen. Alternativ: --envs $(echo $BACKUP_ENVS | tr ' ' ',')" >&2
    exit 1
fi

# KEEP_* der dbtools.conf prüfen: leer oder ganze Zahl, alles andere ist ein Fehler (sonst würde
# eine Tippfehler-Regel still ignoriert und mehr gelöscht als gedacht)
KEEP_ERRORS=()
for v in KEEP_DAILY KEEP_WEEKLY KEEP_MONTHLY KEEP_YEARLY KEEP_LAST; do
    if [ -n "${!v}" ] && ! [[ "${!v}" =~ ^[0-9]+$ ]]; then
        KEEP_ERRORS+=("${v}='${!v}' ist ungültig (erlaubt: leer oder eine ganze Zahl, 0 schaltet die Regel ab)")
    fi
done
if [ "${#KEEP_ERRORS[@]}" -gt 0 ]; then
    echo "Fehler in der dbtools.conf:" >&2
    printf '  %s\n' "${KEEP_ERRORS[@]}" >&2
    exit 1
fi

# GPG-Empfängerliste $1 (Komma, ohne Leerzeichen) prüfen: nur unkritische Zeichen (E-Mail-Adresse,
# Schlüssel-ID, Fingerabdruck), keine leeren Namen, nichts mit - am Anfang. Fehlergrund auf stdout.
check_recipients() {
    local list="$1" r
    local -a R
    case "$list" in
        ""|,*|*,|*,,*) echo "Die Empfängerliste '${list}' hat einen leeren Namen (Format: a@x.de,b@y.de, ohne Leerzeichen)"; return 1 ;;
    esac
    IFS=, read -ra R <<< "$list"
    for r in "${R[@]}"; do
        if ! [[ "$r" =~ ^[A-Za-z0-9@._+=][A-Za-z0-9@._+=-]*$ ]]; then
            echo "Empfänger '${r}' ist ungültig (erlaubt: E-Mail-Adresse, Schlüssel-ID oder Fingerabdruck mit A-Za-z0-9@._+=-, nicht mit - am Anfang)"
            return 1
        fi
    done
    return 0
}

if [ -n "$BACKUP_GPG_RECIPIENTS" ] && ! err=$(check_recipients "$BACKUP_GPG_RECIPIENTS"); then
    echo "Fehler in der dbtools.conf: BACKUP_GPG_RECIPIENTS: ${err}" >&2
    exit 1
fi

# BACKUP_MOUNTPOINT und BACKUP_PING_URL prüfen (leer = Funktion aus)
OPS_ERRORS=()
if [ -n "$BACKUP_MOUNTPOINT" ]; then
    case "$BACKUP_MOUNTPOINT" in
        /*) ;;
        *) OPS_ERRORS+=("BACKUP_MOUNTPOINT='${BACKUP_MOUNTPOINT}' muss ein absoluter Pfad sein") ;;
    esac
fi
if [ -n "$BACKUP_PING_URL" ] && ! [[ "$BACKUP_PING_URL" =~ ^https?://[^[:space:]]+$ ]]; then
    OPS_ERRORS+=("BACKUP_PING_URL muss mit http:// oder https:// beginnen und darf keine Leerzeichen enthalten")
fi
if [ "${#OPS_ERRORS[@]}" -gt 0 ]; then
    echo "Fehler in der dbtools.conf:" >&2
    printf '  %s\n' "${OPS_ERRORS[@]}" >&2
    exit 1
fi

# --- Listenparser ---

ERRORS=()
ENTRY_DIR=(); ENTRY_ENV=(); ENTRY_OPTS=(); ENTRY_LINE=()
ENTRY_OWNER=(); ENTRY_SUB=(); ENTRY_TARGET=(); ENTRY_ERR=()

# Wert $2 für den Schlüssel $1 prüfen, bei Fehler den Grund ausgeben und 1 zurückgeben
list_key_check() {
    case "${LIST_KEYS[$1]}" in
        name)
            if ! valid_name "$2"; then
                echo "Wert '${2}' für '${1}' ist ungültig (erlaubt: A-Z a-z 0-9 _ -, nicht mit - am Anfang)"
                return 1
            fi
            ;;
        none)
            if [ "$2" != "none" ]; then
                echo "Wert '${2}' für '${1}' ist ungültig (erlaubt: nur none)"
                return 1
            fi
            ;;
        recipients)
            [ "$2" = "none" ] && return 0
            local rerr
            if ! rerr=$(check_recipients "$2"); then
                echo "Wert für '${1}' ist ungültig: ${rerr} (oder none)"
                return 1
            fi
            ;;
        uint)
            if ! [[ "$2" =~ ^[0-9]+$ ]]; then
                echo "Wert '${2}' für '${1}' ist ungültig (erlaubt: eine ganze Zahl, 0 schaltet die Regel ab)"
                return 1
            fi
            ;;
    esac
    return 0
}

# Wert des Schlüssels $2 beim Eintrag $1 (leer, wenn nicht angegeben)
entry_opt() {
    local w
    for w in ${ENTRY_OPTS[$1]}; do
        [ "${w%%=*}" = "$2" ] && { printf '%s' "${w#*=}"; return 0; }
    done
    return 0
}

# Liste $1 einlesen. Pro Umgebung entsteht ein Eintrag (ENTRY_*), Fehler landen mit Zeilennummer in ERRORS.
parse_list() {
    local file="$1" line n=0 dir envs i o key val bad opts allowed e
    local -a F E KEYS_SEEN
    while IFS= read -r line || [ -n "$line" ]; do
        n=$((n + 1))
        line="${line%$'\r'}"
        read -ra F <<< "$line"
        [ "${#F[@]}" -eq 0 ] && continue
        case "${F[0]}" in "#"*) continue ;; esac
        bad=0
        opts=""
        KEYS_SEEN=()
        if [ "${#F[@]}" -eq 1 ]; then
            case "${F[0]}" in
                /*|"~"*)
                    ERRORS+=("Zeile ${n}: Hinter dem Pfad '${F[0]}' fehlen die Umgebungen (z. B. live,dev)")
                    continue ;;
            esac
            if [ "$ROOT" -eq 1 ]; then
                ERRORS+=("Zeile ${n}: Ein Eintrag ohne Pfad (nur Umgebungen) gibt es nur im Betrieb als normaler User, root lädt keine Configs aus der normalen Suche")
                continue
            fi
            dir=""
            envs="${F[0]}"
        else
            dir="${F[0]}"
            envs="${F[1]}"
            case "$dir" in
                "~/"*)
                    if [ "$ROOT" -eq 1 ]; then
                        ERRORS+=("Zeile ${n}: '~/' gibt es nur in Listen für normale User, als root bitte einen absoluten Pfad angeben")
                        continue
                    fi
                    dir="${HOME}/${dir#"~/"}" ;;
                /*) ;;
                *)
                    ERRORS+=("Zeile ${n}: Der Pfad '${dir}' muss absolut sein (oder mit ~/ beginnen)")
                    continue ;;
            esac
            [ "${#dir}" -gt 1 ] && dir="${dir%/}"
            for ((i = 2; i < ${#F[@]}; i++)); do
                o="${F[$i]}"
                case "$o" in
                    *=*) ;;
                    *)
                        ERRORS+=("Zeile ${n}: '${o}' ist kein schlüssel=wert. Pfade mit Leerzeichen werden nicht unterstützt, gegebenenfalls einen Symlink ohne Leerzeichen anlegen")
                        bad=1; continue ;;
                esac
                key="${o%%=*}"; val="${o#*=}"
                if [ -z "${LIST_KEYS[$key]+x}" ]; then
                    allowed=$(printf '%s\n' "${!LIST_KEYS[@]}" | sort | paste -sd' ')
                    ERRORS+=("Zeile ${n}: Unbekannter Schlüssel '${key}' (erlaubt: ${allowed})")
                    bad=1; continue
                fi
                case " ${KEYS_SEEN[*]} " in
                    *" ${key} "*) ERRORS+=("Zeile ${n}: Schlüssel '${key}' kommt mehrfach vor"); bad=1; continue ;;
                esac
                KEYS_SEEN+=("$key")
                if ! val_err=$(list_key_check "$key" "$val"); then
                    ERRORS+=("Zeile ${n}: ${val_err}")
                    bad=1; continue
                fi
                opts+="${opts:+ }${key}=${val}"
            done
        fi
        case "$envs" in
            ""|,*|*,|*,,*)
                ERRORS+=("Zeile ${n}: Die Umgebungsliste '${envs}' hat einen leeren Namen")
                continue ;;
        esac
        IFS=, read -ra E <<< "$envs"
        for e in "${E[@]}"; do
            if ! valid_name "$e"; then
                ERRORS+=("Zeile ${n}: Ungültiger Umgebungsname '${e}' (erlaubt: A-Z a-z 0-9 _ -, nicht mit - am Anfang; Namen ohne Komma und Leerzeichen)$(case "$envs" in */*) echo '. Pfade mit Leerzeichen werden nicht unterstützt, gegebenenfalls einen Symlink ohne Leerzeichen anlegen' ;; esac)")
                bad=1
            fi
        done
        [ "$bad" -eq 1 ] && continue
        for e in "${E[@]}"; do
            ENTRY_DIR+=("$dir"); ENTRY_ENV+=("$e"); ENTRY_OPTS+=("$opts"); ENTRY_LINE+=("$n")
        done
    done < "$file"
}

# --- Quelle der Einträge ---

if [ "$HAVE_ENVS" -eq 1 ]; then
    if [ "$ROOT" -eq 1 ]; then
        echo "Fehler: --envs gibt es nur im Betrieb als normaler User. Als root bitte eine Liste mit absoluten Pfaden (--list oder /etc/db-tools/backup.list) verwenden." >&2
        exit 1
    fi
    LIST_SRC="--envs"
    parse_list <(printf '%s\n' "$ENVS_ARG")
else
    if [ "$HAVE_LIST" -eq 1 ]; then
        LIST_PATH="$LIST_FILE"
        if [ ! -f "$LIST_PATH" ] || [ ! -r "$LIST_PATH" ]; then
            echo "Fehler: Die Liste '${LIST_PATH}' existiert nicht oder ist nicht lesbar!" >&2
            exit 1
        fi
    elif ! LIST_PATH=$(find_conf backup.list); then
        echo "Fehler: Nichts zu sichern, keine backup.list gefunden (gesucht in $(conf_search_text)). Alternativ --list <datei> oder --envs a,b angeben." >&2
        exit 1
    fi
    LIST_SRC="$LIST_PATH"
    # Als root muss die Liste root gehören und darf für Gruppe/andere nicht schreibbar sein
    if [ "$ROOT" -eq 1 ]; then
        mode=$(file_mode "$LIST_PATH")
        if [ "$(file_owner_uid "$LIST_PATH")" != "0" ]; then
            echo "Fehler: Die Liste '${LIST_PATH}' gehört nicht root, der zentrale Lauf bricht ab. Abhilfe: chown root '${LIST_PATH}'" >&2
            exit 1
        fi
        if [ $((8#${mode:-777} & 8#022)) -ne 0 ]; then
            echo "Fehler: Die Liste '${LIST_PATH}' ist für Gruppe oder andere schreibbar (Rechte ${mode}), der zentrale Lauf bricht ab. Abhilfe: chmod go-w '${LIST_PATH}'" >&2
            exit 1
        fi
    fi
    parse_list "$LIST_PATH"
fi

if [ "${#ERRORS[@]}" -gt 0 ]; then
    echo "Fehler in ${LIST_SRC}:" >&2
    printf '  %s\n' "${ERRORS[@]}" >&2
    exit 1
fi
if [ "${#ENTRY_ENV[@]}" -eq 0 ]; then
    echo "Fehler: Nichts zu sichern, ${LIST_SRC} enthält keine Einträge!" >&2
    exit 1
fi

# --- Planung: Besitzer, Zielordner, Duplikate ---

declare -A SEEN
for i in "${!ENTRY_ENV[@]}"; do
    dir="${ENTRY_DIR[$i]}"; env="${ENTRY_ENV[$i]}"
    sub=$(entry_opt "$i" subdir)
    owner=""
    if [ "$ROOT" -eq 1 ]; then
        conf="${dir}/db_${env}.conf"
        if [ -L "$conf" ] || [ ! -f "$conf" ]; then
            ENTRY_ERR[$i]="Config '${conf}' nicht gefunden (Symlinks werden im zentralen Lauf nicht verwendet)"
        else
            owner=$(file_owner "$conf")
            if [ -z "$sub" ]; then
                sub="$owner"
                if ! valid_name "$sub"; then
                    ENTRY_ERR[$i]="Der Besitzer '${owner}' von '${conf}' ist als Ordnername ungültig, bitte subdir= in der Liste angeben"
                fi
            fi
        fi
        ENTRY_OWNER[$i]="$owner"
    fi
    ENTRY_SUB[$i]="$sub"
    if [ -n "$sub" ]; then
        ENTRY_TARGET[$i]="${BACKUP_DIR}/${sub}/db-dumps"
    elif [ "$ROOT" -eq 0 ]; then
        ENTRY_TARGET[$i]="$BACKUP_DIR"
    else
        ENTRY_TARGET[$i]=""
    fi
    if [ -n "${ENTRY_TARGET[$i]}" ]; then
        key="${ENTRY_TARGET[$i]}|${env}"
        if [ -n "${SEEN[$key]+x}" ]; then
            ERRORS+=("Umgebung '${env}' kommt doppelt in ${ENTRY_TARGET[$i]} vor (Zeile ${SEEN[$key]} und Zeile ${ENTRY_LINE[$i]}), die Dumps würden sich vermischen")
        else
            SEEN[$key]="${ENTRY_LINE[$i]}"
        fi
    fi
done
if [ "${#ERRORS[@]}" -gt 0 ]; then
    echo "Fehler in ${LIST_SRC}:" >&2
    printf '  %s\n' "${ERRORS[@]}" >&2
    exit 1
fi

# --- Mountpoint prüfen, bevor irgendetwas geschrieben wird ---

if [ -n "$BACKUP_MOUNTPOINT" ] && ! mountpoint -q -- "$BACKUP_MOUNTPOINT"; then
    echo "Fehler: BACKUP_MOUNTPOINT '${BACKUP_MOUNTPOINT}' ist kein Mountpoint (Mount fehlt?). Es wurde nichts gesichert, damit nicht auf die lokale Platte geschrieben wird." >&2
    exit 1
fi

# --- Verschlüsselung: Empfänger je Eintrag und früher Schlüsselcheck ---

# Wirksame GPG-Empfänger des Eintrags $1: Liste vor dbtools.conf, gpg=none schaltet ab. Leer heißt unverschlüsselt.
entry_gpg() {
    local v
    v=$(entry_opt "$1" gpg)
    [ "$v" = "none" ] && return 0
    printf '%s' "${v:-$BACKUP_GPG_RECIPIENTS}"
}

# Prüft, ob für den Empfänger $1 ein Schlüssel im Schlüsselbund liegt, der sich wirklich zum
# Verschlüsseln eignet (nicht abgelaufen, nicht widerrufen). Probeweise Verschlüsselung statt
# Auswerten der Schlüsselliste: gpg selbst entscheidet, was nutzbar ist. Fehlergrund auf stdout.
gpg_recipient_usable() {
    local out
    if ! out=$(printf 'x' | gpg --batch --quiet --trust-model always --encrypt --recipient "$1" 2>&1 >/dev/null); then
        printf '%s' "$out" | head -n 3
        return 1
    fi
    return 0
}

# Vor dem ersten Dump: ist Verschlüsselung angefordert, muss gpg da sein, der Lauf zentral (als root)
# oder als User mit dessen Schlüsselbund stattfinden und jeder Empfänger nutzbar sein. Sonst Abbruch, es wird nichts unverschlüsselt abgelegt.
if [ "$DRY_RUN" -eq 0 ]; then
    declare -A GPG_CHECKED=()
    GPG_ERRORS=()
    for i in "${!ENTRY_ENV[@]}"; do
        rec=$(entry_gpg "$i")
        [ -n "$rec" ] || continue
        if ! command -v gpg >/dev/null 2>&1; then
            GPG_ERRORS+=("gpg ist nicht installiert, wird für die Verschlüsselung aber benötigt")
            break
        fi
        IFS=, read -ra R <<< "$rec"
        for r in "${R[@]}"; do
            [ -n "${GPG_CHECKED[$r]+x}" ] && continue
            GPG_CHECKED[$r]=1
            if ! err=$(gpg_recipient_usable "$r"); then
                GPG_ERRORS+=("Empfänger '${r}': kein nutzbarer Schlüssel im Schlüsselbund von $(id -un) (fehlt, abgelaufen oder widerrufen). Abhilfe: gpg --import <schluessel.pub>. ${err}")
            fi
        done
    done
    if [ "${#GPG_ERRORS[@]}" -gt 0 ]; then
        echo "Fehler: Verschlüsselung angefordert, aber nicht möglich. Es wurde kein Dump erstellt:" >&2
        printf '  %s\n' "${GPG_ERRORS[@]}" >&2
        exit 1
    fi
fi

# --- Lauf ---

# Ein Eintrag als root: Export mit den Rechten des Config-Besitzers, Dump (unkomprimiert) über
# stdout, root komprimiert und schreibt. Root lädt keine Account-Datei, den PREFIX liest es nur
# per grep (conf_value) und prüft ihn auf unkritische Zeichen. OUTPUT = Meldungen für den Fehlerfall.
backup_entry_root() {
    local i="$1" dir env conf owner prefix target file errf rc rec r
    local -a R ropts=()
    dir="${ENTRY_DIR[$i]}"; env="${ENTRY_ENV[$i]}"; owner="${ENTRY_OWNER[$i]}"; target="${ENTRY_TARGET[$i]}"
    conf="${dir}/db_${env}.conf"
    if [ -n "${ENTRY_ERR[$i]}" ]; then
        OUTPUT="${ENTRY_ERR[$i]}"
        return 1
    fi
    prefix=$(conf_value "$conf" PREFIX)
    if ! [[ "$prefix" =~ ^[A-Za-z0-9._-]+$ ]]; then
        OUTPUT="PREFIX in '${conf}' fehlt oder enthält andere Zeichen als A-Za-z0-9._- (als root wird die Config nicht ausgeführt, nur gelesen)"
        return 1
    fi
    if ! OUTPUT=$(mkdir -p "$target" 2>&1); then
        return 1
    fi
    file="${target}/$(dump_file_name "$prefix")"
    rec=$(entry_gpg "$i")
    errf=$(mktemp "${TMPDIR:-/tmp}/dbtools-backup.XXXXXX") || { OUTPUT="Temporäre Datei nicht anlegbar"; return 1; }
    if [ -n "$rec" ]; then
        # Verschlüsselt wird erst hier bei root (nach dem Komprimieren), der Account bekommt den Dump nie.
        # -z 0: nicht erneut komprimieren. Schlüsselbund = das des laufenden Users (root).
        file+=".gpg"
        IFS=, read -ra R <<< "$rec"
        for r in "${R[@]}"; do ropts+=(--recipient "$r"); done
        { runuser -u "$owner" -- "${SCRIPT_DIR}/exportDB.sh" "$env" --stdout --conf-dir "$dir" </dev/null | gzip | gpg --batch --quiet --trust-model always -z 0 --encrypt "${ropts[@]}" > "$file"; } 2>"$errf"
    else
        { runuser -u "$owner" -- "${SCRIPT_DIR}/exportDB.sh" "$env" --stdout --conf-dir "$dir" </dev/null | gzip > "$file"; } 2>"$errf"
    fi
    rc=$?
    OUTPUT=$(cat "$errf")
    rm -f -- "$errf"
    if [ "$rc" -ne 0 ]; then
        rm -f -- "$file"
        return 1
    fi
    return 0
}

# Ein Eintrag als normaler User: exportDB.sh schreibt selbst
backup_entry_user() {
    local i="$1" args rec r prefix file errf rc conf
    local -a R ropts=()
    rec=$(entry_gpg "$i")
    if [ -n "$rec" ]; then
        # Verschlüsselt: wie beim zentralen Lauf über stdout, gzip, gpg (Schlüsselbund des Users)
        prefix=$(entry_prefix "$i")
        if [ -z "$prefix" ]; then
            OUTPUT="PREFIX der Umgebung '${ENTRY_ENV[$i]}' nicht lesbar oder enthält andere Zeichen als A-Za-z0-9._-"
            return 1
        fi
        if ! OUTPUT=$(mkdir -p "${ENTRY_TARGET[$i]}" 2>&1); then
            return 1
        fi
        file="${ENTRY_TARGET[$i]}/$(dump_file_name "$prefix").gpg"
        args=("${ENTRY_ENV[$i]}" --stdout)
        [ -n "${ENTRY_DIR[$i]}" ] && args+=(--conf-dir "${ENTRY_DIR[$i]}")
        IFS=, read -ra R <<< "$rec"
        for r in "${R[@]}"; do ropts+=(--recipient "$r"); done
        errf=$(mktemp "${TMPDIR:-/tmp}/dbtools-backup.XXXXXX") || { OUTPUT="Temporäre Datei nicht anlegbar"; return 1; }
        { "${SCRIPT_DIR}/exportDB.sh" "${args[@]}" </dev/null | gzip | gpg --batch --quiet --trust-model always -z 0 --encrypt "${ropts[@]}" > "$file"; } 2>"$errf"
        rc=$?
        OUTPUT=$(cat "$errf")
        rm -f -- "$errf"
        if [ "$rc" -ne 0 ]; then
            rm -f -- "$file"
            return 1
        fi
        return 0
    fi
    args=("${ENTRY_ENV[$i]}" --no-encrypt --out "${ENTRY_TARGET[$i]}")
    [ -n "${ENTRY_DIR[$i]}" ] && args+=(--conf-dir "${ENTRY_DIR[$i]}")
    OUTPUT=$("${SCRIPT_DIR}/exportDB.sh" "${args[@]}" </dev/null 2>&1)
}


# --- Housekeeping ---

# Endungen der eigenen Dumps (eine Stelle)
DUMP_EXTS=(".sql.gz" ".sql.gz.gpg")

# Wert der Regel $2 (daily, weekly, monthly, yearly, last) beim Eintrag $1: Liste vor dbtools.conf,
# keep=none schaltet alles ab. Gibt eine ganze Zahl aus, 0 heißt aus.
hk_value() {
    local i="$1" rule="$2" v var
    if [ "$(entry_opt "$i" keep)" = "none" ]; then echo 0; return; fi
    v=$(entry_opt "$i" "keep_${rule}")
    if [ -z "$v" ]; then
        var="KEEP_${rule^^}"
        v="${!var}"
    fi
    echo $((10#${v:-0}))
}

# Zeitstempel JJJJMMTTHH (Sortierschlüssel) des Dateinamens $1, wenn er zu einem eigenen Dump mit
# dem Präfix $2 gehört. Datum und Stunde müssen echt sein. Nichts ausgeben heißt: fremde Datei.
hk_stamp() {
    local name="$1" prefix="$2" rest ext base
    [[ "$name" == "$prefix"-* ]] || return 0
    rest="${name#"$prefix"-}"
    for ext in "${DUMP_EXTS[@]}"; do
        [[ "$rest" == *"$ext" ]] || continue
        base="${rest%"$ext"}"
        [[ "$base" =~ ^([0-9]{4})-([0-9]{2})-([0-9]{2})-([0-9]{2})Uhr$ ]] || return 0
        [ $((10#${BASH_REMATCH[4]})) -le 23 ] || return 0
        date -d "${BASH_REMATCH[1]}-${BASH_REMATCH[2]}-${BASH_REMATCH[3]}" >/dev/null 2>&1 || return 0
        printf '%s%s%s%s' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}"
        return 0
    done
}

# Zu löschende Dumps im Ordner $1 für das Präfix $2 mit den Aufbewahrungswerten $3..$7 (täglich,
# wöchentlich, monatlich, jährlich, letzte) ermitteln. Ergebnis: Array HK_DELETE. Datum immer aus
# dem Dateinamen. Zeiträume ohne Backup zählen nicht mit (es zählen die jüngsten Zeiträume, in denen
# es ein Backup gibt). Der neueste Stand bleibt immer.
hk_select() {
    local target="$1" prefix="$2" kd="$3" kw="$4" km="$5" ky="$6" kl="$7"
    local f name stamp s n b day rule limit
    local -A STAMP_OF=() WEEK_OF=() KEEP_S=() SEEN=() HAVE=()
    local -a ST=()
    HK_DELETE=()
    [ -d "$target" ] || return 0
    for f in "$target"/*; do
        [ -f "$f" ] && [ ! -L "$f" ] || continue
        name="${f##*/}"
        stamp=$(hk_stamp "$name" "$prefix")
        [ -n "$stamp" ] || continue
        STAMP_OF["$f"]="$stamp"
        HAVE["$stamp"]=1
    done
    [ "${#HAVE[@]}" -gt 0 ] || return 0
    mapfile -t ST < <(printf '%s\n' "${!HAVE[@]}" | sort -r)
    KEEP_S["${ST[0]}"]=1
    n=0
    for s in "${ST[@]}"; do
        [ "$n" -lt "$kl" ] && KEEP_S["$s"]=1
        n=$((n + 1))
    done
    for rule in daily weekly monthly yearly; do
        case "$rule" in daily) limit="$kd" ;; weekly) limit="$kw" ;; monthly) limit="$km" ;; yearly) limit="$ky" ;; esac
        [ "$limit" -gt 0 ] || continue
        SEEN=(); n=0
        for s in "${ST[@]}"; do
            day="${s:0:8}"
            case "$rule" in
                daily) b="$day" ;;
                weekly)
                    if [ -z "${WEEK_OF[$day]}" ]; then
                        WEEK_OF["$day"]=$(date -d "${day:0:4}-${day:4:2}-${day:6:2}" +%G-%V)
                    fi
                    b="${WEEK_OF[$day]}" ;;
                monthly) b="${s:0:6}" ;;
                yearly) b="${s:0:4}" ;;
            esac
            [ -n "${SEEN[$b]+x}" ] && continue
            SEEN["$b"]=1
            n=$((n + 1))
            [ "$n" -le "$limit" ] && KEEP_S["$s"]=1
        done
    done
    while IFS= read -r f; do
        [ -z "${KEEP_S[${STAMP_OF[$f]}]+x}" ] && HK_DELETE+=("$f")
    done < <(printf '%s\n' "${!STAMP_OF[@]}" | sort)
}

# PREFIX des Eintrags $1 (gelesen, nicht geladen). Leer, wenn er fehlt oder unkritische Zeichen verletzt.
entry_prefix() {
    local i="$1" conf prefix
    if [ -n "${ENTRY_DIR[$i]}" ]; then
        conf="${ENTRY_DIR[$i]}/db_${ENTRY_ENV[$i]}.conf"
    else
        conf=$(find_conf "db_${ENTRY_ENV[$i]}.conf") || return 0
    fi
    prefix=$(conf_value "$conf" PREFIX)
    [[ "$prefix" =~ ^[A-Za-z0-9._-]+$ ]] && printf '%s' "$prefix"
    return 0
}

# Housekeeping für den Eintrag $1 (nur aufrufen, wenn sein Dump erfolgreich war oder im --dry-run).
# Ohne aktive Regel passiert nichts. Im --dry-run werden die Dateien nur genannt. Fehler in OUTPUT.
HK_DRY_COUNT=0
HK_ACTIVE_ENTRIES=0
hk_entry() {
    local i="$1" kd kw km ky kl prefix f
    kd=$(hk_value "$i" daily); kw=$(hk_value "$i" weekly); km=$(hk_value "$i" monthly)
    ky=$(hk_value "$i" yearly); kl=$(hk_value "$i" last)
    [ $((kd + kw + km + ky + kl)) -gt 0 ] || return 0
    HK_ACTIVE_ENTRIES=$((HK_ACTIVE_ENTRIES + 1))
    prefix=$(entry_prefix "$i")
    if [ -z "$prefix" ]; then
        OUTPUT="PREFIX der Umgebung '${ENTRY_ENV[$i]}' nicht lesbar, Housekeeping übersprungen"
        return 1
    fi
    hk_select "${ENTRY_TARGET[$i]}" "$prefix" "$kd" "$kw" "$km" "$ky" "$kl"
    OUTPUT=""
    for f in "${HK_DELETE[@]}"; do
        if [ "$DRY_RUN" -eq 1 ]; then
            echo "würde löschen: ${f}"
            HK_DRY_COUNT=$((HK_DRY_COUNT + 1))
        elif ! rm -f -- "$f"; then
            OUTPUT+="${OUTPUT:+$'\n'}Konnte '${f}' nicht löschen"
        fi
    done
    [ -z "$OUTPUT" ]
}

set -o pipefail
FAILED=()
TOTAL=0
DETAILS=""
for i in "${!ENTRY_ENV[@]}"; do
    TOTAL=$((TOTAL + 1))
    label="${ENTRY_ENV[$i]}"
    [ -n "${ENTRY_SUB[$i]}" ] && label="${ENTRY_SUB[$i]}/${label}"
    if [ "$DRY_RUN" -eq 1 ]; then
        OUTPUT="${ENTRY_ERR[$i]}"
        [ -z "$OUTPUT" ]
    elif [ "$ROOT" -eq 1 ]; then
        backup_entry_root "$i"
    else
        backup_entry_user "$i"
    fi
    rc=$?
    # Housekeeping nur nach erfolgreichem Dump (im --dry-run läuft kein Dump)
    [ "$rc" -eq 0 ] && { hk_entry "$i"; rc=$?; }
    if [ "$rc" -ne 0 ]; then
        FAILED+=("$label")
        DETAILS+=$'\n'"--- ${label}:"$'\n'"${OUTPUT}"$'\n'
    fi
done

if [ "$DRY_RUN" -eq 1 ]; then
    [ "$HK_ACTIVE_ENTRIES" -eq 0 ] && echo "Housekeeping ist aus (kein KEEP_* gesetzt oder keep=none), es würde nichts gelöscht."
    echo "Trockenlauf: ${HK_DRY_COUNT} Datei(en) würden gelöscht, es wurde nichts verändert."
fi

if [ "${#FAILED[@]}" -gt 0 ]; then
    echo "$([ "$DRY_RUN" -eq 1 ] && echo Trockenlauf || echo Backup): ${#FAILED[@]} von ${TOTAL} fehlgeschlagen: ${FAILED[*]}" >&2
    printf '%s' "$DETAILS" >&2
    exit 1
fi

# Ab hier: vollständig erfolgreich. Trockenlauf schreibt und pingt nichts.
[ "$DRY_RUN" -eq 1 ] && exit 0

# Statusdatei: Zeitstempel des letzten vollständig erfolgreichen Laufs
if ! { mkdir -p "$BACKUP_DIR" && date '+%Y-%m-%d %H:%M:%S' > "${BACKUP_DIR}/.last-success"; } 2>/dev/null; then
    echo "Fehler: Statusdatei '${BACKUP_DIR}/.last-success' konnte nicht geschrieben werden (die Backups selbst sind fertig)." >&2
    exit 1
fi

# Ping: Fehler hier lassen den Lauf erfolgreich, es gibt nur eine Meldung
if [ -n "$BACKUP_PING_URL" ]; then
    if ! ping_err=$(curl -fsS -m 10 -o /dev/null -- "$BACKUP_PING_URL" 2>&1); then
        echo "Warnung: Ping an BACKUP_PING_URL fehlgeschlagen (das Backup selbst war erfolgreich): ${ping_err}" >&2
    fi
fi
