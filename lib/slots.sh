# Weekly availability that can be shared with colleagues (no titles, no categories).
WORK_START="${WORK_START:-09:00}"; WORK_END="${WORK_END:-18:00}"
LUNCH_START="${LUNCH_START:-13:00}"; LUNCH_END="${LUNCH_END:-14:00}"
WORK_DAYS="${WORK_DAYS:-5}"   # days from Monday
MIN_SLOT="${MIN_SLOT:-30}"    # minutes
zone_name() {
  local z; [ -n "${TZ_LABEL:-}" ] && { echo "$TZ_LABEL"; return; }
  z=$(readlink /etc/localtime 2>/dev/null); case "$z" in *zoneinfo/*) echo "${z##*zoneinfo/}" ;; *) date +%Z ;; esac
}
hhmm() { printf '%02d:%02d' $(($1/60)) $(($1%60)); }
# day_free DATE: one "startmin endmin" line per free slot. Past time is excluded.
day_free() {
  local s e c t cur end now; cur=$(mins "$WORK_START"); end=$(mins "$WORK_END"); now=$(today)
  [[ "$1" < "$now" ]] && return 0
  if [ "$1" = "$now" ]; then t=$(( ($(mins "$(date +%H:%M)")+14)/15*15 )); [ $t -gt $cur ] && cur=$t; fi
  { day_events "$1" | while IFS='|' read -r s e c t; do echo "$(mins "$s") $(( $(mins "$e") + (10#${e:6:2} > 0) ))"; done
    [ -n "$LUNCH_START" ] && echo "$(mins "$LUNCH_START") $(mins "$LUNCH_END")"
    echo "$end $end"; } | sort -n | while read -r s e; do
      [ $s -gt $end ] && s=$end
      [ $((s-cur)) -ge $MIN_SLOT ] && echo "$cur $s"
      [ $e -gt $cur ] && cur=$e
    done
}
# week_slots DATE: "date startmin endmin"
week_slots() {
  local start i d s e; start=$(add_days "$1" "-$(weekday "$1")")
  for ((i=0;i<WORK_DAYS;i++)); do
    d=$(add_days "$start" $i); day_free "$d" | while read -r s e; do echo "$d $s $e"; done
  done
}
slots_text() { # DATE
  local start d s e last="" line=""
  start=$(add_days "$1" "-$(weekday "$1")")
  echo "My availability, week of $start (time zone: $(zone_name))"
  echo
  week_slots "$1" | { while read -r d s e; do
      if [ "$d" != "$last" ]; then [ -n "$line" ] && echo "$line"; line="- ${DAYS[$(weekday "$d")]} $d: $(hhmm $s)-$(hhmm $e)"; last=$d
      else line="$line, $(hhmm $s)-$(hhmm $e)"; fi
    done
    if [ -n "$line" ]; then echo "$line"; else echo "No free slots."; fi; }
}
slots_ics() { # DATE OUTPUT (floating local times)
  local d s e
  { printf 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//tcal//EN\r\n'
    week_slots "$1" | while read -r d s e; do
      printf 'BEGIN:VEVENT\r\nUID:free-%s-%s@tcal\r\nDTSTAMP:%s\r\nDTSTART:%sT%s00\r\nDTEND:%sT%s00\r\nSUMMARY:Available\r\nTRANSP:TRANSPARENT\r\nEND:VEVENT\r\n' \
        "$d" $s "$(date -u +%Y%m%dT%H%M%SZ)" "${d//-/}" "$(hhmm $s | tr -d :)" "${d//-/}" "$(hhmm $e | tr -d :)"
    done
    printf 'END:VCALENDAR\r\n'; } > "$2"
}
clipboard() { # reads stdin
  if have wl-copy && [ -n "${WAYLAND_DISPLAY:-}" ]; then wl-copy
  elif have xclip; then xclip -selection clipboard >/dev/null 2>&1
  elif have pbcopy; then pbcopy
  elif have clip.exe; then clip.exe
  else return 1; fi
}
slots_export() { # DATE FORMAT
  local start out tmp base; start=$(add_days "$1" "-$(weekday "$1")")
  out="$EXPORT_DIR/availability"; mkdir -p "$out"; base="$out/availability_$start"
  case "$2" in
    clipboard) if slots_text "$1" | clipboard; then echo "Copied to the clipboard."; else echo "No clipboard tool: install wl-clipboard or xclip."; return 1; fi ;;
    txt) slots_text "$1" > "$base.txt" && echo "Saved: $base.txt" ;;
    ics) slots_ics "$1" "$base.ics" && echo "Saved: $base.ics" ;;
    pdf|png|docx) tmp=$(mktemp -d "${TMPDIR:-/tmp}/work.XXXXXX") || return 1; slots_text "$1" > "$tmp/availability.md"
      if [ "$2" = png ]; then
        convert "$tmp/availability.md" odt "$tmp/a.odt" "$tmp" && "$(office)" --headless --convert-to png --outdir "$tmp" "$tmp/a.odt" >/dev/null 2>&1 && mv "$tmp/a.png" "$base.png"
      else convert "$tmp/availability.md" "$2" "$base.$2" "$tmp"; fi
      if [ -s "$base.$2" ]; then echo "Saved: $base.$2"; else echo "Export failed (see: tcal doctor)."; return 1; fi ;;
    *) echo "Formats: clipboard txt pdf png docx ics"; return 1 ;;
  esac
}
week_free() { # [DATE] [FORMAT]
  local d="${1:-${CUR:-$(today)}}" fmt="${2:-}"
  valid_date "$d" || { echo "Invalid date."; return 1; }
  slots_text "$d"; echo
  if [ -z "$fmt" ]; then [ -t 0 ] || return 0; echo "Share as:"; choose clipboard txt pdf png docx ics || return 0; fmt="$PICK"; fi
  slots_export "$d" "$fmt"
}
