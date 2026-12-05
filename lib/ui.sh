# Full-screen keyboard interface.
pause() { echo; read -r -s -n1 -p "Press any key..."; }
run() { clear; tput cnorm 2>/dev/null; ( "$@" ); pause; }
ui_main() {
  [ -t 0 ] || die "The interface needs a terminal. See: tcal help"
  local view=month k rest
  CUR=$(today)
  trap 'tput cnorm 2>/dev/null; clear' EXIT
  trap 'exit 130' INT TERM
  while :; do
    local screen; screen=$("view_$view" "$CUR")
    clear; tput civis 2>/dev/null
    echo "$screen"
    printf '\n\033[2m[y]ear [m]onth [w]eek [d]ay | h/l day  j/k week  [/] month  t today  g goto\n[a]dd [e]dit/note [x]delete [n]otes [i]quick note [r]ecord [T]asks [D]one\n[s]earch [c]ategories [S]ync [E]xport  q quit\033[0m\n'
    IFS= read -r -s -n1 k || break
    if [ "$k" = $'\033' ]; then
      read -r -s -n2 -t 1 rest
      case "$rest" in '[A') k=k ;; '[B') k=j ;; '[C') k=l ;; '[D') k=h ;; *) k="" ;; esac
    fi
    case "$k" in
      y) view=year ;; m) view=month ;; w) view=week ;; d|'') view=day ;;
      h) CUR=$(add_days "$CUR" -1) ;; l) CUR=$(add_days "$CUR" 1) ;;
      k) CUR=$(add_days "$CUR" -7) ;; j) CUR=$(add_days "$CUR" 7) ;;
      '[') CUR=$(shift_month "$CUR" -1) ;; ']') CUR=$(shift_month "$CUR" 1) ;;
      t) CUR=$(today) ;;
      g) tput cnorm 2>/dev/null; read -r -p "Go to date: " rest; valid_date "$rest" && CUR="$rest" ;;
      a) run event_add ;; e) run event_edit ;; x) run event_delete ;;
      n) run note_cmd ;; i) run note_cmd quick ;; r) run record ;;
      T) run task_list ;; D) run task_done ;;
      s) clear; tput cnorm 2>/dev/null; read -r -p "Search: " rest; run search "$rest" ;;
      c) run category_menu ;; S) run data_sync ;; E) run export_ics "$DATA/tcal.ics" ;;
      q) break ;;
    esac
  done
}
