# Utilities: upcoming, weekly report, time tracking, countdowns, backup, auto-sync, duplicate, doctor.
set_conf() { # KEY VALUE
  mkdir -p "$(dirname "$CONF")"; touch "$CONF"
  { grep -v "^$1=" "$CONF"; printf '%s=%q\n' "$1" "$2"; } > "$CONF.tmp"; mv "$CONF.tmp" "$CONF"
  printf -v "$1" '%s' "$2"
}
days_to() { to_jd "$1"; local a=$JD; to_jd "$(today)"; echo $((a-JD)); }

# --- Upcoming events and task deadlines ---------------------------------
upcoming() {
  local i d f out now limit l due; now=$(today); limit=$(add_days "$now" 7)
  title "Next 7 days"
  for ((i=0;i<7;i++)); do d=$(add_days "$now" $i); out=$(event_files "$d" | while IFS= read -r f; do event_line "$f"; done); [ -n "$out" ] && printf '%s\n' "$out"; done
  title "Task deadlines (overdue and next 7 days)"
  task_raw | while IFS= read -r l; do
    [[ "$l" =~ due:\ *([0-9]{4}-[0-9]{2}-[0-9]{2}) ]] || continue
    due=${BASH_REMATCH[1]}; l=${l#*- \[ \] }
    if [[ "$due" < "$now" ]]; then printf '%s|\033[38;5;203mOVERDUE %s  %s\033[0m\n' "$due" "$due" "$l"
    elif ! [[ "$due" > "$limit" ]]; then printf '%s|%s          %s\n' "$due" "$due" "$l"; fi
  done | sort -u | cut -d'|' -f2-
  title "Countdowns"; countdown_list
}

# --- Weekly report --------------------------------------------------------
# section NOTE HEADING-REGEX: non empty lines of the matching sections
section() { awk -v h="$2" '/^##+ /{on=($0 ~ "^##+ ("h")")?1:0;next} on&&!/^- *(\[.\])? *$/&&NF' "$1"; }
weekly_report() {
  local d start i f out tmp fmt n h body
  ask d "Any date of the week" "${CUR:-$(today)}"; valid_date "$d" || { echo "Invalid date."; return 1; }
  echo "Format:"; choose $FORMATS || return 0; fmt="$PICK"
  start=$(add_days "$d" "-$(weekday "$d")"); tmp=$(mktemp -d "${TMPDIR:-/tmp}/work.XXXXXX") || return 1
  n="$tmp/weekly-report_$start.md"
  { printf '# Weekly report, week of %s\n\n## Events\n\n' "$start"
    for ((i=0;i<7;i++)); do
      event_files "$(add_days "$start" $i)" | while IFS= read -r f; do
        printf -- '- %s %s-%s [%s] %s\n' "$(field "$f" date)" "$(field "$f" start)" "$(field "$f" end)" "$(field "$f" category)" "$(field "$f" title)"
      done
    done
    for h in Decisions Actions "Open Questions"; do
      printf '\n## %s\n' "$h"
      for ((i=0;i<7;i++)); do
        while IFS= read -r f; do
          [ -f "$f" ] || continue
          body=$(section "$f" "$h"); [ -n "$body" ] && printf '\n### %s\n\n%s\n' "$(basename "$f" .md)" "$body"
        done < <(notes_on "$(add_days "$start" $i)")
      done
    done
    printf '\nEncrypted notes are not included.\n'
  } > "$n"
  out="$EXPORT_DIR/reports"; mkdir -p "$out"
  if convert "$n" "$fmt" "$out/weekly-report_$start.$fmt" "$tmp"; then echo "Report: $out/weekly-report_$start.$fmt"; fi
  rm -rf "$tmp"
}

# --- Time tracking and pomodoro ------------------------------------------
timer_start() {
  local c l; [ -f "$DATA/.state/timer" ] && { echo "A timer is already running."; timer_status; return 1; }
  ask c "Category ($(cut -d'|' -f1 "$DATA/categories" | tr '\n' ' '))" work; cat_exists "$c" || { echo "Unknown category."; return 1; }
  ask l "Project or task" general
  printf '%s|%s|%s|%s\n' "$(date +%s)" "$(date '+%Y-%m-%d %H:%M:%S')" "$c" "${l//|//}" > "$DATA/.state/timer"; echo "Timer started."
}
timer_status() {
  local t s c l; [ -f "$DATA/.state/timer" ] || { echo "No timer running."; return 0; }
  IFS='|' read -r t s c l < "$DATA/.state/timer"; t=$(( $(date +%s)-t ))
  printf 'Running: [%s] %s since %s (%02d:%02d:%02d)\n' "$c" "$l" "$s" $((t/3600)) $((t%3600/60)) $((t%60))
}
timer_stop() {
  local t s c l; [ -f "$DATA/.state/timer" ] || { echo "No timer running."; return 0; }
  IFS='|' read -r t s c l < "$DATA/.state/timer"; t=$(( $(date +%s)-t ))
  [ -f "$DATA/timelog.csv" ] || echo "start|seconds|category|label" > "$DATA/timelog.csv"
  printf '%s|%s|%s|%s\n' "$s" $t "$c" "$l" >> "$DATA/timelog.csv"; mv "$DATA/.state/timer" "$DATA/.state/timer.last"
  printf 'Logged %02d:%02d:%02d on [%s] %s\n' $((t/3600)) $((t%3600/60)) $((t%60)) "$c" "$l"
}
timer_report() {
  [ -f "$DATA/timelog.csv" ] || { echo "No time logged yet."; return 0; }
  local m; ask m "Month (YYYY-MM)" "$(date +%Y-%m)"
  awk -F'|' -v m="$m" 'index($1,m)==1{h[$3" / "$4]+=$2; tot+=$2} END{for(k in h)printf "  %-30s %6.2f h\n",k,h[k]/3600; printf "  %-30s %6.2f h\n","TOTAL",tot/3600}' "$DATA/timelog.csv"
}
pomodoro() {
  local m s k; ask m "Minutes" 25; case "$m" in ''|*[!0-9]*) return 1 ;; esac
  s=$((10#$m*60)); local end=$(( $(date +%s)+s ))
  echo "Press q to cancel."
  while [ $s -gt 0 ]; do
    printf '\r\033[1;38;5;215m  %02d:%02d \033[0m' $((s/60)) $((s%60))
    k=""; read -r -s -n1 -t 1 k; { [ "$k" = q ] || [ "$k" = $'\033' ]; } && { echo; echo "Cancelled."; return 0; }
    s=$((end-$(date +%s)))
  done
  echo; notify "tcal: pomodoro finished" "$m minutes done. Take a break."
}

# --- Countdowns -----------------------------------------------------------
countdown_list() {
  local d t n
  [ -s "$DATA/countdowns" ] || { echo "  No countdowns."; return 0; }
  sort "$DATA/countdowns" | while IFS='|' read -r d t; do
    n=$(days_to "$d")
    if [ $n -lt 0 ]; then printf '  %s  \033[38;5;103m%s (%d days ago)\033[0m\n' "$d" "$t" $((-n)); else printf '  %s  \033[38;5;215m%4d days\033[0m  %s\n' "$d" $n "$t"; fi
  done
}
countdown_add() {
  local t d; ask t "Deadline name"; [ -n "$t" ] || return 0; ask d "Date (YYYY-MM-DD)"
  valid_date "$d" || { echo "Invalid date."; return 1; }
  echo "$d|$t" >> "$DATA/countdowns"; echo "Added."
}
countdown_delete() {
  local l; local a=()
  [ -s "$DATA/countdowns" ] || { echo "No countdowns."; return 0; }
  while IFS= read -r l; do a[${#a[@]}]="$l"; done < "$DATA/countdowns"
  choose "${a[@]}" || return 0
  L="$PICK" awk '$0!=ENVIRON["L"]' "$DATA/countdowns" > "$DATA/countdowns.tmp"; mv "$DATA/countdowns.tmp" "$DATA/countdowns"
}

# --- Backup ---------------------------------------------------------------
backup() {
  local dir="${BACKUP_DIR:-$HOME/tcal-backups}" out PASS="" tmp
  get_pass new || return 1
  mkdir -p "$dir"; out="$dir/tcal-$(date +%Y%m%d-%H%M%S).tar.gz.gpg"; tmp=$(mktemp -d "${TMPDIR:-/tmp}/work.XXXXXX") || return 1
  if tar -C "$DATA" --exclude=./.git --exclude=./.state -czf "$tmp/b.tar.gz" . && enc_to "$tmp/b.tar.gz" "$out"; then
    echo "Backup: $out"; echo "Restore: gpg -d FILE | tar -xzf - -C EMPTY_FOLDER"
  else echo "Backup failed."; fi
  rm -rf "$tmp"
}

# --- Auto-sync ------------------------------------------------------------
auto_sync() { [ "${AUTOSYNC:-0}" = 1 ] && { echo "Auto-sync..."; GIT_TERMINAL_PROMPT=0 data_sync; }; return 0; }
toggle_autosync() {
  if [ "${AUTOSYNC:-0}" = 1 ]; then set_conf AUTOSYNC 0; echo "Auto-sync disabled."
  else set_conf AUTOSYNC 1; echo "Auto-sync enabled: runs when the interface opens and closes."; fi
}

# --- Duplicate event ------------------------------------------------------
event_duplicate() {
  event_pick "${CUR:-}" || return 0
  local src="$PICK" d s p
  ask d "New date" "$(add_days "$(field "$src" date)" 7)"; valid_date "$d" || { echo "Invalid date."; return 1; }
  s=$(field "$src" start); conflicts "$d" "$s" "$(field "$src" end)"
  p=$(event_path "$d" "$s" "$(field "$src" title)" "$(field "$src" category)"); cp "$src" "$p"; vault_strip "$p"
  set_field "$p" date "$d"; set_field "$p" note ""; echo "Created: ${p#$DATA/}"
}

# --- Doctor ---------------------------------------------------------------
check() { # LABEL COMMAND...
  local l="$1"; shift
  if "$@" >/dev/null 2>&1; then printf '  \033[38;5;114mOK     \033[0m %s\n' "$l"; else printf '  \033[38;5;203mMISSING\033[0m %s\n' "$l"; fi
}
has_cron() { crontab -l 2>/dev/null | grep -q 'remind-check'; }
doctor() {
  local c
  echo "Data folder: $DATA"; echo "Config: $CONF"; echo
  for c in gpg git ffmpeg pandoc ollama; do check "$c" have $c; done
  check "LibreOffice (pdf, odp)" office
  check "whisper.cpp ($WHISPER_BIN)" have "$WHISPER_BIN"
  check "whisper model" test -f "$WHISPER_MODEL"
  have ollama && check "Ollama model $OLLAMA_MODEL (server running)" ollama show "$OLLAMA_MODEL"
  case "$(uname -s)" in
    Linux) check "notify-send" have notify-send; check "reminders in crontab" has_cron
           have pactl && check "microphone (default source)" pactl get-default-source ;;
    Darwin) check "reminder agent" test -f "$HOME/Library/LaunchAgents/local.tcal.remind.plist" ;;
  esac
  if vault_on; then check "Obsidian vault ($VAULT_DIR)" test -d "$VAULT_DIR"
  else check "data folder is a Git repository" test -d "$DATA/.git"; check "Git remote" git -C "$DATA" remote get-url origin; fi
}
