# Read-only import of the calendars synchronised by GNOME Calendar (Evolution Data Server),
# for example Google calendars. tcal reads the local copy kept by GNOME: no login, no network.
# Imported events live in events/gcal/ (not committed to Git, each computer imports its own)
# and are refreshed at every start. Changes made to them in tcal are overwritten.
# Calendars added through GNOME Online Accounts (Google) are described in the cache folder.
GCAL_SOURCES="${GCAL_SOURCES:-$HOME/.config/evolution/sources $HOME/.cache/evolution/sources}"
GCAL_CACHE="${GCAL_CACHE:-$HOME/.cache/evolution/calendar}"
GCAL_LOCAL="${GCAL_LOCAL:-$HOME/.local/share/evolution/calendar}"
GCAL_PAST_DAYS="${GCAL_PAST_DAYS:-30}"
GCAL_FUTURE_DAYS="${GCAL_FUTURE_DAYS:-365}"

# gcal_find -> one line per calendar: id, display name, backend (separated by \037)
gcal_find() {
  local f id d seen=" "
  for d in $GCAL_SOURCES; do for f in "$d"/*.source; do
    [ -f "$f" ] || continue; id=${f##*/}; id=${id%.source}; seen="$seen$id "
    awk -v id="$id" '/^\[/{s=$0;next}
      s=="[Data Source]"&&/^DisplayName=/{n=substr($0,13)}
      s=="[Calendar]"{c=1}
      s=="[Calendar]"&&/^BackendName=/{b=substr($0,13)}
      END{if(c&&b!="contacts"&&b!="weather")printf "%s\037%s\037%s\n",id,n,b}' "$f"
  done; done
  # Google calendars of GNOME Online Accounts have no source file of their own: use the caches.
  for d in "$GCAL_CACHE"/*/; do
    d=${d%/}; id=${d##*/}; [ -f "$d/cache.db" ] || continue
    case "$seen" in *" $id "*) continue ;; esac
    printf '%s\037%s\037%s\n' "$id" "(unnamed)" cache
  done
}
# gcal_describe ID -> "N events, e.g. title; title; title" (helps to recognise unnamed calendars)
gcal_describe() {
  gcal_text "$1" 2>/dev/null | gcal_rows | awk -F'\037' '$11!="CANCELLED"{n++; if(c<3&&$2!=""&&!($2 in s)){s[$2]=1;t=t (c?"; ":"")substr($2,1,28);c++}} END{printf "%d events, e.g. %s", n, t}'
}
# gcal_text ID -> iCalendar text of that calendar
gcal_text() {
  local id="$1" dir="$1" db col
  [ "$id" = system-calendar ] && dir=system
  db="$GCAL_CACHE/$id/cache.db"
  if [ -f "$db" ]; then
    have sqlite3 || { echo "sqlite3 is needed to read the GNOME calendar cache (sudo apt install sqlite3)." >&2; return 1; }
    col=$(sqlite3 -readonly "$db" "PRAGMA table_info(ECacheObjects)" 2>/dev/null | awk -F'|' 'toupper($2) ~ /OBJ/{print $2;exit}')
    [ -n "$col" ] || { echo "Unknown cache format: $db" >&2; return 1; }
    sqlite3 -readonly "$db" "SELECT $col FROM ECacheObjects"
  elif [ -f "$GCAL_LOCAL/$dir/calendar.ics" ]; then cat "$GCAL_LOCAL/$dir/calendar.ics"
  else echo "No local copy found for calendar $id." >&2; return 1; fi
}
# One line per event: uid, title, start, start zone, end, end zone, rrule, exdates, recurrence id, location, status
gcal_rows() {
  tr -d '\r' | awk '/^[ \t]/{buf=buf substr($0,2);next} {if(NR>1)print buf; buf=$0} END{print buf}' | awk '
    function zone(h,  z){ if(match(h,/TZID=[^;:]+/)){z=substr(h,RSTART+5,RLENGTH-5);gsub(/"/,"",z);return z} return "" }
    /^BEGIN:VEVENT/{on=1;sub_=0;u=t=s=sz=e=ez=r=x=ri=l=st="";next}
    /^BEGIN:/{if(on)sub_=1}
    /^END:VALARM/{sub_=0;next}
    /^END:VEVENT/{OFS="\037";print u,t,s,sz,e,ez,r,x,ri,l,st;on=0;next}
    !on||sub_{next}
    { i=index($0,":"); h=substr($0,1,i-1); v=substr($0,i+1); k=h; sub(/;.*/,"",k)
      if(k=="UID")u=v
      else if(k=="SUMMARY"){gsub(/\\,/,",",v);gsub(/\\[nN]/," ",v);t=v}
      else if(k=="DTSTART"){s=v;sz=zone(h)} else if(k=="DTEND"){e=v;ez=zone(h)}
      else if(k=="RRULE")r=v
      else if(k=="EXDATE")x=x (x==""?"":",") v
      else if(k=="RECURRENCE-ID")ri=v
      else if(k=="LOCATION"){gsub(/\\,/,",",v);gsub(/\\[nN]/," ",v);l=v}
      else if(k=="STATUS")st=v }'
}
# gcal_when START START_ZONE END END_ZONE -> GD (date), GS and GE (times)
gcal_when() {
  local a b
  if [ ${#1} -eq 8 ]; then GD="${1:0:4}-${1:4:2}-${1:6:2}"; GS=00:00:00; GE=23:59:59; return 0; fi
  a=$(ics_local "$1" "$2"); GD=${a% *}; GS=${a#* }; GE=23:59:59
  if [ -n "$3" ]; then b=$(ics_local "$3" "$4"); [ "${b% *}" = "$GD" ] && GE=${b#* }; fi
  [[ "$GE" > "$GS" ]] || GE=23:59:59
}
# Used by gcal_expand through its variables (n, count, lim, exd, fin): counts and prints one occurrence.
gcal_hit() { # JD
  [ $1 -gt $lim ] && { fin=1; return 0; }
  [ $count -gt 0 ] && [ $n -ge $count ] && { fin=1; return 0; }
  n=$((n+1))
  [ $1 -ge $GWS ] || return 0
  from_jd $1
  case "$exd" in *",${D//-/},"*) return 0 ;; esac
  echo "$D"
}
# gcal_expand START RRULE EXDATES -> dates of the occurrences inside the window
gcal_expand() {
  local start="$1" rr="$2" ex="$3" kv x freq="" iv=1 until="" count=0 byday="" exd="," n=0 fin="" lim
  local J0 wd0 j i w d dl="" base guard=0 ym0 ym yy mm fj nj len dd ord wdn cur last OLDIFS="$IFS"
  IFS=';'; for kv in $rr; do
    case "$kv" in FREQ=*) freq=${kv#FREQ=} ;; INTERVAL=*) iv=${kv#INTERVAL=} ;; UNTIL=*) until=${kv#UNTIL=} ;; COUNT=*) count=${kv#COUNT=} ;; BYDAY=*) byday=${kv#BYDAY=} ;; esac
  done
  IFS=','; for x in $ex; do exd="$exd${x:0:8},"; done; IFS="$OLDIFS"
  [[ "$iv" =~ ^[0-9]+$ ]] && [ "$iv" -ge 1 ] || iv=1
  [[ "$count" =~ ^[0-9]+$ ]] || count=0
  to_jd "$start"; J0=$JD; wd0=$((J0%7)); lim=$GWE
  if [ -n "$until" ]; then to_jd "${until:0:4}-${until:4:2}-${until:6:2}"; [ $JD -lt $lim ] && lim=$JD; fi
  case "$freq" in
    DAILY) j=$J0; [ $count -eq 0 ] && [ $GWS -gt $J0 ] && j=$((J0+(GWS-J0)/iv*iv))
      while [ -z "$fin" ] && [ $((guard++)) -lt 4000 ]; do gcal_hit $j; j=$((j+iv)); done ;;
    WEEKLY)
      for x in ${byday//,/ }; do
        case "${x//[0-9+-]/}" in MO) dl="$dl 0" ;; TU) dl="$dl 1" ;; WE) dl="$dl 2" ;; TH) dl="$dl 3" ;; FR) dl="$dl 4" ;; SA) dl="$dl 5" ;; SU) dl="$dl 6" ;; esac
      done
      [ -n "$dl" ] || dl=" $wd0"; dl="$dl "
      base=$((J0-wd0)); i=0
      if [ $count -eq 0 ] && [ $GWS -gt $base ]; then i=$(( (GWS-base)/(7*iv)-1 )); [ $i -lt 0 ] && i=0; fi
      while [ -z "$fin" ] && [ $((guard++)) -lt 1500 ]; do
        w=$((base+7*iv*i)); i=$((i+1))
        for d in 0 1 2 3 4 5 6; do
          case "$dl" in *" $d "*) j=$((w+d)); [ $j -lt $J0 ] && continue; gcal_hit $j; [ -n "$fin" ] && break ;; esac
        done
      done ;;
    MONTHLY|YEARLY)
      ym0=$((10#${start:0:4}*12+10#${start:5:2}-1)); dd=$((10#${start:8:2})); ord=""; wdn=""
      x=${byday%%,*}
      if [ -n "$x" ]; then
        ord=${x//[A-Z]/}; ord=${ord#+}
        case "${x//[0-9+-]/}" in MO) wdn=0 ;; TU) wdn=1 ;; WE) wdn=2 ;; TH) wdn=3 ;; FR) wdn=4 ;; SA) wdn=5 ;; SU) wdn=6 ;; esac
      fi
      [ -n "$wdn" ] && [ -z "$ord" ] && ord=""; [ -z "$wdn" ] && ord=""
      i=0
      while [ -z "$fin" ] && [ $((guard++)) -lt 1500 ]; do
        cur=$i; i=$((i+1))
        if [ "$freq" = YEARLY ]; then ym=$((ym0+12*iv*cur)); else ym=$((ym0+iv*cur)); fi
        yy=$((ym/12)); mm=$((ym%12+1))
        printf -v d '%04d-%02d-01' $yy $mm; to_jd "$d"; fj=$JD
        [ $fj -gt $lim ] && break
        printf -v d '%04d-%02d-01' $(((ym+1)/12)) $(((ym+1)%12+1)); to_jd "$d"; nj=$JD; len=$((nj-fj))
        if [ -n "$ord" ]; then
          if [ ${ord#-} != "$ord" ]; then last=$((nj-1)); j=$((last-(last%7-wdn+7)%7-7*(${ord#-}-1)))
          else j=$((fj+(wdn-fj%7+7)%7+7*(ord-1))); [ $j -lt $nj ] || continue; fi
        else [ $dd -le $len ] || continue; j=$((fj+dd-1)); fi
        [ $j -lt $J0 ] && continue
        gcal_hit $j
      done ;;
    *) gcal_hit $J0 ;;
  esac
}
# gcal_want KEY DATE START END TITLE LOCATION: keep only events inside the window
gcal_want() {
  [[ "$2" < "$GWS_D" || "$2" > "$GWE_D" ]] && return 0
  printf '%s\037%s\037%s\037%s\037%s\037%s\n' "$1" "$2" "$3" "$4" "${5//$'\t'/ }" "$6" >> "$W/want"
}
# Every event imported from GNOME/Google calendars.
gcal_files() {
  if vault_on; then find "$DATA" -path "$DATA/*/events/gcal/*" -name '*.md' 2>/dev/null; else ls "$DATA"/events/gcal/*.md 2>/dev/null; fi
}
gcal_path() { # DATE START TITLE [CATEGORY]
  local dir="$DATA/events/gcal" base n=1 p
  vault_on && dir="$DATA/$(vault_cat_dir "${4:-inbox}")/events/gcal"
  mkdir -p "$dir"; base="$dir/$1_${2//:/}_$(slug "$3")"; p="$base.md"
  while [ -e "$p" ]; do n=$((n+1)); p="$base-$n.md"; done
  echo "$p"
}
# gcal_one ID CATEGORY: bring the events of one calendar up to date
gcal_one() {
  local id="$1" cat="$2" src="gcal:$1" uid title sv sz ev ez rr ex rid loc st od ovr=" " act a b c d e f p files=()
  W=$(mktemp -d); : > "$W/want"; : > "$W/exist"
  gcal_text "$id" | gcal_rows > "$W/rows" || { rm -rf "$W"; return 1; }
  while IFS=$'\037' read -r uid title sv sz ev ez rr ex rid loc st; do
    [ -n "$rid" ] && ovr="$ovr$uid@${rid:0:8} "
  done < "$W/rows"
  while IFS=$'\037' read -r uid title sv sz ev ez rr ex rid loc st; do
    [ -n "$sv" ] && [ "$st" != CANCELLED ] || continue
    title=${title:-"(no title)"}; gcal_when "$sv" "$sz" "$ev" "$ez"
    if [ -n "$rid" ]; then gcal_want "$src:$uid@${rid:0:8}" "$GD" "$GS" "$GE" "$title" "$loc"
    elif [ -n "$rr" ]; then
      while IFS= read -r od; do
        case "$ovr" in *" $uid@${od//-/} "*) continue ;; esac
        gcal_want "$src:$uid@${od//-/}" "$od" "$GS" "$GE" "$title" "$loc"
      done < <(gcal_expand "$GD" "$rr" "$ex")
    else gcal_want "$src:$uid" "$GD" "$GS" "$GE" "$title" "$loc"; fi
  done < "$W/rows"
  # events already imported from this calendar
  while IFS= read -r p; do [ -f "$p" ] && grep -qxF "src: $src" "$p" && files[${#files[@]}]="$p"; done < <(gcal_files)
  [ ${#files[@]} -gt 0 ] && awk '
    FNR==1{n=0} /^---$/{n++; if(n==2)printf "%s\037%s\037%s\037%s\037%s\037%s\037%s\n",u,FILENAME,d,s,e,t,l; if(n==2){u=d=s=e=t=l=""} next}
    n==1{v=$0;sub(/^[^:]*: */,"",v)
      if(/^uid:/)u=v; else if(/^date:/)d=v; else if(/^start:/)s=v; else if(/^end:/)e=v; else if(/^title:/)t=v; else if(/^location:/)l=v}' "${files[@]}" > "$W/exist"
  awk -F'\037' -v ws="$GWS_D" -v we="$GWE_D" '
    FILENAME==ARGV[1]{ex[$1]=$0; next}
    {seen[$1]=1
     if($1 in ex){split(ex[$1],a,"\037"); if(a[3]!=$2||a[4]!=$3||a[5]!=$4||a[6]!=$5||a[7]!=$6)printf "UPD\037%s\037%s\037%s\037%s\037%s\037%s\n",a[2],$2,$3,$4,$5,$6}
     else printf "NEW\037%s\037%s\037%s\037%s\037%s\037%s\n",$1,$2,$3,$4,$5,$6}
    END{for(k in ex){if(!(k in seen)){split(ex[k],a,"\037"); if(a[3]>=ws&&a[3]<=we)printf "DEL\037%s\n",a[2]}}}' "$W/exist" "$W/want" > "$W/acts"
  while IFS=$'\037' read -r act a b c d e f; do
    case "$act" in
      NEW) p=$(gcal_path "$b" "$c" "$e" "$cat")
           { printf -- '---\ntitle: %s\ndate: %s\nstart: %s\nend: %s\ncategory: %s\nremind: %s\nnote:\n' "$e" "$b" "$c" "$d" "$cat" "$REMIND_DEFAULT"
             [ -n "$f" ] && printf 'location: %s\n' "$f"
             printf 'uid: %s\nsrc: %s\n---\n' "$a" "$src"; } > "$p"; GNEW=$((GNEW+1)) ;;
      UPD) set_field "$a" title "$e"; set_field "$a" date "$b"; set_field "$a" start "$c"; set_field "$a" end "$d"; form_set "$a" location "$f"
           p=$(gcal_path "$b" "$c" "$e" "$cat"); case "${a##*/}" in "${b}_${c//:/}_"*) ;; *) mv "$a" "$p" ;; esac; GUPD=$((GUPD+1)) ;;
      DEL) trash_put "$a"; GDEL=$((GDEL+1)) ;;
    esac
  done < "$W/acts"
  rm -rf "$W"
}
# gcal_sync [force]: import every selected calendar (GCAL_MAP="id=category;id=category")
gcal_sync() {
  local stamp="$DATA/.state/gcal.stamp" newer entry id cat OLDIFS="$IFS"
  if [ -z "${GCAL_MAP:-}" ]; then [ "${1:-}" = force ] && echo "No calendars selected. Run: tcal gcal setup"; return 0; fi
  if [ "${1:-}" != force ] && [ -f "$stamp" ]; then
    newer=$(find "$GCAL_CACHE" "$GCAL_LOCAL" -type f \( -name 'cache.db*' -o -name calendar.ics \) -newer "$stamp" 2>/dev/null | head -n1)
    [ -n "$newer" ] || return 0
  fi
  to_jd "$(today)"; GWS=$((JD-GCAL_PAST_DAYS)); GWE=$((JD+GCAL_FUTURE_DAYS)); from_jd $GWS; GWS_D=$D; from_jd $GWE; GWE_D=$D
  GNEW=0; GUPD=0; GDEL=0
  vault_on || mkdir -p "$DATA/events/gcal"; mkdir -p "$DATA/.state"
  IFS=';'; set -f; local list=($GCAL_MAP); set +f; IFS="$OLDIFS"
  for entry in "${list[@]}"; do
    id=${entry%%=*}; cat=${entry#*=}
    cat_exists "$cat" || { echo "Unknown category '$cat' for calendar $id."; continue; }
    gcal_one "$id" "$cat" || echo "Calendar $id could not be read."
  done
  : > "$stamp"
  [ "${1:-}" = force ] && echo "Calendars: $GNEW new, $GUPD updated, $GDEL removed (window: $GWS_D to $GWE_D)."
  return 0
}
gcal_status() {
  local id name be n entry cat found=0
  echo "Calendar sources: $GCAL_SOURCES"
  have sqlite3 || echo "WARNING: sqlite3 is not installed (sudo apt install sqlite3)."
  while IFS=$'\037' read -r id name be; do
    found=1; cat="-"; for entry in $(echo "${GCAL_MAP:-}" | tr ';' ' '); do [ "${entry%%=*}" = "$id" ] && cat=${entry#*=}; done
    printf '%-14s -> %-12s %s %s\n   id %s\n' "${name:0:14}" "$cat" "$be" "$(gcal_describe "$id")" "$id"
  done < <(gcal_find)
  [ $found = 1 ] || echo "No calendars found. Open GNOME Calendar and check that the accounts are synchronised."
}
gcal_setup() {
  local id name be cats c d map="" n=0
  cats=$(cut -d'|' -f1 "$DATA/categories")
  while IFS=$'\037' read -r id name be <&3; do
    d=$(gcal_describe "$id"); case "$d" in 0\ events*) continue ;; esac
    n=$((n+1))
    if pick_used "Calendar $name ${id:0:8}: $d. Category? (empty = skip)" "" "$cats"; then
      [ -n "$PICKED" ] || continue
      cat_exists "$PICKED" || { echo "$PICKED|36" >> "$DATA/categories"; theme_categories; }
      map="${map:+$map;}$id=$PICKED"
    fi
  done 3< <(gcal_find) # the menus read the keyboard, so the list comes on another descriptor
  [ $n -gt 0 ] || { echo "No calendars found. Open GNOME Calendar and check that the accounts are synchronised."; return 1; }
  set_conf GCAL_MAP "$map"; rm -f "$DATA/.state/gcal.stamp"
  echo "Selected: ${map:-none}"; gcal_sync force
}
gcal_cmd() {
  case "${1:-status}" in
    setup) gcal_setup ;; sync) gcal_sync force ;; status) gcal_status ;;
    *) echo "Usage: tcal gcal [setup|sync|status]" ;;
  esac
}
gcal_now() { gcal_sync force; }
