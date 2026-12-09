# Statistics: footer summary and a paged statistics screen.
# One line per event: date|start|end|category
events_table() {
  local f; local a=()
  while IFS= read -r f; do a[${#a[@]}]="$f"; done < <(event_files)
  [ ${#a[@]} -gt 0 ] || return 0
  awk 'function out(){if(d!="")print d"|"s"|"e"|"c}
    FNR==1{out();d=s=e=c="";n=0} /^---$/{n++;next} n==1{v=$0;sub(/^[^:]*: */,"",v)
    if(/^date:/)d=v; else if(/^start:/)s=v; else if(/^end:/)e=v; else if(/^category:/)c=v} END{out()}' "${a[@]}"
}
count_files() { find "$1" -type f \( -name "$2" -o -name "$2.gpg" \) 2>/dev/null | wc -l | tr -d ' '; }
count_tasks() { nfind -type f -name '*.md' -exec grep -h "^- \[$1\] ." {} + 2>/dev/null | sort -u | wc -l | tr -d ' '; }
count_notes() { nfind -type f \( -name "*_*.md" -o -name "*_*.md.gpg" \) | wc -l | tr -d ' '; }
stats_line() {
  printf '\033[38;5;103mevents \033[38;5;111m%s\033[38;5;103m | today \033[38;5;215m%s\033[38;5;103m | notes \033[38;5;114m%s\033[38;5;103m | open tasks \033[38;5;211m%s\033[0m\n' \
    "$(count_files "$DATA/events" '*.md')" "$(event_files "$(today)" | wc -l | tr -d ' ')" "$(count_notes)" "$(count_tasks ' ')"
}
bar() { # LABEL VALUE MAX COLOR
  local n=0 s=""
  [ "$3" -gt 0 ] && n=$(( $2*40/$3 )); [ "$2" -gt 0 ] && [ $n -eq 0 ] && n=1
  [ $n -gt 0 ] && { printf -v s '%*s' $n ''; s=${s// /▇}; }
  printf '  %-14s \033[%sm%s\033[0m %s\n' "$1" "$4" "$s" "$2"
}
# bars: reads "label|value|color" lines and scales to the largest value.
bars() {
  local l v c max=0; local L=() V=() C=() n=0 i
  while IFS='|' read -r l v c; do L[$n]="$l"; V[$n]=$v; C[$n]="$c"; [ "$v" -gt $max ] && max=$v; n=$((n+1)); done
  [ $n -gt 0 ] || { echo "  No data."; return; }
  for ((i=0;i<n;i++)); do bar "${L[$i]}" "${V[$i]}" $max "${C[$i]}"; done
}
title() { printf '\n\033[%sm%s\033[0m\n' "$C_TITLE" "$1"; }
last_months() { local i f; f="$(today)"; f="${f:0:7}-01"; for ((i=11;i>=0;i--)); do f2=$(shift_month "$f" -$i); echo "${f2:0:7}"; done; }
stats_overview() {
  title "Overview"
  stats_line
  events_table | awk -F'|' -v t="$(today)" '{n++; days[$1]=1; split($2,a,":");split($3,b,":"); h+=(b[1]*3600+b[2]*60+b[3]-a[1]*3600-a[2]*60-a[3])/3600; if($1>=t)u++}
    END{k=0;for(d in days)k++; printf "\n  Days with events: %d\n  Scheduled hours:  %.1f\n  Upcoming events:  %d\n  Hours per busy day: %.1f\n",k,h,u,(k?h/k:0)}'
  printf '  Recordings:       %s\n  Completed tasks:  %s\n' "$(find "$DATA/audio" -type f -name '*.ogg*' | wc -l | tr -d ' ')" "$(count_tasks x)"
}
stats_categories() {
  local t name col; t=$(events_table)
  title "Events per category"
  while IFS='|' read -r name col; do echo "$name|$(printf '%s\n' "$t" | awk -F'|' -v c="$name" '$4==c{n++} END{print n+0}')|$col"; done < "$CATS" | bars
  title "Hours per category (rounded)"
  while IFS='|' read -r name col; do echo "$name|$(printf '%s\n' "$t" | awk -F'|' -v c="$name" '$4==c{split($2,a,":");split($3,b,":");h+=(b[1]*60+b[2]-a[1]*60-a[2])/60} END{printf "%.0f",h}')|$col"; done < "$CATS" | bars
  title "Notes per category"
  { cut -d'|' -f1 "$CATS"; echo quick; } | while IFS= read -r name; do echo "$name|$(nfind -type f -ipath "*/$name/*" | wc -l | tr -d ' ')|38;5;80"; done | bars
}
stats_timeline() {
  local t m; t=$(events_table)
  title "Days with events, last 12 months"
  for m in $(last_months); do echo "$m|$(printf '%s\n' "$t" | awk -F'|' -v m="$m" 'index($1,m)==1&&!s[$1]++{n++} END{print n+0}')|38;5;111"; done | bars
}
stats_activity() {
  local m
  title "Notes per month"
  for m in $(last_months); do echo "$m|$(nfind -type f -name "$m-*" | wc -l | tr -d ' ')|38;5;114"; done | bars
}
stats_weekdays() {
  local t i; t=$(events_table)
  title "Events per weekday"
  local c=(0 0 0 0 0 0 0) d
  for d in $(printf '%s\n' "$t" | cut -d'|' -f1); do i=$(weekday "$d"); c[$i]=$((c[i]+1)); done
  for i in 0 1 2 3 4 5 6; do echo "${DAYS[$i]}|${c[$i]}|38;5;215"; done | bars
  title "Tasks"
  printf 'open|%s|38;5;211\ndone|%s|38;5;114\n' "$(count_tasks ' ')" "$(count_tasks x)" | bars
}
STAT_PAGES=(overview categories timeline activity weekdays)
stats_menu() {
  local p=0 k out n=${#STAT_PAGES[@]}
  [ -t 0 ] || { for k in "${STAT_PAGES[@]}"; do "stats_$k"; done; return; }
  while :; do
    out=$("stats_${STAT_PAGES[$p]}")
    clear; printf '\033[1;38;5;111m tcal \033[38;5;103m| statistics %d/%d\033[0m\n%s\n\n' $((p+1)) $n "$out"
    printf '\033[38;5;103m[n]ext  [p]revious  [1-%d] page  [q/Esc] back\033[0m' $n
    IFS= read -r -s -n1 k || return
    case "$k" in n|l|'') p=$(((p+1)%n)) ;; p|h) p=$(((p+n-1)%n)) ;; [1-5]) p=$((k-1)) ;; q|$'\033') return ;; esac
  done
}
