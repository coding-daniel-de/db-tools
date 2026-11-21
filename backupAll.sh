#!/bin/bash
# Sichert Datenbank-Umgebungen nach BACKUP_DIR, gedacht für Cron. Bei Erfolg komplett still, bei
# Fehlern Meldung auf stderr und Exit 1 (Cron schickt dann eine Mail an MAILTO). Ein fehlgeschlagener
# Eintrag stoppt die anderen nicht.
# Nutzung: backupAll.sh [--list datei | --envs a,b]   (Hilfe: --help)

# Dumps und Ordner nur für den Besitzer, in allen Modi. Kein chown/chmod im Skript.
umask 077

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

usage() {
    cat <<EOF
Nutzung: $0 [--list datei | --envs a,b] [--help]

  --list datei   Backup-Liste verwenden (statt backup.list aus der Config-Suche)
  --envs a,b     Umgebungen direkt angeben (Namen der db_<name>.conf), ohne Liste.
                 Nur als normaler User.
  (ohne beides)  backup.list über die Config-Suche (~/db-tools-conf/, conf/, Installations-
                 ordner, als root zuletzt /etc/db-tools/). Findet sich keine: Fehler.

--list und --envs zusammen ist ein Fehler.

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
EOF
}

# Erlaubte Schlüssel der backup.list mit Prüfart. Jeder Teil trägt hier seine Schlüssel ein
# (Teil 2: keep*, Teil 3: gpg). Prüfarten: name (A-Za-z0-9_-), siehe list_key_check.
declare -A LIST_KEYS=(
    [subdir]=name
)

# --- Optionen ---
LIST_FILE=""
ENVS_ARG=""
HAVE_LIST=0
HAVE_ENVS=0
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

# --- Lauf ---

# Ein Eintrag als root: Export mit den Rechten des Config-Besitzers, Dump (unkomprimiert) über
# stdout, root komprimiert und schreibt. Root lädt keine Account-Datei, den PREFIX liest es nur
# per grep (conf_value) und prüft ihn auf unkritische Zeichen. OUTPUT = Meldungen für den Fehlerfall.
backup_entry_root() {
    local i="$1" dir env conf owner prefix target file errf rc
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
    errf=$(mktemp "${TMPDIR:-/tmp}/dbtools-backup.XXXXXX") || { OUTPUT="Temporäre Datei nicht anlegbar"; return 1; }
    { runuser -u "$owner" -- "${SCRIPT_DIR}/exportDB.sh" "$env" --stdout --conf-dir "$dir" </dev/null | gzip > "$file"; } 2>"$errf"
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
    local i="$1" args
    args=("${ENTRY_ENV[$i]}" --no-encrypt --out "${ENTRY_TARGET[$i]}")
    [ -n "${ENTRY_DIR[$i]}" ] && args+=(--conf-dir "${ENTRY_DIR[$i]}")
    OUTPUT=$("${SCRIPT_DIR}/exportDB.sh" "${args[@]}" </dev/null 2>&1)
}

set -o pipefail
FAILED=()
TOTAL=0
DETAILS=""
for i in "${!ENTRY_ENV[@]}"; do
    TOTAL=$((TOTAL + 1))
    label="${ENTRY_ENV[$i]}"
    [ -n "${ENTRY_SUB[$i]}" ] && label="${ENTRY_SUB[$i]}/${label}"
    if [ "$ROOT" -eq 1 ]; then
        backup_entry_root "$i"
    else
        backup_entry_user "$i"
    fi
    if [ $? -ne 0 ]; then
        FAILED+=("$label")
        DETAILS+=$'\n'"--- ${label}:"$'\n'"${OUTPUT}"$'\n'
    fi
done

if [ "${#FAILED[@]}" -gt 0 ]; then
    echo "Backup: ${#FAILED[@]} von ${TOTAL} fehlgeschlagen: ${FAILED[*]}" >&2
    printf '%s' "$DETAILS" >&2
    exit 1
fi
