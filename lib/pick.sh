# Micro menus used by the event form: option lists and a month calendar.
# read_key -> K: up down left right enter esc back tab click wheelup wheeldown or a character.
# For clicks MX and MY hold the column and row.
read_key() {
  local c s="" b wait=1
  [ "${BASH_VERSINFO[0]}" -ge 4 ] && wait=0.05
  IFS= read -r -s -n1 c || cancel_action
  case "$c" in
    '') K=enter ;; $'\t') K=tab ;; $'\177'|$'\b') K=back ;;
    $'\033') K=esc; c=""; read -r -s -n1 -t $wait c
      [ "$c" = '[' ] || return 0
      read -r -s -n1 -t $wait c; K=none
      case "$c" in
        A) K=up ;; B) K=down ;; C) K=right ;; D) K=left ;;
        '<') while read -r -s -n1 -t 1 c; do case "$c" in M|m) break ;; *) s="$s$c" ;; esac; done
             [ "$c" = M ] || return 0
             IFS=';' read -r b MX MY <<< "$s"
             case "$b" in 0) K=click ;; 64) K=wheelup ;; 65) K=wheeldown ;; esac ;;
      esac ;;
    *) K="$c" ;;
  esac
}
# pick_list TITLE CURRENT OPTION...  Options are "value" or "value<TAB>description".
# The chosen value is returned in PICKED; "Type manually..." is always the last entry.
pick_list() {
  local title="$1" cur="$2" i n sel=0 top=0 rows v d; shift 2
  local o=("$@" "Type manually...")
  n=${#o[@]}
  for ((i=0;i<n-1;i++)); do [ "${o[$i]%%$'\t'*}" = "$cur" ] && { sel=$i; break; }; done
  rows=$(( $(tput lines 2>/dev/null || echo 24) - 5 )); [ $rows -gt 14 ] && rows=14; [ $rows -lt 3 ] && rows=3
  top=$((sel-rows/2)); [ $top -gt $((n-rows)) ] && top=$((n-rows)); [ $top -lt 0 ] && top=0
  while :; do
    [ $sel -lt $top ] && top=$sel
    [ $sel -ge $((top+rows)) ] && top=$((sel-rows+1))
    clear; printf '\033[%sm %s \033[0m\n' "$C_TITLE" "$title"
    for ((i=top;i<n && i<top+rows;i++)); do
      v=${o[$i]%%$'\t'*}; d=""; case "${o[$i]}" in *$'\t'*) d=${o[$i]#*$'\t'} ;; esac
      if [ $i = $sel ]; then printf '\033[1;38;5;234;48;5;111m  %-22s\033[0m  %s\033[0m\n' "$v" "$d"
      else printf '\033[48;5;236m  %-22s\033[0m  %s\033[0m\n' "$v" "$d"; fi
    done
    printf '\033[38;5;103mUp/Down or wheel: move | Enter or click: select | Esc: back\033[0m'
    read_key
    case "$K" in
      up|wheelup|k) sel=$(( (sel+n-1)%n )) ;; down|wheeldown|j) sel=$(( (sel+1)%n )) ;;
      esc) return 1 ;;
      click) i=$((top+MY-2)); [ $MY -ge 2 ] && [ $i -lt $n ] && [ $i -lt $((top+rows)) ] || continue; sel=$i; K=enter ;;
    esac
    [ "$K" = enter ] || continue
    if [ $sel = $((n-1)) ]; then
      printf '\n'; read_line "Value (Esc: back): " || continue
      PICKED="$LINE"
    else PICKED=${o[$sel]%%$'\t'*}; fi
    return 0
  done
}
# pick_date INITIAL -> PICKED
pick_date() {
  local d="$1" first off len i day mark
  valid_date "$d" || d=$(today)
  while :; do
    first="${d:0:7}-01"; off=$(weekday "$first"); len=$(month_len "$first")
    clear; printf '\033[%sm %s %s \033[0m\n' "$C_TITLE" "${MONTHS[$((10#${d:5:2}-1))]}" "${d:0:4}"
    printf '\033[38;5;111m Mo  Tu  We  Th  Fr  Sa  Su\033[0m\n'
    for ((i=0;i<off;i++)); do printf '    '; done
    for ((day=1;day<=len;day++)); do
      printf -v mark '%s-%02d' "${d:0:7}" $day
      if [ "$mark" = "$d" ]; then printf '\033[1;38;5;234;48;5;215m %2d \033[0m' $day
      elif [ "$mark" = "$(today)" ]; then printf '\033[1;4;38;5;111m %2d \033[0m' $day
      else printf ' %2d ' $day; fi
      [ $(( (off+day)%7 )) = 0 ] && printf '\n'
    done
    printf '\n\n %s %s\n' "${DAYS[$(weekday "$d")]}" "$d"
    event_list "$d"
    printf '\033[38;5;103mArrows: day/week | [ ] or wheel: month | t: today | m: type | Enter/click: select | Esc: back\033[0m'
    read_key
    case "$K" in
      left) d=$(add_days "$d" -1) ;; right) d=$(add_days "$d" 1) ;;
      up) d=$(add_days "$d" -7) ;; down) d=$(add_days "$d" 7) ;;
      '['|wheelup) d=$(shift_month "$d" -1) ;; ']'|wheeldown) d=$(shift_month "$d" 1) ;;
      t) d=$(today) ;;
      m) printf '\n'; read_line "Date YYYY-MM-DD (Esc: back): " && valid_date "$LINE" && d="$LINE" ;;
      click) i=$(( (MY-3)*7 + (MX-1)/4 - off + 1 ))
             [ $MY -ge 3 ] && [ $MX -le 28 ] && [ $i -ge 1 ] && [ $i -le $len ] || continue
             printf -v PICKED '%s-%02d' "${d:0:7}" $i; return 0 ;;
      enter) PICKED="$d"; return 0 ;;
      esc) return 1 ;;
    esac
  done
}
hhmm_of() { printf '%02d:%02d' $(($1/60)) $(($1%60)); }
# busy_load DATE [IGNORE_FILE]: fills BUSY with "start|end|title" in minutes.
busy_load() {
  local f; BUSY=()
  while IFS= read -r f; do
    [ "$f" = "${2:-}" ] && continue
    load_event "$f"; BUSY[${#BUSY[@]}]="$(mins "$E_start")|$(mins "$E_end")|$E_title"
  done < <(event_files "$1")
}
# busy_in FROM TO -> HIT is the title of the first overlapping event
busy_in() {
  local x s e t; HIT=""
  for x in ${BUSY[@]+"${BUSY[@]}"}; do
    IFS='|' read -r s e t <<< "$x"
    [ $1 -lt $e ] && [ $2 -gt $s ] && { HIT="$t"; return 0; }
  done
  return 1
}
# pick_start DATE CURRENT [IGNORE_FILE] -> PICKED
pick_start() {
  local m t cur="${2:0:5}" o=() BUSY=()
  busy_load "$1" "${3:-}"
  for ((m=0;m<1440;m+=30)); do
    t=$(hhmm_of $m)
    if busy_in $m $((m+30)); then o[${#o[@]}]="$t"$'\t\033[38;5;203mbusy: '"$HIT"
    else o[${#o[@]}]="$t"$'\t\033[38;5;114mfree'; fi
  done
  case "$cur" in *:00|*:30) ;; *) cur="09:00" ;; esac
  pick_list "Start time on $1" "$cur" "${o[@]}"
}
# pick_end DATE START CURRENT_END [IGNORE_FILE] -> PICKED (end time)
pick_end() {
  local a len e d o=() BUSY=()
  a=$(mins "$2"); busy_load "$1" "${4:-}"
  for len in 15 30 45 60 90 120 180 240 480; do
    e=$((a+len)); [ $e -le 1439 ] || continue
    if [ $len -lt 60 ]; then d="${len} min"; else d="$((len/60)) h"; [ $((len%60)) = 0 ] || d="$d $((len%60)) min"; fi
    if busy_in $a $e; then d="$d"$'  \033[38;5;203moverlaps: '"$HIT"; fi
    o[${#o[@]}]="$(hhmm_of $e)"$'\t'"$d"
  done
  [ ${#o[@]} -gt 0 ] || o=("23:59")
  pick_list "Length (end time)" "${3:0:5}" "${o[@]}"
}
# Values already used in events and notes, most frequent first.
used_values() { # KEY (front matter)
  grep -h "^$1: ." "$DATA"/events/*/*.md 2>/dev/null | sed "s/^$1: *//" | sort | uniq -c | sort -rn | sed 's/^ *[0-9]* //' | head -n 30
}
used_marks() { # SYMBOL
  note_roots; find "${NROOTS[@]}" "$DATA/events" -name '*.md' -exec cat {} + 2>/dev/null | tr ' (,\t' '\n\n\n\n' \
    | grep -E "^$1[A-Za-z][A-Za-z0-9_-]*" | sed -E "s/^($1[A-Za-z0-9_-]+).*/\1/" | sort | uniq -c | sort -rn | awk '{print $2}' | head -n 30
}
# pick_used TITLE CURRENT LIST (one value per line)
pick_used() { # TITLE CURRENT LIST
  local l o=("(empty)")
  while IFS= read -r l; do [ -n "$l" ] && o[${#o[@]}]="$l"; done <<< "$3"
  pick_list "$1" "$2" "${o[@]}" || return 1
  [ "$PICKED" = "(empty)" ] && PICKED=""
  return 0
}
# Add or remove a word in a space separated list.
toggle_word() { # LIST WORD
  case " $1 " in *" $2 "*) local x=" $1 "; x=${x/" $2 "/ }; x=${x# }; echo "${x% }" ;; *) echo "${1:+$1 }$2" ;; esac
}
