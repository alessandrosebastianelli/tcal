# Single screen form to create or edit an event. Every field has a micro menu.
F_LABEL=(Title Date Start End Category "Reminder (min)" Location People Tags "Note template" Repeat "Week days" Until)
F_KEY=(title date start end category remind location people tags)
cycle() { # VALUE STEP OPTIONS...
  local v="$1" step=$2 i n; shift 2; local o=("$@"); n=${#o[@]}
  for ((i=0;i<n;i++)); do [ "${o[$i]}" = "$v" ] && break; done
  echo "${o[$(( (i+step+n)%n ))]}"
}
# Change the start and keep the same length.
form_start() {
  local new a len
  new=$(norm_time "$1") || { V[2]="$1"; return; }
  if a=$(norm_time "${V[2]}") && len=$(norm_time "${V[3]}"); then
    len=$(( $(mins "$len")-$(mins "$a") )); [ $len -gt 0 ] || len=60
    a=$(( $(mins "$new")+len )); [ $a -le 1439 ] || a=1439
    V[3]="$(hhmm_of $a):00"
  fi
  V[2]="$new"
}
# Open the micro menu of field $1. Uses V and file of the caller.
form_menu() {
  local i=$1 l o=() c col
  case $i in
    0) pick_used "Recent titles" "${V[0]}" "$(used_values title)" && V[0]="$PICKED" ;;
    1) pick_date "${V[1]}" && V[1]="$PICKED" ;;
    2) pick_start "${V[1]}" "${V[2]}" "$file" && form_start "$PICKED" ;;
    3) norm_time "${V[2]}" >/dev/null || return 1
       pick_end "${V[1]}" "$(norm_time "${V[2]}")" "${V[3]}" "$file" && V[3]=$(norm_time "$PICKED" || echo "$PICKED") ;;
    4) while IFS='|' read -r c col; do o[${#o[@]}]="$c"$'\t\033['"$col"'m████'; done < "$CATS"
       o[${#o[@]}]="+ new category"
       pick_list "Category" "${V[4]}" "${o[@]}" || return 1
       if [ "$PICKED" = "+ new category" ]; then
         printf '\n'; read_line "New category name (Esc: back): " && [ -n "$LINE" ] || return 1
         PICKED=$(slug "$LINE")
       fi
       [ -n "$PICKED" ] || return 1
       cat_exists "$PICKED" || { echo "$PICKED|36" >> "$DATA/categories"; theme_categories; }
       V[4]="$PICKED" ;;
    5) pick_list "Reminder before the event (minutes)" "${V[5]}" $'0\tno reminder' $'5\t5 minutes' $'10\t10 minutes' $'15\t15 minutes' $'30\t30 minutes' $'60\t1 hour' $'120\t2 hours' $'1440\t1 day' $'2880\t2 days' && V[5]="$PICKED" ;;
    6) pick_used "Location" "${V[6]}" "$(used_values location)" && V[6]="$PICKED" ;;
    7) pick_used "People (select again to remove)" "" "$(used_marks @)" || return 1
       if [ -z "$PICKED" ]; then V[7]=""; else V[7]=$(toggle_word "${V[7]}" "@${PICKED#@}"); fi ;;
    8) pick_used "Tags (select again to remove)" "" "$(used_marks '#')" || return 1
       if [ -z "$PICKED" ]; then V[8]=""; else V[8]=$(toggle_word "${V[8]}" "#${PICKED#\#}"); fi ;;
    9) l=$(for c in "$DATA"/templates/*.md; do c=${c##*/}; echo "${c%.md}"; done)
       pick_used "Create a linked note from a template" "${V[9]}" "$l" && V[9]="$PICKED" ;;
    10) pick_list "Repeat" "${V[10]}" none daily weekly biweekly monthly && V[10]="${PICKED:-none}" ;;
    11) pick_list "Week days (select again to remove)" "" mon tue wed thu fri sat sun || return 1
        c=$(toggle_word "${V[11]//,/ }" "$PICKED"); V[11]=${c// /,} ;;
    12) pick_date "${V[12]:-${V[1]}}" && V[12]="$PICKED" ;;
  esac
}
form_set() { # FILE KEY VALUE: also adds keys missing in older events
  if grep -q "^$2:" "$1"; then set_field "$1" "$2" "$3"; elif [ -n "$3" ]; then add_field "$1" "$2" "$3"; fi
}
form_note() { # FILE TEMPLATE
  local t="$DATA/templates/$2.md" title d c
  [ -n "$2" ] || return 0
  [ -f "$t" ] || { echo "Template not found: $2"; return 0; }
  title=$(field "$1" title); d=$(field "$1" date); c=$(field "$1" category)
  NOTE=$(note_path "$d" "$title" "$c")
  T="$title" D_="$d" C="$c" awk '!a&&/^title:/{print "title: "ENVIRON["T"];a=1;next} !b&&/^date:/{print "date: "ENVIRON["D_"];b=1;next} !c&&/^category:/{print "category: "ENVIRON["C"];c=1;next} {print}' "$t" > "$NOTE.new"
  carry_over "$title" "$NOTE.new"; mv "$NOTE.new" "$NOTE"
  set_field "$1" note "${NOTE#$DATA/}"; echo "Note created: ${NOTE#$DATA/}"
}
# event_form [FILE]: without FILE a new event is created.
event_form() {
  local file="${1:-}" cur=0 i c err="" s n open save
  local cats=(); while IFS='|' read -r c i; do cats[${#cats[@]}]="$c"; done < "$DATA/categories"
  s="${PREFILL:-09:00:00}"
  local V=("" "${CUR:-$(today)}" "$s" "$(printf '%02d:%s' $(( (10#${s:0:2}+1)%24 )) "${s:3}")" "${cats[0]}" "$REMIND_DEFAULT" "" "" "" "" none "" "")
  local rows=(0 1 2 3 4 5 6 7 8 9 10 11 12)
  if [ -n "$file" ]; then
    rows=(0 1 2 3 4 5 6 7 8); for i in 0 1 2 3 4 5 6 7 8; do V[$i]=$(field "$file" ${F_KEY[$i]}); done
  fi
  n=${#rows[@]} # row n is the Save button
  while :; do
    clear; printf '\033[%sm %s \033[0m\n\n' "$C_TITLE" "$([ -n "$file" ] && echo 'Edit event' || echo 'New event')"
    for ((i=0;i<n;i++)); do
      if [ $i = $cur ]; then printf '  \033[1;38;5;215m> %-15s\033[0m \033[48;5;237m %-40s \033[38;5;111m▼\033[0m\n' "${F_LABEL[$i]}" "${V[$i]}"
      else printf '    %-15s  %s\n' "${F_LABEL[$i]}" "${V[$i]}"; fi
    done
    if [ $cur = $n ]; then printf '\n  \033[1;38;5;234;48;5;114m  Save  \033[0m\n'; else printf '\n  \033[48;5;237m  Save  \033[0m\n'; fi
    printf '\033[38;5;203m%s\033[0m\n' "$err"
    printf '\033[38;5;103mUp/Down/Tab: field | Enter, Right or click: menu | type to edit | Esc: cancel\033[0m'
    open=""; save=""
    mouse_on
    read_key
    case "$K" in
      tab|down|wheeldown) cur=$(( (cur+1)%(n+1) )) ;;
      up|wheelup) cur=$(( (cur+n)%(n+1) )) ;;
      back) [ $cur -lt $n ] && [ -n "${V[$cur]}" ] && V[$cur]=${V[$cur]%?} ;;
      esc) mouse_off; cancel_action ;;
      right) [ $cur -lt $n ] && open=1 ;;
      left) [ $cur = 4 ] && V[4]=$(cycle "${V[4]}" -1 "${cats[@]}") ;;
      enter) if [ $cur = $n ]; then save=1
             elif [ $cur = 0 ] && [ -n "${V[0]}" ]; then cur=1
             else open=1; fi ;;
      click) i=$((MY-3))
             if [ $i -ge 0 ] && [ $i -lt $n ]; then cur=$i; open=1
             elif [ $MY = $((n+4)) ]; then cur=$n; save=1; fi ;;
      none) ;;
      *) [ $cur -lt $n ] && V[$cur]="${V[$cur]}$K" ;;
    esac
    if [ -n "$open" ]; then
      if form_menu $cur; then s=1; else s=0; fi
      cats=(); while IFS='|' read -r c i; do cats[${#cats[@]}]="$c"; done < "$DATA/categories"
      [ $s = 1 ] && cur=$((cur+1))
    fi
    [ -n "$save" ] || continue
    err=""; local st en; st=$(norm_time "${V[2]}"); en=$(norm_time "${V[3]}")
    if [ -z "${V[0]}" ]; then err="Title is required."
    elif ! valid_date "${V[1]}"; then err="Invalid date."
    elif [ -z "$st" ] || [ -z "$en" ] || ! [[ "$en" > "$st" ]]; then err="Invalid times (end must be after start)."
    elif ! cat_exists "${V[4]}"; then err="Unknown category."
    elif [[ ! "${V[5]}" =~ ^[0-9]+$ ]]; then err="Reminder must be a number."
    elif [ $n = 13 ] && [ "${V[10]}" != none ] && ! { valid_date "${V[12]}" && parse_days "${V[11]}" >/dev/null; }; then err="Repeat needs a valid end date (week days: mon,wed)."
    else
      V[2]=$st; V[3]=$en; mouse_off; clear
      conflicts "${V[1]}" "$st" "$en" "$file"
      if [ -z "$file" ]; then
        file=$(event_path "${V[1]}" "$st" "${V[0]}" "${V[4]}")
        printf -- '---\ntitle: %s\ndate: %s\nstart: %s\nend: %s\ncategory: %s\nremind: %s\nnote:\n---\n' "${V[@]:0:6}" > "$file"
        for i in 6 7 8; do form_set "$file" ${F_KEY[$i]} "${V[$i]}"; done
        echo "Saved: ${V[0]}"; make_series "$file" "${V[10]}" "${V[11]}" "${V[12]}"; form_note "$file" "${V[9]}"
      else
        for i in 0 1 2 3 4 5 6 7 8; do form_set "$file" ${F_KEY[$i]} "${V[$i]}"; done
        rename_event "$file"; echo "Updated."
      fi
      return 0
    fi
  done
}
# Keep the file name in line with date and start time.
rename_event() {
  local d s; d=$(field "$1" date); s=$(field "$1" start)
  case "${1##*/}" in "${d}_${s//:/}_"*) RENAMED="$1" ;; *) RENAMED=$(event_path "$d" "$s" "$(field "$1" title)" "$(field "$1" category)"); mv "$1" "$RENAMED" ;; esac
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
