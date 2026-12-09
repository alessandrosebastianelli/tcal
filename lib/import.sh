# Import .ics files, people and tags pages, self update.
# ics_local VALUE TZID -> "YYYY-MM-DD HH:MM:SS" in local time
ics_local() {
  local v="$1" z="$2" d t e
  d="${v:0:4}-${v:4:2}-${v:6:2}"; t="${v:9:2}:${v:11:2}:${v:13:2}"
  case "$v" in *Z) z=UTC ;; esac
  [ -n "$z" ] || { echo "$d $t"; return; }
  if date -d @0 >/dev/null 2>&1; then
    e=$(date -d "TZ=\"$z\" $d $t" +%s 2>/dev/null) && date -d "@$e" '+%Y-%m-%d %H:%M:%S' && return
  else
    e=$(TZ="$z" date -j -f '%Y-%m-%d %H:%M:%S' "$d $t" +%s 2>/dev/null) && date -r "$e" '+%Y-%m-%d %H:%M:%S' && return
  fi
  echo "$d $t"
}
import_ics() { # [FILE] [CATEGORY]
  local file="${1:-}" cat="${2:-}" uid title sv sz ev ez rr a b d s e p n=0 skip=0 rec=0
  [ -n "$file" ] || ask file "Path of the .ics file"
  file="${file/#\~/$HOME}"; [ -f "$file" ] || { echo "File not found."; return 1; }
  [ -n "$cat" ] || ask cat "Category for imported events" work
  cat_exists "$cat" || { echo "Unknown category."; return 1; }
  # one line per event: uid, title, start, start zone, end, end zone, rrule (separated by \037)
  while IFS=$'\037' read -r uid title sv sz ev ez rr; do
    [ -n "$sv" ] || continue
    [ -n "$uid" ] && grep -qxF "uid: $uid" "$DATA"/events/*/*.md 2>/dev/null && { skip=$((skip+1)); continue; }
    if [ ${#sv} -eq 8 ]; then d="${sv:0:4}-${sv:4:2}-${sv:6:2}"; s=00:00:00; e=23:59:59
    else
      a=$(ics_local "$sv" "$sz"); d=${a% *}; s=${a#* }
      if [ -n "$ev" ]; then b=$(ics_local "$ev" "$ez"); e=${b#* }; [ "${b% *}" = "$d" ] || e=23:59:59; else e=23:59:59; fi
    fi
    valid_date "$d" || continue
    [[ "$e" > "$s" ]] || e=23:59:59
    [ -n "$rr" ] && rec=$((rec+1))
    p=$(event_path "$d" "$s" "${title:-Imported event}")
    printf -- '---\ntitle: %s\ndate: %s\nstart: %s\nend: %s\ncategory: %s\nremind: %s\nnote:\nuid: %s\n---\n' "${title:-Imported event}" "$d" "$s" "$e" "$cat" "$REMIND_DEFAULT" "$uid" > "$p"
    n=$((n+1))
  done < <(tr -d '\r' < "$file" | awk '/^[ \t]/{buf=buf substr($0,2);next} {if(NR>1)print buf; buf=$0} END{print buf}' | awk '
    function zone(h){ if(match(h,/TZID=[^;:]+/)){z=substr(h,RSTART+5,RLENGTH-5);gsub(/"/,"",z);return z} return "" }
    /^BEGIN:VEVENT/{on=1;u=t=s=sz=e=ez=r="";next}
    /^BEGIN:/{if(on)sub_=1} /^END:VALARM/{sub_=0;next}
    /^END:VEVENT/{OFS="\037";print u,t,s,sz,e,ez,r;on=0;next}
    !on||sub_{next}
    { i=index($0,":"); h=substr($0,1,i-1); v=substr($0,i+1); k=h; sub(/;.*/,"",k)
      if(k=="UID")u=v; else if(k=="SUMMARY"){gsub(/\\,/,",",v);gsub(/\;/,";",v);gsub(/\\[nN]/," ",v);t=v}
      else if(k=="DTSTART"){s=v;sz=zone(h)} else if(k=="DTEND"){e=v;ez=zone(h)} else if(k=="RRULE")r=v }')
  echo "Imported $n events, skipped $skip duplicates."
  [ $rec -gt 0 ] && echo "NOTE: $rec recurring events: only their first occurrence was imported."
  return 0
}
# --- People (@name) and tags (#tag) found in unencrypted notes ------------
marks_page() { # SYMBOL [NAME]
  local sym="$1" name="${2:-}" files
  if [ -z "$name" ]; then
    note_roots; find "${NROOTS[@]}" "$DATA/events" -name '*.md' -exec cat {} + 2>/dev/null | tr ' (,\t' '\n\n\n\n' | grep -E "^$sym[A-Za-z][A-Za-z0-9_-]*" | sed -E "s/^($sym[A-Za-z0-9_-]+).*/\1/" | sort | uniq -c | sort -rn
    [ -t 0 ] || return 0
    ask name "Name to open (without $sym, empty to go back)" ""
    [ -n "$name" ] || return 0
  fi
  name=$(printf '%s' "${name#$sym}" | tr -cd 'A-Za-z0-9_-')
  note_roots; grep -rnE --include='*.md' "(^|[ (,])$sym$name($|[^A-Za-z0-9_-])" "${NROOTS[@]}" "$DATA/events" | sed "s|^$DATA/||" || echo "Nothing found."
}
people_menu() { marks_page @ "${1:-}"; }
tags_menu() { marks_page '#' "${1:-}"; }
self_update() {
  git -C "$TCAL_HOME" rev-parse --git-dir >/dev/null 2>&1 || { echo "tcal was not installed with git clone."; return 1; }
  git -C "$TCAL_HOME" pull --ff-only && echo "Version $(cat "$TCAL_HOME/VERSION"). Restart tcal to use it."
}
