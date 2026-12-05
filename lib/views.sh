# Year, month, week and day views.
# Cache "date color" pairs once per view to keep rendering fast.
load_marks() {
  local f; local a=()
  while IFS= read -r f; do a[${#a[@]}]="$f"; done < <(event_files "${1:-}")
  MARKS=" "; [ ${#a[@]} -gt 0 ] || return 0
  MARKS=" $(awk -F': *' 'FNR==NR{split($0,c,"|");col[c[1]]=c[2];next} FNR==1{d=""} /^date:/{d=$2} /^category:/&&d!=""{if(!(d in s)){s[d]=1;printf "%s=%s ",d,($2 in col?col[$2]:"38;5;252")} d=""}' "$CATS" "${a[@]}")"
}
# month_grid DATE SELECTED -> lines of fixed visible width (28)
month_grid() {
  local first="${1:0:7}-01" len off i d col=0 line="" style m r title
  len=$(month_len "$first"); off=$(weekday "$first"); m=$((10#${1:5:2}-1))
  title="${MONTHS[$m]} ${1:0:4}"
  printf '\033[%sm%-28s\033[0m\n' "$C_TITLE" "$title"
  printf ' \033[%smMo  Tu  We  Th  Fr\033[0m  \033[%smSa  Su\033[0m \n' "$C_HEAD" "$C_WEEKEND"
  for ((i=0;i<off;i++)); do line="$line    "; col=$((col+1)); done
  local now; now=$(today)
  for ((i=1;i<=len;i++)); do
    printf -v d '%s-%02d' "${1:0:7}" $i
    style=0; r=" "; [ $col -ge 5 ] && style="$C_WEEKEND"
    case "$MARKS" in *" $d="*) style=${MARKS#*" $d="}; style="1;${style%% *}"; r="*" ;; esac
    [ "$d" = "$now" ] && style="$C_TODAY"
    [ "$d" = "${2:-}" ] && style="$style;7"
    printf -v line '%s \033[%sm%2d\033[0m%s' "$line" "$style" $i "$r"
    col=$((col+1))
    if [ $col -eq 7 ]; then echo "$line"; line=""; col=0; fi
  done
  if [ $col -gt 0 ]; then for ((;col<7;col++)); do line="$line    "; done; echo "$line"; fi
}
legend() { awk -F'|' '{printf "\033[%sm%s\033[0m  ",$2,$1} END{print ""}' "$CATS"; }
view_month() { load_marks "${1:0:7}"; month_grid "$1" "$1"; echo; legend; echo; echo "Events on $1:"; event_list "$1"; }
view_year() {
  load_marks "${1:0:4}"
  local m i a b c per=3
  [ "$(tput cols 2>/dev/null || echo 100)" -lt 92 ] && per=2
  for ((m=1;m<=12;m+=per)); do
    local files=()
    for ((i=0;i<per;i++)); do
      month_grid "$(printf '%s-%02d-01' "${1:0:4}" $((m+i)))" "$1" > "$DATA/.state/m$i"
      while [ "$(wc -l < "$DATA/.state/m$i")" -lt 8 ]; do printf '%28s\n' "" >> "$DATA/.state/m$i"; done
      files[$i]="$DATA/.state/m$i"
    done
    paste -d'|' "${files[@]}" | sed 's/|/   /g'
  done
  legend
}
week_rows() {
  local start i d; start=$(add_days "$1" "-$(weekday "$1")")
  for ((i=0;i<7;i++)); do
    d=$(add_days "$start" $i)
    if [ "$d" = "$1" ]; then printf '\033[7m%s %s\033[0m\n' "${DAYS[$i]}" "$d"; else printf '\033[38;5;80m%s %s\033[0m\n' "${DAYS[$i]}" "$d"; fi
    event_list "$d" | sed 's/^[0-9-]\{10\}/ /;s/^No events\./  -/'
  done
}
# Column width of the week view (global so that mouse clicks can use it).
week_width() { local c; c=$(tput cols 2>/dev/null || echo 100); WEEK_W=$(( (c-6)/7 )); [ $WEEK_W -gt 24 ] && WEEK_W=24; return 0; }
# cell COLOR TEXT: fixed width, clipped.
cell() { local s="${2:0:$WEEK_W}" p; printf -v p '%*s' $((WEEK_W-${#s})) ''; printf '\033[%sm%s\033[0m%s' "$1" "$s" "$p"; }
view_week() {
  local start i d f r max=6 now style c t
  start=$(add_days "$1" "-$(weekday "$1")")
  printf '\033[%smWeek of %s\033[0m\n\n' "$C_TITLE" "$start"
  week_width
  if [ $WEEK_W -lt 10 ]; then week_rows "$1"; return; fi
  now=$(today)
  local TXT=() COL=() N=()
  # Each column is stored in TXT/COL at index row*7+day.
  for ((i=0;i<7;i++)); do
    d=$(add_days "$start" $i); r=0
    style="$C_HEAD"; [ $i -ge 5 ] && style="$C_WEEKEND"; [ "$d" = "$now" ] && style="$C_TODAY"; [ "$d" = "$1" ] && style="$style;7"
    TXT[$i]="${DAYS[$i]:0:3} ${d:8:2}/${d:5:2}"; COL[$i]="$style"
    while IFS= read -r f; do
      c=$(cat_color "$(field "$f" category)"); t=$(field "$f" title)
      r=$((r+1)); TXT[$((r*7+i))]="$(field "$f" start | cut -c1-5)-$(field "$f" end | cut -c1-5)"; COL[$((r*7+i))]="1;$c"
      r=$((r+1)); TXT[$((r*7+i))]="${t:0:$WEEK_W}"; COL[$((r*7+i))]="$c"
      if [ ${#t} -gt $WEEK_W ]; then r=$((r+1)); TXT[$((r*7+i))]="${t:$WEEK_W:$WEEK_W}"; COL[$((r*7+i))]="$c"; fi
      r=$((r+1))
    done < <(event_files "$d")
    [ $r -gt $max ] && max=$r
  done
  for ((r=0;r<=max;r++)); do
    for ((i=0;i<7;i++)); do
      cell "${COL[$((r*7+i))]:-0}" "${TXT[$((r*7+i))]:-}"
      [ $i -lt 6 ] && printf '\033[38;5;60m|\033[0m'
    done
    echo
    if [ $r = 0 ]; then for ((i=0;i<7;i++)); do t=$(printf '%*s' $WEEK_W ''); printf '\033[38;5;60m%s%s\033[0m' "${t// /-}" "$([ $i -lt 6 ] && echo +)"; done; echo; fi
  done
  echo; legend
}
view_day() { printf '\033[1;38;5;111m%s %s\033[0m\n\n' "${DAYS[$(weekday "$1")]}" "$1"; event_list "$1"; printf '\n\033[38;5;80m'; free_slots "$1"; printf '\033[0m'; }
