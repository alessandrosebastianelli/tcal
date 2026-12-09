# Year, month, week and day views.
# Cache "date color" pairs once per view to keep rendering fast.
load_marks() {
  local f; local a=()
  while IFS= read -r f; do a[${#a[@]}]="$f"; done < <(view_files "${1:-}")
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
# Calendar legend. Click a name to hide or show that calendar; right click shows only that one.
legend() {
  awk -F'|' -v h="${HIDE_CATS:-}" 'BEGIN{n=split(h,x,"|");for(i=1;i<=n;i++)H[x[i]]=1}
    {if($1 in H)printf "\033[2;9m%s\033[0m  ",$1; else printf "\033[%sm%s\033[0m  ",$2,$1} END{print ""}' "$CATS"
}
# legend_at COLUMN LINE: name of the calendar under the click, if LINE is the legend.
legend_at() {
  local line="${2%"${2##*[![:space:]]}"}" name w x=1 plain="" n
  [ -n "$line" ] || return 0
  while IFS='|' read -r name n; do [ -n "$name" ] || continue; plain="$plain$name  "; done < "$CATS"
  plain="${plain%"${plain##*[![:space:]]}"}"
  [ "$line" = "$plain" ] || return 0
  while IFS='|' read -r name n; do
    [ -n "$name" ] || continue
    w=${#name}; [ $1 -ge $x ] && [ $1 -lt $((x+w)) ] && { printf '%s' "$name"; return 0; }
    x=$((x+w+2))
  done < "$CATS"
}
hidden_has() { case "|${HIDE_CATS:-}|" in *"|$1|"*) return 0 ;; esac; return 1; }
legend_toggle() { # NAME
  local new="" c
  if hidden_has "$1"; then
    local IFS='|'; for c in $HIDE_CATS; do [ "$c" = "$1" ] || new="${new:+$new|}$c"; done
  else new="${HIDE_CATS:+$HIDE_CATS|}$1"; fi
  set_conf HIDE_CATS "$new"
}
legend_solo() { # NAME: show only this calendar; again to show all
  local new="" c n only=1
  while IFS='|' read -r c n; do [ -n "$c" ] && [ "$c" != "$1" ] && ! hidden_has "$c" && only=0; done < "$CATS"
  if [ $only = 1 ] && ! hidden_has "$1"; then set_conf HIDE_CATS ""; return; fi
  while IFS='|' read -r c n; do [ -n "$c" ] && [ "$c" != "$1" ] && new="${new:+$new|}$c"; done < "$CATS"
  set_conf HIDE_CATS "$new"
}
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
