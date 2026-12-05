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
view_week() {
  local start i d; start=$(add_days "$1" "-$(weekday "$1")")
  printf '\033[1;38;5;111mWeek of %s\033[0m\n\n' "$start"
  for ((i=0;i<7;i++)); do
    d=$(add_days "$start" $i)
    if [ "$d" = "$1" ]; then printf '\033[7m%s %s\033[0m\n' "${DAYS[$i]}" "$d"; else printf '\033[38;5;80m%s %s\033[0m\n' "${DAYS[$i]}" "$d"; fi
    event_list "$d" | sed 's/^[0-9-]\{10\}/ /;s/^No events\./  -/'
  done
}
view_day() { printf '\033[1;38;5;111m%s %s\033[0m\n\n' "${DAYS[$(weekday "$1")]}" "$1"; event_list "$1"; printf '\n\033[38;5;80m'; free_slots "$1"; printf '\033[0m'; }
