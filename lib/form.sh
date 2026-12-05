# Single screen form to create or edit an event.
F_LABEL=(Title Date Start End Category "Reminder (min)" Repeat "Week days" Until)
cycle() { # VALUE STEP OPTIONS...
  local v="$1" step=$2 i n; shift 2; local o=("$@"); n=${#o[@]}
  for ((i=0;i<n;i++)); do [ "${o[$i]}" = "$v" ] && break; done
  echo "${o[$(( (i+step+n)%n ))]}"
}
# event_form [FILE]: without FILE a new event is created.
event_form() {
  local file="${1:-}" cur=0 n=9 i c seq err="" wait=1 s
  [ "${BASH_VERSINFO[0]}" -ge 4 ] && wait=0.05
  local cats=(); while IFS='|' read -r c i; do cats[${#cats[@]}]="$c"; done < "$DATA/categories"
  s="${PREFILL:-09:00:00}"
  local V=("" "${CUR:-$(today)}" "$s" "$(printf '%02d:%s' $(( (10#${s:0:2}+1)%24 )) "${s:3}")" "${cats[0]}" "$REMIND_DEFAULT" none "" "")
  if [ -n "$file" ]; then
    n=6; i=0; for c in title date start end category remind; do V[$i]=$(field "$file" $c); i=$((i+1)); done
  fi
  while :; do
    clear; printf '\033[%sm %s \033[0m\n\n' "$C_TITLE" "$([ -n "$file" ] && echo 'Edit event' || echo 'New event')"
    for ((i=0;i<n;i++)); do
      if [ $i = $cur ]; then printf '  \033[1;38;5;215m> %-15s\033[0m \033[48;5;237m %-40s \033[0m\n' "${F_LABEL[$i]}" "${V[$i]}"
      else printf '    %-15s  %s\n' "${F_LABEL[$i]}" "${V[$i]}"; fi
    done
    printf '\n\033[38;5;203m%s\033[0m\n' "$err"
    printf '\033[38;5;103mUp/Down/Tab: field | Left/Right: change category or repeat | Enter: save | Esc: cancel\033[0m'
    IFS= read -r -s -n1 c || cancel_action
    case "$c" in
      $'\t') cur=$(( (cur+1)%n )) ;;
      $'\177'|$'\b') [ -n "${V[$cur]}" ] && V[$cur]=${V[$cur]%?} ;;
      $'\033') seq=""; read -r -s -n2 -t $wait seq
        case "$seq" in
          '[A') cur=$(( (cur+n-1)%n )) ;; '[B') cur=$(( (cur+1)%n )) ;;
          '[C'|'[D') i=1; [ "$seq" = '[D' ] && i=-1
            [ $cur = 4 ] && V[4]=$(cycle "${V[4]}" $i "${cats[@]}")
            [ $cur = 6 ] && V[6]=$(cycle "${V[6]}" $i none daily weekly biweekly monthly) ;;
          '') cancel_action ;;
        esac ;;
      '') err=""; local st en; st=$(norm_time "${V[2]}"); en=$(norm_time "${V[3]}")
        if [ -z "${V[0]}" ]; then err="Title is required."
        elif ! valid_date "${V[1]}"; then err="Invalid date."
        elif [ -z "$st" ] || [ -z "$en" ] || ! [[ "$en" > "$st" ]]; then err="Invalid times (end must be after start)."
        elif ! cat_exists "${V[4]}"; then err="Unknown category."
        elif [[ ! "${V[5]}" =~ ^[0-9]+$ ]]; then err="Reminder must be a number."
        elif [ $n = 9 ] && [ "${V[6]}" != none ] && ! { valid_date "${V[8]}" && parse_days "${V[7]}" >/dev/null; }; then err="Repeat needs a valid end date (week days: mon,wed)."
        else
          V[2]=$st; V[3]=$en; clear
          conflicts "${V[1]}" "$st" "$en" "$file"
          if [ -z "$file" ]; then
            file=$(event_path "${V[1]}" "$st" "${V[0]}")
            printf -- '---\ntitle: %s\ndate: %s\nstart: %s\nend: %s\ncategory: %s\nremind: %s\nnote:\n---\n' "${V[@]:0:6}" > "$file"
            echo "Saved: ${V[0]}"; make_series "$file" "${V[6]}" "${V[7]}" "${V[8]}"
          else
            i=0; for c in title date start end category remind; do set_field "$file" $c "${V[$i]}"; i=$((i+1)); done
            rename_event "$file"; echo "Updated."
          fi
          return 0
        fi ;;
      *) V[$cur]="${V[$cur]}$c" ;;
    esac
  done
}
# Keep the file name in line with date and start time.
rename_event() {
  local d s; d=$(field "$1" date); s=$(field "$1" start)
  case "${1##*/}" in "${d}_${s//:/}_"*) RENAMED="$1" ;; *) RENAMED=$(event_path "$d" "$s" "$(field "$1" title)"); mv "$1" "$RENAMED" ;; esac
}
# --- Move and resize blocks in the grid -----------------------------------
select_next() { # cycle through the events of the selected day
  local f first="" take=""
  while IFS= read -r f; do
    [ -z "$first" ] && first="$f"
    [ -n "$take" ] && { SEL="$f"; return; }
    [ "$f" = "${SEL:-}" ] && take=1
  done < <(event_files "$CUR")
  SEL="$first"
}
# shift_event DAYS MOVE_MINUTES RESIZE_MINUTES
shift_event() {
  [ -n "${SEL:-}" ] && [ -f "$SEL" ] || return 0
  local s e d a b
  s=$(field "$SEL" start); e=$(field "$SEL" end); d=$(field "$SEL" date)
  a=$(( $(mins "$s")+$2 )); b=$(( $(mins "$e")+$2+$3 ))
  [ $a -ge 0 ] && [ $b -le 1439 ] && [ $b -gt $a ] || return 0
  [ $1 -ne 0 ] && d=$(add_days "$d" $1)
  set_field "$SEL" date "$d"; set_field "$SEL" start "$(hhmm $a):${s:6:2}"; set_field "$SEL" end "$(hhmm $b):${e:6:2}"
  rename_event "$SEL"; SEL="$RENAMED"; CUR="$d"
}
