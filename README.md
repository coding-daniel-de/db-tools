# db-tools

Kleine Shell-Skripte zum Exportieren und Importieren von MySQL/MariaDB-Datenbanken über verschiedene Umgebungen hinweg (z. B. dev, update, live).

## Installation

Damit die Tools ohne Pfad aufrufbar sind, legt `install.sh` Symlinks in einem Ordner im `PATH` an:

```
./install.sh                  # nach ~/bin
./install.sh ~/.local/bin     # in einen anderen Ordner
./install.sh --path           # dazu ~/bin ohne Rückfrage in den PATH der ~/.bashrc eintragen
sudo ./install.sh --global    # für alle Accounts eines Servers, siehe "Globale Installation"
```

Die Befehle: `db-export` (`exportDB.sh`), `db-import` (`importDB.sh`) und `db-decrypt` (`decryptDB.sh`), `db-sql` (`sqlDB.sh`, SQL ausführen oder mysql-Shell, siehe unten), `db-send` (`sendDB.sh`) und `db-fetch` (`fetchDB.sh`), `db-configs` (`configsDB.sh`, Übersicht aller Configs) sowie `db-init-config` (`initConfigDB.sh`, legt den User-Ordner `~/db-tools-conf/` an, siehe unten). `backupAll.sh` bekommt keinen Symlink, es läuft per Cron mit vollem Pfad. Der Zielordner wird bei Bedarf angelegt. Liegt er nicht im `PATH`, fragt `install.sh` im Terminal, ob es den Eintrag in die `~/.bashrc` schreiben soll (mit `--path` ohne Rückfrage; der Eintrag trägt einen Marker (`# bin-path`, derselbe wie bei remote-tools) und kommt nie doppelt). Ohne Terminal und ohne `--path` zeigt es nur die passende Zeile (`~/.profile` nimmt `~/bin` und `~/.local/bin` auf Debian/Ubuntu nur auf, wenn der Ordner beim Login schon existiert). Bindet die Datei, die bash beim Login liest (`~/.bash_profile`, sonst `~/.bash_login`, sonst `~/.profile`), die `~/.bashrc` nicht ein, schlägt `install.sh` (nach Rückfrage, mit `--path` ohne) die Zeile `[ -f ~/.bashrc ] && . ~/.bashrc` dort vor, sonst fehlt der PATH-Eintrag beim SSH-Login (typisch bei einem eigenen `.bash_profile`). Die Hilfsfunktionen dafür stehen in `lib/shell-setup.sh`, laufen ohne `realpath` und ergänzen nur. Ein erneuter Aufruf ist gefahrlos; existiert am Ziel schon etwas anderes (fremde Datei, Symlink woandershin), bricht `install.sh` ab und überschreibt nichts.

**Tab-Vervollständigung:** `install.sh` trägt außerdem eine Source-Zeile für `dbtools-completion.sh` in die `~/.bashrc` ein (Rückfrage im Terminal, mit `--path` ohne; kommt nie doppelt, erkennbar am Kommentar `# db-tools: Tab-Vervollständigung`). Danach vervollständigt `db-sql <TAB>` die Umgebungen (und `--file` Dateien), `db-import <TAB>` und `db-export <TAB>` die Datenbank-Umgebungen (dazu die reservierten Wörter `ddev` bzw. `ddev`/`decrypt`, nur wo das Skript sie akzeptiert), `db-send <TAB>` und `db-fetch <TAB>` die Server, `--from`/`--env` die Umgebungen und `--out` Ordner. Die Namen werden erst beim Tab-Druck gelesen, nicht beim Shell-Start.

### Globale Installation (Server mit mehreren Accounts)

Auf einem Server mit mehreren Web-Accounts werden die Tools einmal installiert, die Configs liegen pro Account in dessen Home (`~/db-tools-conf/`).

```
sudo git clone <repo-url> /opt/db-tools     # Besitzer des Klons: der User, der später "git pull" macht
cd /opt/db-tools && sudo ./install.sh --global
# danach in jedem Account, als dieser User:
db-init-config                              # legt ~/db-tools-conf/ mit den Vorlagen an
db-init-config live                         # dazu db_live.conf aus der Vorlage, danach Zugangsdaten eintragen
```

- `--global` legt die Symlinks (inkl. `db-init-config`) in `/usr/local/bin` an, ein PATH-Eintrag oder eine Änderung an `~/.bashrc` und Login-Dateien ist nicht nötig. Es braucht root (`sudo`, das Skript ruft es nicht selbst auf) und lässt sich nicht mit `--path` oder einem Zielordner kombinieren.
- Vorher prüft `install.sh`, ob die Installation für andere Accounts erreichbar ist: jeder Ordner auf dem Weg zum Repo hat für "andere" das `x`-Recht, die Skripte sind lesbar und ausführbar, `dbtools-lib.sh`, `dbtools-completion.sh` und die Vorlagen lesbar. Sonst bricht es ab, ohne etwas anzulegen oder Rechte zu ändern, und empfiehlt den Klon nach `/opt/db-tools` (liegt das Repo z. B. in `/home/<user>/`, ist es für die anderen Accounts meist nicht erreichbar). Rechte setzt das Skript nie selbst, es kopiert auch nichts. Die Konfliktprüfung bleibt: eine fremde Datei am Ziel führt zum Abbruch.
- **`/etc/db-tools/` (Entscheidung):** `--global` legt den Ordner `/etc/db-tools/` an (root, `755`) und kopiert `backup.list.example` und `dbtools.conf.example` als Vorlage hinein (`644`). Bestehende Dateien werden nie überschrieben (Meldung "Schon vorhanden"), und es entsteht nie eine fertige `backup.list`: Die kopiert der Admin selbst (`cp backup.list.example backup.list`) und passt sie an, sie muss root gehören und nur root beschreibbar sein. Grund: Die zentrale Liste und die root-`dbtools.conf` liegen dort, wo `backupAll.sh` als root sie sucht, und die Vorlagen sind gleich zur Hand. Ist `/etc/db-tools` schon etwas anderes als ein Ordner, bricht `install.sh` vor dem Anlegen ab.
- **Tab-Vervollständigung:** Existiert `/etc/bash_completion.d/` (Paket `bash-completion`), legt `--global` dort den Symlink `db-tools` auf `dbtools-completion.sh` an. Sie gilt für alle Accounts ab der nächsten Shell, und ein `git pull` aktualisiert sie, weil der Symlink auf die Datei im Repo zeigt. Fehlt der Ordner, fragt `install.sh` im Terminal, ob es stattdessen `/etc/profile.d/db-tools.sh` anlegen soll (kleine Datei mit Guard, nur interaktives Bash, `source` auf die Datei im Repo; gilt nur für Login-Shells, also z. B. SSH). Ohne Terminal oder bei "nein" gibt es nur die Zeile für die `~/.bashrc` des jeweiligen Accounts. Eine fremde Datei am Ziel führt wie bei den Befehlen zum Abbruch vor dem Anlegen. Erneut `install.sh --global` brauchen Sie nur bei Änderungen an den Verknüpfungen (z. B. neuer Befehl).
- **Updates:** `git pull` im Repo-Ordner, als Besitzer des Klons. Die Symlinks zeigen auf die Skripte, ein erneutes `install.sh --global` ist nur bei neuen Befehlen nötig (und gefahrlos). Neue Vorlagen kommen mit `db-init-config --templates` in den User-Ordner.
- Die Configs der Accounts sind nicht Teil der Installation. `db_*.conf` enthält Passwörter, deshalb warnt jedes Tool beim Laden, wenn Gruppe oder andere ein Recht daran haben (`CHECK_CONF_PERMS`). Bei dieser Warnung: `chmod 600 ~/db-tools-conf/db_*.conf`.

### Eigene Configs anlegen (`db-init-config`)

```
db-init-config [name] [--templates]

db-init-config                    ~/db-tools-conf/ (Rechte 700) anlegen und die fehlenden Vorlagen hineinkopieren
db-init-config live               zusätzlich db_live.conf aus der Vorlage anlegen (Rechte 600), Pfad wird genannt
db-init-config --templates        die drei Vorlagen auf den Stand der Installation bringen
```

- Kopiert werden `db_template.conf`, `remote_template.conf` und `dbtools.conf.example` aus `conf/` der Installation. Vorhandene Dateien werden nie überschrieben, der Befehl meldet je Datei "Angelegt" oder "Schon vorhanden"; ein wiederholter Aufruf ändert nichts.
- `db-init-config <name>`: Name wie bei den anderen Tools (`A-Z a-z 0-9 . _ -`), reserviert sind `ddev`, `decrypt` (Import) und `template`. Existiert `db_<name>.conf` schon, bricht der Befehl ab und ändert nichts. Die Datei wird nicht geöffnet, DB_HOST, DB_USER, DB_PASS, DB_NAME und PREFIX trägt der User selbst ein. Eine `remote_<name>.conf` für `db-send`/`db-fetch` entsteht durch Kopieren von `remote_template.conf`.
- `--templates` überschreibt nur die drei Vorlagen, ohne Rückfrage, und meldet je Datei "Aktualisiert" oder "Unverändert". Echte Configs (`db_<name>.conf`, `remote_<name>.conf`, `dbtools.conf`) bleiben unberührt. Mit einem Namen zusammen ist `--templates` nicht erlaubt (Fehler, es wird nichts angelegt).

## Einrichtung

Alle Configs liegen im Ordner `conf/` (Vorlagen: `conf/db_template.conf`, `conf/remote_template.conf`, `conf/dbtools.conf.example`). Für jede Umgebung eine eigene Konfigurationsdatei anlegen, basierend auf `db_template.conf`:

```
cp conf/db_template.conf conf/db_dev.conf
```

Danach `conf/db_dev.conf` mit den passenden Zugangsdaten füllen:

```
DB_HOST=""
DB_USER=""
DB_PASS=""
DB_NAME=""
PREFIX="project-dev"
```

**Suchreihenfolge:** Gesucht wird nacheinander in `~/db-tools-conf/` (User-Ordner, z. B. für Web-Accounts, wenn die Tools global installiert sind und im Installationsordner keine Configs liegen), in `conf/` der Installation und im Root des db-tools-Ordners (Übergang: Configs von früher, `db_<name>.conf`, `remote_<name>.conf`, `dbtools.conf`, werden weiter gefunden). Bei `db_*.conf` und `remote_*.conf` gewinnt die erste Fundstelle als ganze Datei, es wird nicht gemischt: der User-Ordner überschreibt das Globale. Bestehende Configs müssen nicht verschoben werden, wer will, verschiebt sie von Hand (`mv db_*.conf remote_*.conf dbtools.conf conf/`). Den User-Ordner von Hand anlegen (`mkdir -m 700 ~/db-tools-conf`) und die Vorlagen hineinkopieren; Fehlermeldungen nennen immer alle durchsuchten Ordner. Die Übersicht (siehe unten) markiert überdeckte Dateien als doppelt.

**Rechte der `db_*.conf`:** Jedes Tool prüft beim Laden einer `db_<name>.conf` (egal wo sie liegt, `remote_*.conf` enthält keine Passwörter und wird nicht geprüft), ob Gruppe oder andere ein Recht haben (alles außer 600/400). Dann kommt eine Warnung auf stderr (einmal pro Datei und Lauf, bei `backupAll.sh` einmal pro Umgebung, Cron mailt sie), der Lauf geht weiter. Abhilfe: `chmod 600 <datei>`. Abschalten mit `CHECK_CONF_PERMS=0` in der `dbtools.conf` (Standard: `1`). Auf Rechnern, deren Configs mit `664` angelegt wurden (üblich bei `umask 0002`), erscheint die Warnung deshalb, bis die Rechte gesetzt sind oder der Schalter auf `0` steht.

Dateien nach dem Muster `db_*.conf` und `remote_*.conf` (außer den `*_template.conf`) werden von Git ignoriert, damit keine echten Zugangsdaten versehentlich veröffentlicht werden.

Optional können das Dump-Verzeichnis (Standard: `$HOME/sql-dumps`, gilt für Export und Import gleichermaßen), der Ordner für DDEV-Exporte (Standard: wie das Dump-Verzeichnis) und der Patch-Ordner für `--patch` (Standard: `$HOME/sql-patches`) über eine globale Konfigurationsdatei angepasst werden, basierend auf `conf/dbtools.conf.example` (auch `dbtools.conf` liegt in `conf/`, mit Root-Fallback wie die anderen):

```
cp conf/dbtools.conf.example conf/dbtools.conf
```

```
DUMP_DIR="$HOME/sql-dumps"
PATCH_DIR="$HOME/sql-patches"
DDEV_DUMP_DIR=""
```

Relative Pfade gelten relativ zum Ordner der Skripte.

`dbtools.conf` wird geschichtet geladen: erst die im Root, dann die in `conf/`, zuletzt die im User-Ordner `~/db-tools-conf/`. Spätere Werte überschreiben einzelne frühere, alles, was nicht gesetzt wird, bleibt Standard (ein Account kann so nur z. B. `DUMP_DIR` ändern). Ebenfalls dort: `CHECK_CONF_PERMS=1|0` (Rechte-Warnung, siehe oben).

`dbtools.conf` wird ebenfalls von Git ignoriert. Tilde (`~`) wird von Bash in Anführungszeichen nicht aufgelöst, stattdessen `$HOME` verwenden, z. B. `DUMP_DIR="$HOME/sqldumps"`.

### Configs anzeigen (`--configs`, `db-configs`)

Jeder Befehl hat die Option `--configs`, die die Configs zeigt, die er annimmt, und dann mit Exit 0 endet:

```
db-export --configs     db-import --configs     Datenbank-Umgebungen (db_*.conf)
db-send --configs       db-fetch --configs      Server (remote_*.conf)
db-configs                                      beides zusammen, mit Spalte "Art"
```

Die Tabelle zeigt Name, Ziel (bei Umgebungen DB-Host/Name und Präfix, bei Servern der SSH-Alias; **nie Passwörter**) und die Datei, die tatsächlich verwendet wird. Unvollständige Configs erscheinen mit Hinweis statt Daten, überdeckte Dateien (gleicher Name an mehreren Orten) mit dem Hinweis "doppelt/überdeckt", Root-Dateien als "doppelt/veraltet", jeweils mit dem Pfad der Datei, die gewinnt. Die Vorlagen werden nicht gelistet. Ein Aufruf von `db-export`, `db-import`, `db-send` oder `db-fetch` ganz ohne Parameter zeigt zur Hilfe auch diese Tabelle. (`--configs` ist eine Option und kollidiert deshalb nicht mit den reservierten Wörtern `ddev` und `decrypt` an Position 1.)

## Nutzung

Jeder Befehl zeigt mit `--help` oder `-h` Aufruf, Optionen und Beispiele (z. B. `db-export --help`). Die Texte stehen oben im jeweiligen Skript und werden bei neuen Optionen mit angepasst.

### Export

```
./exportDB.sh dev
```

Erstellt einen komprimierten Dump im Dump-Verzeichnis (siehe oben).

#### Nur bestimmte Tabellen (`--tables`)

```
db-export live --tables tt_content,sys_file_reference,sys_file
db-export ddev --tables pages,tt_content
```

- Tabellennamen kommagetrennt ohne Leerzeichen (erlaubt: `A-Z a-z 0-9 _`). Gibt es eine Tabelle nicht, schlägt der Export fehl und es bleibt keine Datei liegen. Verschlüsselung, `--out` und `--stdout` funktionieren wie beim vollen Export.
- **Dateiname:** `<Präfix>-JJJJ-MM-TT-HHUhr-tabellen.sql.gz`, bei weiteren Teil-Dumps in derselben Stunde `...-tabellen-2.sql.gz`, `-3` usw. Ein Teil-Dump taucht dadurch nicht in der Importliste auf, zählt nicht für `--latest` und wird vom Housekeeping nicht angefasst.
- **Einspielen** nur mit `--patch`: `db-import dev <pfad-zur-datei> --patch` ersetzt die enthaltenen Tabellen und lässt alle anderen stehen. Ohne `--patch` bricht der Import ab, weil er sonst alle übrigen Tabellen löschen würde. Verschlüsselte Teil-Dumps vorher mit `db-decrypt` entschlüsseln.
- Bei `ddev` läuft `mysqldump` im DB-Container (`ddev exec -s db`), weil `ddev export-db` keine Tabellenauswahl kennt.

#### Verschlüsselung

Vor dem Export fragt das Skript "Dump verschlüsseln? (y/N)". Im Terminal genügt dafür ein Tastendruck ohne Enter (Enter allein heißt `N`), bei umgeleiteter Eingabe (Pipe) wird wie bisher eine ganze Zeile gelesen. Bei `y` wird zweimal ein Passwort abgefragt und der Dump mit `gpg` symmetrisch (AES256, nur Passwort, kein Schlüssel) verschlüsselt. Die Datei bekommt die Endung `.gpg`, z. B. `project-dev-2026-09-20-14Uhr.sql.gz.gpg`.

Der Import erkennt verschlüsselte Dumps an der Endung `.gpg` und fragt das Passwort automatisch ab. Das Passwort wird vor der Sicherheitsabfrage geprüft, bei einem falschen Passwort bricht der Import ab, bevor die Datenbank angefasst wird. Das Passwort wird nie als Kommandozeilenargument übergeben (sonst wäre es per `ps` sichtbar).

`gpg` muss auf dem System installiert sein (ab GnuPG 2.1, wegen `--pinentry-mode loopback`). Für unverschlüsselte Dumps wird es nicht benötigt.

#### Automatisches Backup (Cron)

`backupAll.sh` sichert Datenbank-Umgebungen nach `BACKUP_DIR` (`dbtools.conf`, ohne Angabe: `DUMP_DIR`). Standard unverschlüsselt, optional mit GPG (siehe unten).

**Merksatz:** Die Liste (`backup.list`) sagt, **was** gesichert wird, die `dbtools.conf` sagt, **wie** (Zielordner, Housekeeping, Verschlüsselung, Mount, Ping). Steht etwas an beiden Stellen, gewinnt die Liste.

**Zwei Betriebsarten:**

- **Zentral als root** (Server mit mehreren Accounts): eine Liste in `/etc/db-tools/backup.list`, ein Cron-Eintrag in der Crontab von root, mit absolutem Pfad auf das `.sh`:
  ```
  MAILTO=admin@example.com
  30 2 * * * /opt/db-tools/backupAll.sh --list /etc/db-tools/backup.list
  ```
  `sudo ./install.sh --global` legt `/etc/db-tools/` samt Vorlagen schon an (siehe "Globale Installation").
- **Pro Account** (als normaler User, eigene Crontab): die Liste liegt im eigenen Home, z. B. `~/db-tools-conf/backup.list`, `BACKUP_DIR` im eigenen Bereich. Cron-Eintrag mit absolutem Pfad:
  ```
  30 2 * * * /home/<user>/scripts/db-tools/backupAll.sh
  ```
  (ohne `--list` wird `backup.list` über die Config-Suche gefunden).

**Aufruf:**

- `--list <datei>` oder `--envs a,b` (Namen der `db_<name>.conf`), beides zusammen ist ein Fehler. Ohne beides wird `backup.list` über die Config-Suche gesucht (wie die `db_*.conf`, erste Fundstelle gewinnt; als root zuletzt auch `/etc/db-tools/`, nie für normale User). Findet sich nichts: Fehler "nichts zu sichern". `BACKUP_ENVS` in der `dbtools.conf` gibt es nicht mehr, steht es noch dort, bricht das Skript mit einem Hinweis auf die passende Zeile ab.
- `--dry-run`: kein Export, nichts wird gelöscht, nur Anzeige des Housekeepings.

**Listenformat** (Vorlage mit Erklärung und allen Schlüsseln: `conf/backup.list.example`, kopieren nach `backup.list`; Namensregel für Vorlagen in `conf/`: `<art>_template.conf` für Muster mit frei wählbarem Namen, `<name>.example` für festnamige Dateien):

- eine Zeile pro Eintrag, Leerzeichen oder Tabs trennen die Felder, `#`-Zeilen und Leerzeilen werden ignoriert: `<config-ordner> <env,env,...> [schlüssel=wert]`. Eine Zeile mit nur einem Feld (`live,dev`) ist eine Umgebungsliste aus der normalen Config-Suche (nur für normale User). `~/` am Pfadanfang gilt nur für normale User, als root nur absolute Pfade. Pfade mit Leerzeichen gehen nicht (Symlink ohne Leerzeichen anlegen). Namen (Umgebung, `subdir`) nur `A-Za-z0-9_-`. Schlüssel: `subdir`, `keep_daily`, `keep_weekly`, `keep_monthly`, `keep_yearly`, `keep_last`, `keep=none`, `gpg`; unbekannte Schlüssel sind ein Fehler. Dieselbe Umgebung zweimal im selben Zielordner ist ein Fehler.

**Ablage und Struktur:**

- Als normaler User flach in `BACKUP_DIR`, mit `subdir=name` in `BACKUP_DIR/<name>/db-dumps/`. Als root immer in `BACKUP_DIR/<subdir>/db-dumps/`, ohne `subdir` ist es der Besitzer der Config.
- Dateiname: `<Präfix>-JJJJ-MM-TT-HHUhr.sql.gz` (bzw. `.sql.gz.gpg`).
- **Regeln für späteren Lesezugriff:** Die Struktur `<subdir>/db-dumps/` ist so gewählt, dass ein Account später nur seinen eigenen `db-dumps`-Ordner sieht (siehe "Ausbau"). Dafür gilt: pro Account ein eigenes `subdir`, in `db-dumps/` liegen nur Dumps dieses Accounts (nie Dumps verschiedener Accounts in einem `subdir` mischen), und `.last-success` liegt bewusst eine Ebene höher im Basisordner, nicht im `db-dumps/`.

**Beispiele für `--list` lokal** (eigener Rechner, normaler User):

```
# mehrere Config-Ordner in einem Lauf (backup.list)
~/work/docker/schloss/conf       live,dev     subdir=schloss
~/work/docker/stbo/conf          live         subdir=stbo keep=none

# zwei Listen, zwei Cron-Zeilen: Live nachts, Dev wöchentlich
30 2 * * *  /home/ich/scripts/db-tools/backupAll.sh --list ~/db-tools-conf/backup-live.list
15 3 * * 0  /home/ich/scripts/db-tools/backupAll.sh --list ~/db-tools-conf/backup-dev.list

# die Liste von Hand testen: erst Trockenlauf, dann echter Lauf
/home/ich/scripts/db-tools/backupAll.sh --list ~/db-tools-conf/backup-live.list --dry-run
/home/ich/scripts/db-tools/backupAll.sh --list ~/db-tools-conf/backup-live.list; echo "Exit: $?"
```

(In einer Crontab wird `~` nicht überall aufgelöst, dort absolute Pfade schreiben.) Welche `dbtools.conf` gilt (Zielordner, Housekeeping, Verschlüsselung), entscheidet, **wer das Skript startet** (Config-Suche des laufenden Users), nicht die `--list`-Datei. Zwei Listen mit unterschiedlichen Einstellungen brauchen also unterschiedliche Aufrufer oder dieselbe `dbtools.conf` plus Schlüssel in der Liste (`keep_*`, `gpg`).

**Sicherheit im zentralen Betrieb (root):**

- **Ablauf:** Der Export läuft pro Eintrag mit den Rechten des Config-Besitzers (`runuser`), der Dump kommt über die Standardausgabe, root komprimiert und schreibt. root lädt nie eine Datei aus einem Account. Beim Start werden geprüft: Die Liste gehört root und ist für Gruppe/andere nicht schreibbar, die Installation (Ordner, `backupAll.sh`, `exportDB.sh`, `dbtools-lib.sh`) gehört root und ist für Gruppe/andere nicht schreibbar (geprüft, bevor etwas davon geladen wird; Abhilfe: `chown -R root:root <ordner>`, `chmod -R go-w <ordner>`, Updates dann per `sudo`). Sonst Abbruch. Configs im zentralen Lauf dürfen keine Symlinks sein, der `PREFIX` darf nur `A-Za-z0-9._-` enthalten.
- **Root lädt keine Account-Dateien.** Die Config eines Accounts wird nie ausgeführt: der Export läuft mit den Rechten des Besitzers (`runuser`), `PREFIX` wird nur gelesen und geprüft, `KEEP_*`, `BACKUP_GPG_RECIPIENTS`, `BACKUP_MOUNTPOINT` und `BACKUP_PING_URL` kommen nur aus root-eigenen Dateien (`/etc/db-tools/dbtools.conf` usw.).
- **Liste und Installation gehören nicht dem Account.** Die Liste muss root gehören und darf nur root beschreibbar sein. `/opt/db-tools` darf im zentralen Modus **nicht** einem Account gehören (kein Klon im Home eines Accounts, kein `git pull` als Account), sonst könnte dieser Code als root ausführen lassen. Das Skript prüft das beim Start und bricht sonst ab.
- **Dump-Inhalt ist fremder Inhalt.** Was in einer Account-Datenbank steht, kann der Account beeinflussen. Der Dump wird nur komprimiert, verschlüsselt und abgelegt, nie ausgeführt oder interpretiert. Beim Einspielen (`db-import`) gilt derselbe Vorbehalt wie bei jedem fremden SQL.

**Betrieb und Überwachung** (alles optional in der `dbtools.conf`, Vorlage mit Erklärung: `conf/dbtools.conf.example`):

- **`BACKUP_MOUNTPOINT`:** Ist es gesetzt (z. B. `/mnt/backup-server`), prüft `backupAll.sh` vor dem Schreiben mit `mountpoint -q`, ob der Pfad ein echter Mountpoint ist, und bricht sonst mit Fehler ab (Cron mailt). Grund: Fehlt der Mount, würde sonst still auf die lokale Platte geschrieben. Nicht gesetzt: keine Prüfung. `BACKUP_DIR` darf ein Unterordner des Mounts sein (z. B. `/mnt/backup-server/<servername>`).
- **Statusdatei `.last-success`:** Jeder vollständig erfolgreiche Lauf (kein fehlgeschlagener Eintrag, kein `--dry-run`) schreibt den Zeitstempel (`JJJJ-MM-TT HH:MM:SS`) nach `BACKUP_DIR/.last-success`, immer, ohne Einstellung. Daran lässt sich von außen prüfen, wann zuletzt alles geklappt hat.
- **`BACKUP_PING_URL`:** Nach einem vollständig erfolgreichen Lauf ruft das Skript die URL per `curl` auf (Timeout 10 s, nur `http://` oder `https://`). Schlägt der Ping fehl, bleibt der Backup-Lauf erfolgreich, es gibt aber eine Meldung auf stderr. Nicht gesetzt: nichts passiert. Sinn: Läuft Cron selbst nicht mehr, kommt sonst keine Fehlermail, ein Dienst, der auf den regelmäßigen Ping wartet, schlägt dann Alarm. Dieser Dienst ist nicht Teil von db-tools. Die URL enthält oft ein Geheimnis, die `dbtools.conf` entsprechend schützen.
- **Housekeeping (alte Dumps löschen):** Standardmäßig **aus**. Aktiv wird es nur, wenn in der `dbtools.conf` mindestens eines von `KEEP_DAILY`, `KEEP_WEEKLY`, `KEEP_MONTHLY`, `KEEP_YEARLY`, `KEEP_LAST` größer als 0 ist (leer, nicht gesetzt oder `0`: Regel aus; ohne aktive Regel wird nie etwas gelöscht). Die Semantik folgt `restic forget --keep-*`: Für jede Zeitspanne (Tag, ISO-Woche, Monat, Jahr) bleibt der neueste Dump, für die N jüngsten Spannen, in denen es überhaupt einen Dump gibt; `KEEP_LAST=n` behält zusätzlich die n neuesten. Ein Dump bleibt, wenn mindestens eine Regel ihn auswählt. Das Datum kommt aus dem Dateinamen. Empfehlung: `KEEP_DAILY=14`, `KEEP_WEEKLY=4`, `KEEP_MONTHLY=6` (Vorlage in `conf/dbtools.conf.example`). **Fallstrick:** Wer nur `KEEP_DAILY=14` setzt, löscht alles, was älter als 14 Tage ist, es bleiben keine wöchentlichen oder monatlichen Stände. In der Liste überschreiben `keep_daily=`, `keep_weekly=`, `keep_monthly=`, `keep_yearly=`, `keep_last=` nur den einzelnen Wert, `keep=none` schaltet das Housekeeping für den Eintrag ab. Vier Absicherungen: Der neueste Dump jeder Umgebung wird nie gelöscht, nach einem fehlgeschlagenen Dump wird für die Umgebung nichts gelöscht, es zählen Zeiträume mit Backups (ein Ausfall frisst keine alten Stände), und gelöscht werden nur Dateien, die dem Namensmuster der eigenen Dumps der Umgebung im selben Zielordner entsprechen. Gerechnet wird pro Umgebung (`live` und `dev` zählen nicht zusammen) und pro Zielordner. Es gibt kein Löschprotokoll. **Beim ersten Einschalten zuerst `backupAll.sh --dry-run` laufen lassen:** kein Export, nichts wird gelöscht, die Ausgabe nennt die Dateien, die das Housekeeping anhand der vorhandenen Dumps löschen würde. Im zentralen Lauf (root) kommen die `KEEP_*` nur aus root-eigenen Dateien, nie aus Account-Configs.
- **Verschlüsselung:** siehe Abschnitt "Backups verschlüsseln (GPG)" unten.
- **Rechte:** `umask 077` in allen Modi, das Skript ruft kein `chown`/`chmod` auf.
- **Hinweis zum Mount:** Auf einem CIFS-Mount mit `nounix` werden `chown` und `chmod` ignoriert, Rechte pro Account sind dort nicht möglich, jeder, der den Mount lesen darf, sieht alles. Den Mount deshalb auf root-only stellen (fstab: `uid=0,gid=0,file_mode=0600,dir_mode=0700`, neu einhängen) und vorher prüfen, ob außer root jemand den Mount nutzt.
- **Still bei Erfolg:** Das Skript gibt nichts aus, es gibt kein Log. Ob gesichert wurde, zeigt der Backup-Ordner (oder `.last-success`).
- **Bei Fehlern:** Meldung auf stderr ("2 von 5 fehlgeschlagen: live, kunde2" plus die Ausgabe der betroffenen Exporte) und Exit 1. Ein fehlgeschlagener Export stoppt die übrigen nicht, unvollständige Dateien werden gelöscht.
- **Benachrichtigung:** Cron wertet den Exit-Code nicht aus, sondern schickt jede Ausgabe per Mail an `MAILTO` (in der Crontab setzen, der Server braucht dafür einen funktionierenden Mailversand). Weil das Skript nur bei Fehlern etwas ausgibt, kommt auch nur dann eine Mail.

**Ausbau: Lesezugriff pro Account** (nur Idee, noch **nicht getestet**, vor dem Einsatz einmal ausprobieren): Pro Account ein eigener CIFS-Mount auf `<subdir>/db-dumps` mit `uid=<account>,file_mode=0440,dir_mode=0550`, sodass der Account nur seine eigenen Dumps lesen, aber nicht ändern oder löschen kann. Geschrieben wird weiter über den root-Mount. Bei Verschlüsselung brauchen die Accounts dafür eigene Schlüssel und es braucht Empfänger pro Account (`gpg=` in der Liste), sonst kann ein Account seine Dumps zwar sehen, aber nicht öffnen.

#### Backups verschlüsseln (GPG)

`backupAll.sh` kann die Dumps **asymmetrisch** mit GPG verschlüsseln, ohne Tastatur und ohne dass der Server seine Backups wieder lesen kann (er kennt nur die öffentlichen Schlüssel). Standard: aus.

- **Einstellung:** `BACKUP_GPG_RECIPIENTS` in der `dbtools.conf`, Liste mit Komma ohne Leerzeichen (`admin@example.com,partner@example.com`). Ein Empfänger ist ein **Verweis auf einen Schlüssel im GPG-Schlüsselbund** (E-Mail-Adresse, Schlüssel-ID oder Fingerabdruck, wie GPG sie akzeptiert), nicht der Schlüssel selbst. Bei mehreren Empfängern öffnet jeder den Dump mit seinem **eigenen** privaten Schlüssel, nie mit einem gemeinsamen.
- **Liste:** `gpg=<empfänger,...>` überschreibt den Standard für den Eintrag, `gpg=none` schaltet die Verschlüsselung für ihn ab. Die Liste hat Vorrang vor der Conf. Ohne Angabe an beiden Stellen bleibt der Dump unverschlüsselt.
- **Wo verschlüsselt wird:** im zentralen Lauf bei root, nach dem Komprimieren (`gzip | gpg --encrypt`, je Empfänger ein `--recipient`, `--trust-model always`, weil ein Admin die Schlüssel bewusst importiert). Datei: `<Präfix>-JJJJ-MM-TT-HHUhr.sql.gz.gpg`. Es gilt das Schlüsselbund von root, der Account bekommt den Dump nie im Klartext. Als normaler User läuft es genauso (`exportDB.sh --stdout | gzip | gpg`), dann mit dem Schlüsselbund dieses Users.
- **Früh prüfen:** Vor dem ersten Dump wird für jeden Empfänger probeweise verschlüsselt. Fehlt der Schlüssel, ist er abgelaufen oder widerrufen, bricht der Lauf mit klarer Meldung ab (Hinweis auf `gpg --import`) und legt **gar nichts** ab, auch keinen unverschlüsselten Dump. `--dry-run` prüft nicht.
- **Housekeeping, Import:** Housekeeping erkennt `.sql.gz.gpg` wie `.sql.gz`. `importDB.sh` und `decryptDB.sh` kennen die Endung. Bei asymmetrischen Dumps erkennen sie die Art selbst und lassen gpg nach der Passphrase des privaten Schlüssels fragen (Pinentry), bei symmetrischen (Export mit Passwort) wie bisher nach dem Passwort.

**Einrichtung:**

```
# auf dem eigenen Rechner: öffentlichen Schlüssel exportieren
gpg --export --armor admin@example.com > admin.pub
# auf den Server kopieren, dort als root importieren
sudo gpg --import admin.pub
# dann den Empfänger in dbtools.conf bzw. backup.list eintragen
```

**Entschlüsselt wird lokal:** `db-fetch` holt die Datei, `db-decrypt` bzw. `db-import` läuft auf dem eigenen Rechner mit dem privaten Schlüssel im lokalen Schlüsselbund.

**Warnung:** Geht der private Schlüssel verloren, sind alle damit verschlüsselten Backups unbrauchbar. Den privaten Schlüssel gesichert aufbewahren (und seine Passphrase). Ausbau denkbar: Empfänger pro Account, dann kann auch ein Lesezugriff pro Account die verschlüsselten Dumps nicht ohne dessen Schlüssel lesen.

**Datenschutz (DSGVO):** Verschlüsselung ist bei einem fremden Storage die übliche Absicherung, ersetzt aber keinen Auftragsverarbeitungsvertrag.

Dafür versteht `exportDB.sh` Optionen, die auch einzeln nutzbar sind: `--no-encrypt` (keine Rückfrage zur Verschlüsselung), `--out <ordner>` (Zielordner, relativ zum aktuellen Ordner, hat Vorrang vor `DUMP_DIR`), `--conf-dir <ordner>` (Configs nur aus diesem Ordner) und `--stdout` (unkomprimierter Dump auf stdout, Meldungen auf stderr, für den zentralen Lauf).

#### Export aus einem DDEV-Projekt

`ddev` ist ein fester, eingebauter Name für den Export des lokalen DDEV-Projekts im aktuellen Ordner. Es braucht keine Konfigurationsdatei, das Skript ruft `ddev export-db` auf:

```
cd ~/projekte/mein-ddev-projekt
db-export ddev                       # in den DDEV-Dump-Ordner
db-export ddev --out ~/anderer/ordner
db-export ddev --dry-run             # Befehl nur anzeigen
```

- **Dateiname:** wie beim normalen Export, mit `<projektname>-ddev` als PREFIX, z. B. `meinprojekt-ddev-2026-10-06-14Uhr.sql.gz`. Der Name kommt vom Projekt-Ordner: Vom aktuellen Ordner wird nach oben bis zur ersten `.ddev/config.yaml` gesucht, ihr Elternordner ist der Projekt-Root (der Aufruf funktioniert also auch aus Unterordnern wie `public/`). Der DDEV-Projektname selbst wird nicht verwendet, er kann vom Ordnernamen abweichen.
- **Ziel-Ordner:** `DDEV_DUMP_DIR` aus `dbtools.conf`, ist es nicht gesetzt, `DUMP_DIR`. `--out <ordner>` hat Vorrang, relative Pfade gelten dort relativ zum aktuellen Ordner. Einen Ordner als 2. Parameter gibt es nicht (Fehler mit Hinweis auf `--out`).
- **Verschlüsselung:** dieselbe Rückfrage wie oben, der Dump geht per Pipe direkt in `gpg`.
- **Befehl:** Vor dem Export wird der ausgeführte Befehl angezeigt. Mit `--dry-run` wird nur dieser Befehl ausgegeben (inklusive `mkdir -p`, falls der Ordner fehlt), zum Kopieren oder Anpassen. Bei Verschlüsselung fragt `gpg` das Passwort dann selbst ab.

Existiert eine Datei `db_ddev.conf`, bricht das Skript ab, weil sie ignoriert würde. `--dry-run` gibt es nur bei `ddev`.

### Import

```
./importDB.sh dev
```

Zeigt eine nach Datum sortierte Liste der Dumps der Zielumgebung (neuester zuerst, Nummer 1). Enter wählt die Nummer 1, also den neuesten Dump. Die Quell-Umgebung wird mit `--from` angegeben, eine konkrete Datei als 2. Parameter:

```
./importDB.sh update --from dev
./importDB.sh update dump.sql.gz
```

Der erste Aufruf zeigt die Liste der `dev`-Dumps und importiert die Auswahl in die `update`-Umgebung (Zugangsdaten bleiben die der Zielumgebung). Die Liste ist immer auf den PREFIX der Quelle gefiltert (`--from`, sonst die Zielumgebung).

Mit `--latest` wird ohne Liste direkt der neueste Dump genommen:

```
./importDB.sh update --from dev --latest
./importDB.sh dev --latest
```

Die alte Form `./importDB.sh update dev` (Quell-Umgebung als 2. Parameter) und das Wort `list` gibt es nicht mehr. Das Skript bricht mit einem Hinweis auf `--from` bzw. die Liste ab. Ein Dateiname zusammen mit `--from` oder `--latest` wird abgelehnt.

Vor jedem Import erfolgt eine Sicherheitsabfrage, da die Zieldatenbank überschrieben wird.

Wurde der Dump automatisch gewählt (`--latest`), lautet die Abfrage `(y/N/l)`. Mit `l` (und Enter) wird die Liste der Dumps dieser Quelle gezeigt (gleicher PREFIX, neueste zuerst), nach der Auswahl kommt die Sicherheitsabfrage erneut mit dem neuen Dateinamen. Ist der gewählte Dump verschlüsselt, wird sein Passwort abgefragt und geprüft. Bestätigt wird weiterhin mit `y` und Enter, nicht mit einem einzelnen Tastendruck. Bei der Auswahl aus der Liste oder einer direkt angegebenen Datei bleibt es bei `(y/N)`.

#### Kompletter Austausch der Datenbank

Ein Import tauscht die Zieldatenbank komplett aus: Vor dem Einspielen des Dumps werden alle Tabellen, Views und Sequenzen der Zieldatenbank gelöscht. Danach entspricht sie exakt dem Stand des Dumps. Ohne das Leeren blieben Tabellen erhalten, die nur in der Zieldatenbank existieren (z. B. von einer inzwischen entfernten Extension), weil ein Dump nur die Tabellen löscht und neu anlegt, die er selbst enthält.

Die Sicherheitsabfrage nennt die Anzahl der Tabellen/Views, die gelöscht werden. Sie werden schon vor der Abfrage ermittelt, ein Verbindungsfehler bricht also ab, bevor etwas passiert. Nach der Bestätigung wird die Liste noch einmal geholt, damit auch Tabellen erfasst werden, die in der Zwischenzeit entstanden sind. Gelöscht wird dann in derselben `mysql`-Sitzung direkt vor dem Dump. Der DB-User braucht dafür kein Recht auf `DROP DATABASE`.

Bricht der Import mittendrin ab (z. B. beschädigter Dump, Verbindungsabbruch), ist die Zieldatenbank leer oder nur teilweise befüllt. Vor einem Import auf `live` deshalb vorher ein Backup ziehen.

Gespeicherte Prozeduren, Funktionen und Events werden nicht gelöscht (sie sind auch nicht Teil des Exports).

#### Einzelne SQL-Befehle ausführen (`--patch`)

Mit `--patch` werden nur die Befehle aus einer SQL-Datei ausgeführt, z. B. ein paar `UPDATE`- oder `INSERT`-Befehle. Die Datenbank wird dabei nicht geleert:

```
./importDB.sh live aenderungen.sql --patch
./importDB.sh ddev aenderungen.sql.gz --patch
./importDB.sh stage --patch
```

Erlaubt sind `.sql`- und `.sql.gz`-Dateien, direkt angegeben (von überall) oder per Liste aus dem Patch-Ordner (Standard `$HOME/sql-patches`, siehe Einrichtung). Ohne Dateiname wird diese Liste gezeigt, nach Datum sortiert (neueste zuerst). Dumps liegen in einem eigenen Ordner und können deshalb nicht versehentlich aus der Liste gewählt werden. Mit `--from` oder `--latest` (`./importDB.sh stage --from live --patch`) bricht das Skript ab, weil damit ein kompletter Dump gemeint wäre. Verschlüsselte Dateien (`.sql.gz.gpg`) werden abgelehnt, sie vorher mit `./decryptDB.sh datei.sql.gz.gpg` entschlüsseln, das Ergebnis (`.sql.gz`) geht dann.

Vor der Sicherheitsabfrage wird der (entpackte) Inhalt der Datei angezeigt: bei mehr als 30 Zeilen nur die ersten 30 plus die Gesamtzahl, Zeilen mit mehr als 200 Zeichen werden abgeschnitten (`…`). Ist die Datei ein mysqldump (erkannt am Kopf `-- MySQL dump` bzw. `-- MariaDB dump`), erscheint zusätzlich ein Hinweis: Mit `--patch` werden nur die darin enthaltenen Tabellen ersetzt, alle anderen bleiben erhalten. Das ist erlaubt, z. B. um gezielt eine einzelne Tabelle zu ersetzen. Bei DDEV wird automatisch `ddev import-db --no-drop` verwendet, weil DDEV die Datenbank sonst vorher leert. Beim ersten fehlerhaften Befehl bricht `mysql` ab, die Befehle davor bleiben ausgeführt.

#### Parameter im Überblick

Der Import folgt der Aufrufkonvention (eine Position, eine Bedeutung): Position 1 ist das Ziel, Position 2 nur ein Dateiname, die Quell-Umgebung steht in `--from`. Bewusste Abweichung: `ddev` und `decrypt` sind echte Modi und bleiben reservierte Namen an der Umgebungs-Position (eigene Optionen oder Befehle brächten Aufwand ohne Gewinn im Alltag). Bei `exportDB.sh` gilt das für `ddev` genauso.

```
./importDB.sh <wohin> [datei] [--from <quelle>] [--latest] [--gunzip] [--patch] [--configs]
```

| Parameter | Bedeutung |
| --- | --- |
| 1. Parameter (wohin) | Ziel-Umgebung (`db_<name>.conf`) oder ein reservierter Name: `ddev` oder `decrypt` |
| 2. Parameter (datei) | Nichts: Liste der Dumps (Enter = Nr. 1, der neueste). Sonst ein Dateiname (`.sql`, `.sql.gz`, `.sql.gz.gpg`) |
| `--from <quelle>` | Quell-Umgebung: Liste bzw. `--latest` beziehen sich auf deren PREFIX (Standard: PREFIX der Ziel-Umgebung; bei `ddev` und `decrypt` alle Dumps). Nicht mit Dateiname oder `--patch` |
| `--latest` | Ohne Liste direkt den neuesten Dump nehmen. Bei `ddev` und `decrypt` nur mit `--from`. Nicht mit Dateiname oder `--patch` |
| `--gunzip` | Nur bei `decrypt`: zusätzlich entpacken. Beim normalen Import nur ein Hinweis, weil dort immer automatisch entpackt wird |
| `--patch` | Nur die Befehle einer SQL-Datei ausführen, ohne die Datenbank vorher zu leeren. Nur beim Import und nur mit einer `.sql`- oder `.sql.gz`-Datei als 2. Parameter (ohne Dateiname: Liste aus dem Patch-Ordner) |

Optionen mit `--` dürfen an beliebiger Stelle stehen. Unbekannte Optionen brechen das Skript ab.

#### Import in ein DDEV-Projekt

`ddev` ist ein fester, eingebauter Name für den Import in ein lokales DDEV-Projekt. Es braucht keine Konfigurationsdatei. Das Skript muss im Ordner des DDEV-Projekts ausgeführt werden (`ddev` erkennt das Projekt am aktuellen Ordner), der Pfad zum Skript ist beliebig:

```
cd ~/projekte/mein-ddev-projekt
~/scripts/db-tools/importDB.sh ddev --from dev
~/scripts/db-tools/importDB.sh ddev
~/scripts/db-tools/importDB.sh ddev dump.sql.gz
```

Ohne Dateiname und ohne `--from` wird die Liste aller Dumps gezeigt, weil es keinen eigenen PREFIX gibt (`--latest` braucht deshalb `--from`). Der Dump wird per Pipe an `ddev import-db` übergeben, verschlüsselte und komprimierte Dumps landen dabei nie unverschlüsselt oder entpackt auf der Platte. Existiert eine Datei `db_ddev.conf`, bricht das Skript ab, weil sie ignoriert würde.

Bei `ddev` werden beide Dump-Ordner durchsucht, `DDEV_DUMP_DIR` und `DUMP_DIR`, damit auch Dumps anderer Umgebungen (`./importDB.sh ddev --from stage`) gefunden werden. Als neuester Dump zählt das Datum über beide Ordner hinweg. Die Liste (und `l` bei der Sicherheitsabfrage) ist eine gemeinsame, nach Datum sortierte Liste. Sind die Ordner verschieden, stehen oben beide Pfade und hinter jedem Eintrag der Ordnername als Label (`[00_dumps]`). Haben beide Ordner denselben Namen, wird stattdessen der volle Pfad als Label gezeigt. Sind beide Ordner gleich, wird nur einmal gesucht und es gibt kein Label. Alle anderen Ziele sehen nur `DUMP_DIR`.

#### Dumps entschlüsseln

Mit `decrypt` (oder der Kurzform `decryptDB.sh`) wird ein Dump nur entschlüsselt, ohne ihn zu importieren. Das Ergebnis landet im aktuellen Ordner:

```
./decryptDB.sh                   # Dump aus Liste wählen, dump.sql.gz.gpg wird zu dump.sql.gz
./decryptDB.sh --gunzip          # zusätzlich entpackt: dump.sql
./decryptDB.sh --from dev --latest --gunzip
./decryptDB.sh pfad/dump.sql.gz.gpg
```

`./decryptDB.sh ...` ist gleichbedeutend mit `./importDB.sh decrypt ...`. Die Quelle ist ein Dateiname oder die Liste (ohne Angabe wird sie gezeigt, mit `--from` auf eine Umgebung gefiltert, mit `--from` und `--latest` direkt der neueste Dump). Existiert die Zieldatei schon, wird vor dem Überschreiben nachgefragt. Ein nicht verschlüsselter Dump wird ohne `--gunzip` mit einer Meldung abgelehnt, mit `--gunzip` wird er nur entpackt (ist er gar nicht komprimiert, z. B. eine `.sql`, gibt es nichts zu tun und das Skript meldet das). Die Ergebnisdatei ist nur für den Besitzer les- und schreibbar (Rechte 600), weil sie den Inhalt der Datenbank im Klartext enthält.

Standardmäßig bleibt die Datei komprimiert (`.sql.gz`), denn sie ist entpackt um ein Vielfaches größer und lässt sich direkt ansehen, ohne sie zu entpacken:

```
zless dump.sql.gz
zgrep "suchbegriff" dump.sql.gz
```

## SQL ausführen (`db-sql`)

Für schnelle Abfragen oder Änderungen auf einer Umgebung, wenn kein phpMyAdmin zur Hand ist. Der Befehl nimmt die Zugangsdaten aus `db_<umgebung>.conf` (inklusive SSH-Tunnel, siehe unten), das Passwort geht nie als Argument an `mysql`.

```
db-sql <umgebung> [statement] [--file datei.sql] [--configs]

db-sql live                              interaktive mysql-Shell
db-sql live "SELECT COUNT(*) FROM pages" ein Statement ausführen (Ausgabe als Tabelle, wenn sie im Terminal landet)
db-sql live --file aenderung.sql         Datei ausführen
echo "SHOW TABLES" | db-sql live         Statements von der Standardeingabe
db-sql --configs                         vorhandene Umgebungen anzeigen
```

- **Entscheidung:** Es gibt keine Schreibsperre (kein Read-only-Modus, keine Rückfrage bei `live`) und keine Protokollierung der Statements (sie könnten Daten oder Passwörter in Dateien schreiben). Was du eingibst, läuft sofort. Für wiederholbare Änderungen bleibt `db-import --patch` der saubere Weg.
- Statement und `--file` schließen sich aus. Ohne beides liest `mysql` im Terminal interaktiv, sonst von der Standardeingabe. Der Exit-Code ist der von `mysql`.
- Läuft auch auf Servern (globale Installation), braucht dort nur den `mysql`-Client.

## Dateien zwischen Rechner und Server (`db-send`, `db-fetch`)

Die Tools arbeiten immer lokal auf Dateien. Um einen Dump auf einen anderen Server zu bringen (und dort mit den db-tools zu importieren) oder von dort zu holen, gibt es zwei Befehle. Sie kopieren per `scp` und importieren selbst nichts.

### Einrichtung eines Servers

Pro Server eine Datei `remote_<name>.conf` in `conf/`, basierend auf `conf/remote_template.conf`:

```
cp conf/remote_template.conf conf/remote_projekt-live.conf
```

```
SSH_HOST="projekt-live"
REMOTE_DUMP_DIR="sql-dumps"
REMOTE_PATCH_DIR="sql-patches"
```

`SSH_HOST` ist ein Alias aus der `~/.ssh/config` (dort stehen Host, User, Port und Key, in der `remote_*.conf` keine Zugangsdaten). Die beiden Ordner gelten relativ zum Home des SSH-Users auf dem Server oder absolut (keine Tilde). Standard, wenn nicht gesetzt: `sql-dumps` und `sql-patches`, passend zu den Standards `$HOME/sql-dumps` und `$HOME/sql-patches` der Tools. Fehlende Ordner werden auf dem Server angelegt.

Auf dem Server selbst liegen die db-tools nach der Regel für Server unter `~/scripts/db-tools/`. Welche DB-Configs dort liegen dürfen, hängt vom Schutzbedarf ab: Die Config der eigenen Umgebung und höchstens die der weniger schützenswerten (Live darf Stage kennen, Stage nie Live).

### Aufruf

```
db-send <server> [dateiname] [--env <umgebung>] [--patch] [--configs]
db-fetch <server> [dateiname] [--env <umgebung>] [--patch] [--configs]
```

```
db-send projekt-live                       Liste der lokalen Dumps (neueste zuerst), Auswahl, kopieren
db-send projekt-live dump.sql.gz           diese Datei (Pfad oder Name im Dump-Ordner)
db-send projekt-live --env live            Liste auf den PREFIX der Umgebung live eingrenzen
db-send projekt-live --patch               Liste der Patch-Dateien
db-send projekt-live fix.sql --patch       diesen Patch kopieren
db-fetch projekt-live                      Liste der Dumps auf dem Server, Auswahl, in den lokalen Dump-Ordner holen
db-fetch projekt-live --patch              dito mit Patch-Dateien (landen im lokalen Patch-Ordner)
```

- Ohne Dateiname kommt die Liste. Bei der Nummernabfrage wählt Enter die neueste Datei (Nummer 1).
- `--env` funktioniert nur für Dumps und nur mit Liste (nicht zusammen mit einem Dateinamen und nicht mit `--patch`).
- Vor dem Kopieren zeigt das Tool Datei, Größe und Ziel und fragt per Einzeltaste (y/N).
- Eine vorhandene Datei am Ziel wird nie überschrieben, das Tool bricht mit Meldung ab.
- Kopiert wird erst nach `<name>.part` und dann umbenannt, damit nie eine halbe Datei als Dump dasteht. Verschlüsselte Dumps (`.gpg`) werden unverändert kopiert; verschlüsselte Patches nimmt der Import nicht, deshalb auch `db-send` nicht.
- Dateinamen dürfen nur A-Z a-z 0-9 . _ + - enthalten (sie gehen in scp/ssh-Pfade ein).
- Für `db-fetch` muss auf dem Server GNU `find` vorhanden sein (Dateiliste).
- Die Aufrufform folgt einer festen Konvention für neue Befehle: Jede Position hat genau eine Bedeutung (Server zuerst, dann optional die Datei), Varianten und Filter sind Optionen (`--env`, `--patch`) und keine Positionsparameter mit wechselnder Bedeutung.

## SSH-Tunnel zur Datenbank

Ist die Datenbank eines Servers nicht direkt erreichbar (MySQL lauscht nur auf `localhost` des Servers oder die Firewall sperrt Port 3306), kann jede Umgebung ihre DB über einen SSH-Tunnel ansprechen. Das Tool öffnet den Tunnel beim Start, nutzt ihn für `mysql`/`mysqldump` und schließt ihn am Ende wieder (auch bei Abbruch). Export, Import und Backup verhalten sich sonst wie gewohnt.

In der `db_<umgebung>.conf` (nicht in der `remote_*.conf`, denn der Tunnel beschreibt den Weg zu einer Datenbank, nicht zu Dateien):

```
SSH_TUNNEL="projekt-live"
TUNNEL_PORT="3307"
TUNNEL_REMOTE="127.0.0.1:3306"
```

- `SSH_TUNNEL`: SSH-Alias aus der `~/.ssh/config` (derselbe Alias wie in der `remote_*.conf` ist möglich). Ohne diese Zeile gibt es keinen Tunnel.
- `TUNNEL_PORT`: lokaler Port, Standard `3307`. Läuft schon etwas auf dem Port (z. B. ein zweiter Tunnel, DDEV), einen anderen wählen.
- `TUNNEL_REMOTE`: DB-Host und Port, **vom Server aus gesehen**. Standard `127.0.0.1:3306`.
- `DB_HOST` der Config gilt mit Tunnel nicht, das Tool verbindet sich mit `127.0.0.1:TUNNEL_PORT`. `DB_USER`, `DB_PASS` und `DB_NAME` bleiben wie sonst.
- Unabhängig vom Tunnel gibt es `DB_PORT` für eine DB auf einem anderen Port (wird als `-P` an `mysql`/`mysqldump` übergeben).

Manuell entspricht das:

```
ssh -N -L 3307:127.0.0.1:3306 projekt-live
```

Beispiel für `~/.ssh/config`:

```
Host projekt-live
    HostName server.example.org
    User deploy
    IdentityFile ~/.ssh/id_ed25519_projekt
    IdentitiesOnly yes
```

Mit einem Key mit Passphrase und `ssh-agent` wird die Passphrase einmal pro Sitzung abgefragt (`ssh-add ~/.ssh/id_ed25519_projekt`), danach laufen alle Aufrufe ohne Eingabe. Ohne Agent fragt `ssh` bei jedem Tool-Start. Das Passwort der Datenbank bleibt dabei lokal in der `db_*.conf`; ohne den SSH-Key ist es wertlos, solange die DB nicht von außen erreichbar ist. Für `backupAll.sh` per Cron geht ein Tunnel nur, wenn der Key ohne Passphrase-Abfrage nutzbar ist (Agent oder eigener, eingeschränkter Backup-Key).

## Tests

```
tests/run.sh
```

Startet alle Tests in `tests/`. Sie brauchen keine echte Datenbank: `mysql`, `mysqldump`, `ddev`, `ssh`, `scp`, `mountpoint`, `curl` und für die Root-Prüfung von `install.sh --global` `id` werden durch Stubs in `tests/stubs` ersetzt, gearbeitet wird in einem temporären Ordner. Benötigt werden `gpg`, `gzip`, `setsid` und `pgrep`. Ein Test schickt Signale an eine Prozessgruppe, deshalb nicht in einer Umgebung ohne Prozesssteuerung ausführen.

## Offene Punkte

- **Verschlüsselter Export nur interaktiv:** Gilt nur noch für `exportDB.sh` selbst (Rückfrage "Dump verschlüsseln?" und Passwort brauchen ein Terminal). Für Backups ist es gelöst: `backupAll.sh` verschlüsselt asymmetrisch mit GPG ohne Tastatur (siehe "Backups verschlüsseln (GPG)"). Ein Cron-Einsatz von `exportDB.sh` allein mit Passwort bleibt offen (Vorschlag: `DB_DUMP_PASSFILE` in `dbtools.conf`, Datei mit Rechten 600, per `--passphrase-file` an gpg).
- **Abbruch des Exports:** Der Aufräum-Trap im Export greift sofort bei Ctrl+C. Ein gezieltes `kill <pid>` nur auf das Skript (ohne Prozessgruppe) wirkt erst nach dem Ende des Dumps. Ein geschlossenes Terminal (SIGHUP) wird nicht behandelt.
