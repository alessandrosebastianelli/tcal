# Full-screen interface with keyboard and mouse (xterm SGR mouse protocol).
mouse_on() { printf '\033[?1000h\033[?1006h'; stty -echo 2>/dev/null; }
mouse_off() { printf '\033[?1000l\033[?1006l'; stty echo 2>/dev/null; }
COMMANDS='ymwdhjkltgaexnirTDscSEOAXPUFM12345[]'
# After an action, a command key runs immediately; any other key goes back.
pause() {
  local k rest
  printf '\n\033[38;5;103m> Enter: back | or press the next command key \033[0m'
  IFS= read -r -s -n1 k || return 0
  if [ "$k" = $'\033' ]; then while read -r -s -n1 -t 1 rest; do :; done; return 0; fi
  [ -n "$k" ] && case "$COMMANDS" in *"$k"*) NEXT="$k" ;; esac
  return 0
}
run() {
  mouse_off; clear; tput cnorm 2>/dev/null
  printf '\033[1;38;5;111m tcal \033[0;38;5;103m| %s | Esc: back\033[0m\n\n' "$CUR"
  trap ':' INT # Ctrl+C stops only the running action
  ( trap 'exit 99' INT; IN_ACTION=1; "$@" )
  local rc=$?
  trap 'exit 130' INT
  vault_organize; auto_commit
  [ $rc -eq 99 ] || pause
}
prompt() { mouse_off; tput cnorm 2>/dev/null; REPLY=""; read_line "$1 (Esc: back): " || return 1; REPLY="$LINE"; }
footer() {
  local item
  for item in "$@"; do
    printf '\033[1;38;5;215m[%s]\033[0;38;5;146m%s\033[0m  ' "${item%%:*}" "${item#*:}"
  done
  echo
}
draw() {
  menu_bar; printf '\n'
  printf '\033[1;38;5;111m tcal \033[0;38;5;103m| %s view | %s\033[0m\n' "$view" "$CUR"
  "view_$view" "$CUR"
  echo
  stats_line
  footer M:enu a:dd e:dit i:'quick note' t:oday U:pcoming q:uit
  printf '\033[2m1-5/Space: menus | arrows move | v select event, Shift+arrows move, +/- resize\033[0m\n'
  jobs_bar
}
# Translate a left click at column $1, row $2 into a selection or a command key.
click() {
  local x=$1 y=$2 total rows line before off day per mi first
  # A click on the animation switches to the next one.
  if [ "${ANIM_ID:-0}" -gt 0 ] && [ $y -ge ${ANIM_ROW:-9999} ] && [ $y -lt $((${ANIM_ROW:-9999}+3)) ]; then anim_next; return; fi
  total=$(printf '%s\n' "$SCREEN" | wc -l); rows=$(tput lines 2>/dev/null || echo 999)
  [ $total -gt $rows ] && y=$((y+total-rows))
  line=$(printf '%s\n' "$SCREEN" | sed -n "${y}p" | sed $'s/\033\\[[0-9;]*m//g')
  # Calendar legend: click hides/shows a calendar, right click shows only that one.
  local cal; cal=$(legend_at "$x" "$line")
  if [ -n "$cal" ]; then if [ -n "${RIGHT:-}" ]; then legend_solo "$cal"; else legend_toggle "$cal"; fi; return; fi
  [ -z "${RIGHT:-}" ] || return 0
  # Menu bar
  if [ $y = 1 ]; then line=$(menu_at $x); [ -n "$line" ] && NEXT=$((line+1)); return; fi
  # Footer buttons
  if [[ "$line" =~ ^\[[a-zA-Z]\] ]]; then
    before=${line:0:$x}
    case "$before" in *\[*) before=${before##*\[}; if [ -n "$before" ]; then NEXT=${before:0:1}; else NEXT=${line:$x:1}; fi ;; esac
    return
  fi
  # A click on an event line opens that day's events.
  if [[ "$line" =~ ^([0-9]{4}-[0-9]{2}-[0-9]{2})\ [0-9]{2}: ]]; then
    CUR="${BASH_REMATCH[1]}"
    [[ "$line" =~ ^[0-9-]+\ ([0-9:]+)-[0-9:]+\ \[[^]]*\]\ (.*)$ ]] && clicked_event "$CUR" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]%"${BASH_REMATCH[2]##*[![:space:]]}"}"
    NEXT=e; return
  fi
  case "$view" in
    month)
      [ $y -ge 5 ] && [ $y -le 10 ] && [ $x -le 28 ] || return
      first="${CUR:0:7}-01"; off=$(weekday "$first")
      day=$(( (y-5)*7 + (x-1)/4 - off + 1 ))
      [ $day -ge 1 ] && [ $day -le "$(month_len "$first")" ] && select_day "$(printf '%s-%02d' "${CUR:0:7}" $day)" ;;
    year)
      per=3; [ "$(tput cols 2>/dev/null || echo 100)" -lt 92 ] && per=2
      [ $y -ge 3 ] || return
      mi=$(( (y-3)/8*per + (x-1)/31 )); [ $mi -le 11 ] && [ $(((x-1)/31)) -lt $per ] || return
      day=$(( (y-3)%8 - 2 )); [ $day -ge 0 ] || return
      printf -v first '%s-%02d-01' "${CUR:0:4}" $((mi+1)); off=$(weekday "$first")
      day=$(( day*7 + ((x-1)%31)/4 - off + 1 ))
      [ $day -ge 1 ] && [ $day -le "$(month_len "$first")" ] && select_day "${first:0:7}-$(printf '%02d' $day)" ;;
    week|day) grid_click $x $y ;;
  esac
}
# First click selects a day, a second click opens it.
select_day() { if [ "$1" = "$CUR" ]; then view=day; else CUR="$1"; fi; }
# Read one input event into KEY (may set NEXT or move the selection).
read_input() {
  local c seq="" b x y
  KEY=none
  while ! IFS= read -r -s -n1 -t $TICK c; do
    [ -n "$RESIZED" ] && { RESIZED=""; return; }
    animate
    # redraw when a background job changes (every 2 seconds at most)
    if [ $((SECONDS-${JOBS_T:-0})) -ge 2 ]; then
      JOBS_T=$SECONDS; c=$(jobs_sig)
      [ "$c" = "${JOBS_SIG:-}" ] || { JOBS_SIG="$c"; return; }
    fi
  done
  [ "$c" = $'\033' ] || { KEY="${c:-d}"; return; }
  read -r -s -n1 -t 1 c || return; [ "$c" = '[' ] || return
  read -r -s -n1 -t 1 c || return
  case "$c" in
    1) read -r -s -n3 -t 1 c
       case "$c" in ';2A') KEY=SUP ;; ';2B') KEY=SDOWN ;; ';2C') KEY=SRIGHT ;; ';2D') KEY=SLEFT ;; esac ;;
    A) KEY=k ;; B) KEY=j ;; C) KEY=l ;; D) KEY=h ;;
    '<') while read -r -s -n1 -t 1 c; do case "$c" in M|m) break ;; *) seq="$seq$c" ;; esac; done
         [ "$c" = M ] || return
         IFS=';' read -r b x y <<< "$seq"
         case "$b" in 0) click "$x" "$y" ;; 2) RIGHT=1; click "$x" "$y"; RIGHT="" ;; 64) KEY='[' ;; 65) KEY=']' ;; esac ;;
  esac
}
ui_main() {
  [ -t 0 ] || die "The interface needs a terminal. See: tcal help"
  view=week; NEXT=""; IN_UI=1; CUR=$(today)
  gcal_sync >/dev/null 2>&1
  auto_pull
  theme_on; anim_init
  RESIZED=""; SEL=""; SEL_KEY=""
  trap 'RESIZED=1' WINCH
  trap 'mouse_off; theme_off; tput cnorm 2>/dev/null; clear; cleanup' EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT TERM
  while :; do
    if [ -n "$NEXT" ]; then KEY="$NEXT"; NEXT=""
    else
      SEL_KEY=""; [ -n "$SEL" ] && [ -f "$SEL" ] && { load_event "$SEL"; SEL_KEY="$E_date|$E_start|$E_title"; }
      SCREEN=$(draw); tput civis 2>/dev/null; mouse_on
      printf '\033[H%s\033[K\033[J' "${SCREEN//$'\n'/$'\033[K\n'}"
      ANIM_ROW=$(( $(printf '%s\n' "$SCREEN" | wc -l) + 2 ))
      read_input
    fi
    case "$KEY" in
      y) view=year ;; m) view=month ;; w) view=week ;; d) view=day ;;
      h) CUR=$(add_days "$CUR" -1) ;; l) CUR=$(add_days "$CUR" 1) ;;
      k) CUR=$(add_days "$CUR" -7) ;; j) CUR=$(add_days "$CUR" 7) ;;
      '[') CUR=$(shift_month "$CUR" -1) ;; ']') CUR=$(shift_month "$CUR" 1) ;;
      t) CUR=$(today) ;;
      g) prompt "Go to date" && valid_date "$REPLY" && CUR="$REPLY" ;;
      a) run event_form; PREFILL="" ;; e) run event_edit; CLICKED="" ;; x) run event_delete ;;
      n) run note_cmd ;; i) run note_cmd quick ;; r) run record ;;
      T) run task_list ;; D) run task_done ;;
      s) prompt "Search" && [ -n "$REPLY" ] && run search "$REPLY" ;;
      c) run category_menu ;; O) run choose_editor; EDITOR_CMD=""; [ -f "$CONF" ] && . "$CONF" ;; S) run data_sync ;; E) run export_ics "$DATA/tcal.ics" ;;
      A) anim_next ;;
      X) run note_export ;;
      P) mouse_off; stats_menu ;;
      [1-5]) open_menu $((KEY-1)) ;;
      M|' ') open_menu 0 ;;
      U) run upcoming ;;
      F) run week_free ;;
      v) select_next ;;
      SUP) shift_event 0 -30 0 ;; SDOWN) shift_event 0 30 0 ;;
      SLEFT) shift_event -1 0 0 ;; SRIGHT) shift_event 1 0 0 ;;
      +) shift_event 0 0 30 ;; -) shift_event 0 0 -30 ;;
      q) break ;;
    esac
  done
  mouse_off; theme_off; clear; auto_commit; auto_push
}
