# Recurring events: each occurrence is a normal event file sharing a "series" id,
# so an exception is simply an occurrence you edit or delete.
# parse_days "mon,wed" -> " 0 2 "
parse_days() {
  local x out=" " i
  for x in $(echo "$1" | tr 'A-Z,' 'a-z '); do
    case "$x" in mon*) i=0 ;; tue*) i=1 ;; wed*) i=2 ;; thu*) i=3 ;; fri*) i=4 ;; sat*) i=5 ;; sun*) i=6 ;; *) return 1 ;; esac
    out="$out$i "
  done
  echo "$out"
}
# occurrences START KIND DAYS UNTIL -> dates after START (at most 500)
occurrences() {
  local start="$1" kind="$2" until="$4" days d n=0 i=0 first
  days=$(parse_days "$3") || return 1
  [ "$days" = " " ] && days=" $(weekday "$start") "
  first=$(add_days "$start" "-$(weekday "$start")"); to_jd "$first"; local base=$JD
  d="$start"
  while [ $n -lt 500 ]; do
    i=$((i+1))
    if [ "$kind" = monthly ]; then
      d=$(shift_month "$start" $i); [[ "$d" > "$until" ]] && break
      [ "${d:8:2}" = "${start:8:2}" ] || continue # months without that day are skipped
    else
      d=$(add_days "$start" $i); [[ "$d" > "$until" ]] && break
      case "$kind" in
        weekly|biweekly) case "$days" in *" $(weekday "$d") "*) ;; *) continue ;; esac
          if [ "$kind" = biweekly ]; then to_jd "$d"; [ $(( (JD-base)/7%2 )) -eq 0 ] || continue; fi ;;
      esac
    fi
    echo "$d"; n=$((n+1))
  done
}
# make_series FILE KIND DAYS UNTIL
make_series() {
  local src="$1" id d p n=0 s t
  case "$2" in daily|weekly|biweekly|monthly) ;; *) return 0 ;; esac
  valid_date "$4" || { echo "Repeat needs a valid end date; only one event saved."; return 1; }
  parse_days "$3" >/dev/null || { echo "Invalid week days (use mon,tue,...)."; return 1; }
  id="$(date +%s)-$RANDOM"; s=$(field "$src" start); t=$(field "$src" title)
  add_field "$src" series "$id"
  while IFS= read -r d; do
    p=$(event_path "$d" "$s" "$t" "$(field "$src" category)"); cp "$src" "$p"; vault_strip "$p"; set_field "$p" date "$d"; set_field "$p" note ""; n=$((n+1))
  done < <(occurrences "$(field "$src" date)" "$2" "$3" "$4")
  echo "Series created: $((n+1)) events."
}
add_field() { V="$3" awk -v k="$2" '/^---$/{n++; if(n==2)print k": "ENVIRON["V"]} {print}' "$1" > "$1.tmp" && mv "$1.tmp" "$1"; }
# series_from FILE -> this occurrence and all following ones
series_from() {
  local id d f; id=$(field "$1" series); d=$(field "$1" date)
  ev_grep -lxF "series: $id" | while IFS= read -r f; do [[ "$(field "$f" date)" < "$d" ]] || echo "$f"; done
}
