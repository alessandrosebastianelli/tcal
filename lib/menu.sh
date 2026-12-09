# Menu bar and pop-up windows. Entries: "Label|shortcut|action".
# An action is either "key:X" (same as pressing X) or a command to run on its own screen.
MENUS=(Calendar Events Notes Tools Settings)
menu_items() {
  case $1 in
    0) ITEMS=("Week view|w|key:w" "Day view|d|key:d" "Month view|m|key:m" "Year view|y|key:y" "Today|t|key:t" "Go to date...|g|key:g" "Upcoming and deadlines|U|upcoming" "Share free slots (week)|F|key:F") ;;
    1) ITEMS=("New event|a|key:a" "Edit / note / record|e|key:e" "Duplicate event||event_duplicate" "Delete event|x|key:x" "Restore from trash||trash_restore" "Import .ics||import_ics" "Free slots||free_slots_here" "Categories|c|key:c" "Export calendar (.ics)|E|key:E") ;;
    2) ITEMS=("Notes menu|n|key:n" "Quick note|i|key:i" "Record audio|r|key:r" "Meeting: notes + recording||meeting_start" "Tasks|T|key:T" "Mark task done|D|key:D" "Search|s|key:s" "Export notes|X|key:X" "Weekly report||weekly_report" "Delete note||note_delete" "People (@name)||people_menu" "Tags (#tag)||tags_menu") ;;
    3) ITEMS=("Statistics|P|key:P" "Start timer||timer_start" "Timer status||timer_status" "Stop timer||timer_stop" "Time report||timer_report" "Pomodoro||pomodoro" "Countdowns||countdown_list" "Add countdown||countdown_add" "Delete countdown||countdown_delete") ;;
    4) ITEMS=("Sync now|S|key:S" "Auto-sync on/off||toggle_autosync" "Import GNOME calendars||gcal_now" "Choose GNOME calendars||gcal_setup" "GNOME calendars status||gcal_status" "Auto-commit on/off||toggle_autocommit" "History and versions||history_menu" "Encrypted backup||backup" "Obsidian vault||vault_menu" "Test microphone and audio||audio_test" "Transcription model||whisper_menu" "Summary model (Ollama)||ollama_menu" "Choose editor|O|key:O" "Next animation|A|key:A" "Doctor (check setup)||doctor" "Update tcal||self_update" "Quit|q|key:q") ;;
  esac
}
free_slots_here() { free_slots "$CUR"; }
menu_bar() { # [ACTIVE]
  local i
  for i in 0 1 2 3 4; do
    if [ "${1:-}" = $i ]; then printf '\033[1;38;5;234;48;5;215m %d %s \033[0m' $((i+1)) "${MENUS[$i]}"
    else printf '\033[48;5;237m \033[1;38;5;215m%d\033[0;48;5;237m %s \033[0m' $((i+1)) "${MENUS[$i]}"; fi
  done
}
# Column (1 based) where menu I starts on the bar.
menu_x() { local i x=1; for ((i=0;i<$1;i++)); do x=$((x+${#MENUS[$i]}+4)); done; echo $x; }
menu_at() { local i x; for i in 4 3 2 1 0; do x=$(menu_x $i); [ $1 -ge $x ] && [ $1 -lt $((x+${#MENUS[$i]}+4)) ] && { echo $i; return; }; done; }
hline() { local s; printf -v s '%*s' $1 ''; printf '%s' "${s// /─}"; }
draw_window() { # MENU SELECTED X
  local i l k rest pad w=36 x=$3 bg
  printf '\033[1;1H'; menu_bar $1
  printf '\033[2;%dH\033[38;5;111;48;5;236m┌%s┐\033[0m' $x "$(hline $w)"
  for ((i=0;i<${#ITEMS[@]};i++)); do
    IFS='|' read -r l k rest <<< "${ITEMS[$i]}"
    printf -v pad '%*s' $((w-4-${#l}-${#k})) ''
    if [ $i = $2 ]; then bg='1;38;5;234;48;5;111'; else bg='38;5;253;48;5;236'; fi
    printf '\033[%d;%dH\033[38;5;111;48;5;236m│\033[%sm  %s%s%s  \033[0;38;5;111;48;5;236m│\033[0m' $((i+3)) $x "$bg" "$l" "$pad" "$k"
  done
  printf '\033[%d;%dH\033[38;5;111;48;5;236m└%s┘\033[0m' $((i+3)) $x "$(hline $w)"
  printf '\033[%d;%dH\033[38;5;103m arrows move, Enter select, Esc close \033[0m' $((i+4)) $x
}
# Open menu number $1. Sets NEXT or runs the chosen action.
open_menu() {
  local m=$1 sel=0 c seq x b mx my pick cols
  while :; do
    menu_items $m
    cols=$(tput cols 2>/dev/null || echo 80); x=$(menu_x $m); [ $((x+38)) -gt $cols ] && x=$((cols-38)); [ $x -lt 1 ] && x=1
    clear; printf '%s' "$SCREEN"; draw_window $m $sel $x
    pick=""
    IFS= read -r -s -n1 c || return 0
    case "$c" in
      $'\033')
        c=""; read -r -s -n1 -t 1 c
        [ "$c" = '[' ] || return 0
        read -r -s -n1 -t 1 c
        case "$c" in
          A) sel=$(((sel+${#ITEMS[@]}-1)%${#ITEMS[@]})) ;; B) sel=$(((sel+1)%${#ITEMS[@]})) ;;
          C) m=$(((m+1)%5)); sel=0 ;; D) m=$(((m+4)%5)); sel=0 ;;
          '<') seq=""; while read -r -s -n1 -t 1 c; do case "$c" in M|m) break ;; *) seq="$seq$c" ;; esac; done
               [ "$c" = M ] || continue
               IFS=';' read -r b mx my <<< "$seq"
               [ "$b" = 0 ] || continue
               if [ $my = 1 ]; then b=$(menu_at $mx); [ -n "$b" ] || return 0; m=$b; sel=0
               elif [ $my -ge 3 ] && [ $((my-3)) -lt ${#ITEMS[@]} ] && [ $mx -ge $x ] && [ $mx -lt $((x+38)) ]; then sel=$((my-3)); pick=1
               else return 0; fi ;;
        esac ;;
      '') pick=1 ;;
      k) sel=$(((sel+${#ITEMS[@]}-1)%${#ITEMS[@]})) ;; j) sel=$(((sel+1)%${#ITEMS[@]})) ;;
      h) m=$(((m+4)%5)); sel=0 ;; l) m=$(((m+1)%5)); sel=0 ;;
      [1-5]) m=$((c-1)); sel=0 ;;
      q|M|' ') return 0 ;;
    esac
    if [ -n "$pick" ]; then
      local label key action; IFS='|' read -r label key action <<< "${ITEMS[$sel]}"
      case "$action" in key:*) NEXT=${action#key:} ;; *) run "$action" ;; esac
      return 0
    fi
  done
}
