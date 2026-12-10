# Time grid for the day and week views: hour column and colored event blocks.
# Set SLOT=30 or SLOT=60 (minutes per row) in the config to force the row size.
# start|end|category|title of every event of one day, ordered by start
day_events() {
  local f; local a=()
  while IFS= read -r f; do a[${#a[@]}]="$f"; done < <(view_files "$1")
  [ ${#a[@]} -gt 0 ] || return 0
  awk 'function out(){if(s!="")print s"|"e"|"c"|"t}
    FNR==1{out();s=e=c=t="";n=0} /^---$/{n++;next} n==1{v=$0;sub(/^[^:]*: */,"",v)
    if(/^title:/)t=v; else if(/^start:/)s=v; else if(/^end:/)e=v; else if(/^category:/)c=v} END{out()}' "${a[@]}"
}
mins() { echo $((10#${1:0:2}*60+10#${1:3:2})); }
grid_dates() { # VIEW DATE -> GD array
  GD=("$2"); [ "$1" = week ] || return 0
  local s i; s=$(add_days "$2" "-$(weekday "$2")"); for ((i=0;i<7;i++)); do GD[$i]=$(add_days "$s" $i); done
}
# Hour range (LO, HI in minutes), row size and column width for the dates in GD.
grid_setup() {
  local d s e c t a b cols lines
  LO=480; HI=1140
  for d in "${GD[@]}"; do
    while IFS='|' read -r s e c t; do
      [ -n "$s" ] || continue
      a=$(($(mins "$s")/60*60)); b=$((($(mins "$e")+59)/60*60))
      [ $a -lt $LO ] && LO=$a; [ $b -gt $HI ] && HI=$b
    done < <(day_events "$d")
  done
  lines=$(tput lines 2>/dev/null || echo 40); cols=$(tput cols 2>/dev/null || echo 100)
  case "${SLOT:-}" in 30|60) STEP=$SLOT ;; *) if [ $((lines-14)) -ge $(((HI-LO)/30)) ]; then STEP=30; else STEP=60; fi ;; esac
  if [ ${#GD[@]} -eq 7 ]; then COLW=$(( (cols-13)/7 )); [ $COLW -gt 24 ] && COLW=24
  else COLW=$((cols-8)); [ $COLW -gt 72 ] && COLW=72; fi
  return 0
}
fit() { local s="${2:0:$1}" p; printf -v p '%*s' $(($1-${#s})) ''; FIT="$s$p"; } # result in FIT
# Fill CELLS[row*ndays+day] with the colored content of one day column.
grid_column() { # DAY_INDEX DATE ROWS
  local i=$1 s e c t n=0 l r k w tw lanes=1 line found color first last
  local S=() E=() T=() C=() L=() END=()
  while IFS='|' read -r s e c t; do
    [ -n "$s" ] || continue
    first=$(( ($(mins "$s")-LO)/STEP )); last=$(( ($(mins "$e")-LO+STEP-1)/STEP ))
    [ $last -le $first ] && last=$((first+1))
    # first free lane
    l=0; while [ -n "${END[$l]:-}" ] && [ ${END[$l]} -gt $first ]; do l=$((l+1)); done
    END[$l]=$last; [ $((l+1)) -gt $lanes ] && lanes=$((l+1))
    color=$(cat_color "$c")
    S[$n]=$first; E[$n]=$last; [ -n "${SEL_KEY:-}" ] && [ "$2|$s|$t" = "$SEL_KEY" ] && t="» $t"
    T[$n]="$t"; L[$n]=$l
    C[$n]="1;38;5;234;48;5;${color##*;}"; n=$((n+1))
  done < <(day_events "$2")
  for ((r=0;r<$3;r++)); do
    line=""
    for ((l=0;l<lanes;l++)); do
      w=$((COLW/lanes)); [ $l -eq $((lanes-1)) ] && w=$((COLW-w*l))
      found=""
      for ((k=0;k<n;k++)); do
        [ ${L[$k]} -eq $l ] && [ ${S[$k]} -le $r ] && [ ${E[$k]} -gt $r ] && { found=$k; break; }
      done
      if [ -z "$found" ]; then
        if [ $(( (LO+r*STEP)%60 )) -eq 0 ]; then fit $w ""; else fit $w ""; fi
        line="$line$FIT"
      else
        # Text only (no times: the height of the block already shows them); long titles wrap.
        tw=$((w-1)); [ $tw -lt 0 ] && tw=0
        fit $w " ${T[$found]:$(( (r-S[found])*tw )):$tw}"
        # Border: a dark line on the top edge of the first row of every block (SGR 53, overline),
        # so that blocks that touch each other stay distinguishable and no colour is left
        # under the line. Overlapping blocks are separated by a one column gap.
        k="${C[$found]}"; [ $((r-S[found])) -eq 0 ] && k="$k;53"
        if [ $lanes -gt 1 ] && [ $l -lt $((lanes-1)) ]; then line="$line"$'\033['"${k}m${FIT:0:$((w-1))}"$'\033[0m '
        else line="$line"$'\033['"${k}m$FIT"$'\033[0m'; fi
      fi
    done
    CELLS[$((r*${#GD[@]}+i))]="$line"
  done
}
time_grid() { # SELECTED_DATE (GD and grid_setup already done)
  local n=${#GD[@]} i r m rows d style label now nowm dash plus="" head="      "
  rows=$(( (HI-LO)/STEP )); now=$(today); nowm=$(mins "$(date +%H:%M)")
  local CELLS=()
  printf -v dash '%*s' $COLW ''; dash=${dash// /─}
  for ((i=0;i<n;i++)); do
    d=${GD[$i]}; style="$C_HEAD"; [ "$(weekday "$d")" -ge 5 ] && style="$C_WEEKEND"
    [ "$d" = "$now" ] && style="$C_TODAY"; [ $n -gt 1 ] && [ "$d" = "$1" ] && style="$style;7"
    label="${DAYS[$(weekday "$d")]:0:3} ${d:8:2}/${d:5:2}"; fit $COLW " $label"
    head="$head"$'\033[38;5;60m│\033['"${style}m$FIT"$'\033[0m'
    plus="${plus}┼${dash}"
    grid_column $i "$d" $rows
  done
  printf '%s\n\033[38;5;60m──────%s\033[0m\n' "$head" "$plus"
  for ((r=0;r<rows;r++)); do
    m=$((LO+r*STEP))
    if [ $((m%60)) -eq 0 ]; then printf -v label '%02d:00 ' $((m/60)); else label="      "; fi
    style="38;5;103"
    if [ $nowm -ge $m ] && [ $nowm -lt $((m+STEP)) ]; then style="$C_TODAY"; printf -v label '%02d:%02d ' $((nowm/60)) $((nowm%60)); fi
    printf '\033[%sm%s\033[0m' "$style" "$label"
    for ((i=0;i<n;i++)); do printf '\033[38;5;60m│\033[0m%s' "${CELLS[$((r*n+i))]}"; done
    echo
  done
}
view_week() {
  grid_dates week "$1"; grid_setup
  printf '\033[%smWeek of %s\033[0m\n\n' "$C_TITLE" "${GD[0]}"
  if [ $COLW -lt 9 ]; then week_rows "$1"; return; fi
  time_grid "$1"; legend
}
view_day() {
  grid_dates day "$1"; grid_setup
  printf '\033[%sm%s %s\033[0m\n\n' "$C_TITLE" "${DAYS[$(weekday "$1")]}" "$1"
  time_grid "$1"; legend
}
# Click inside the grid: header selects a day; a block opens it; a free slot of the
# selected day creates an event there.
grid_click() { # X Y
  local x=$1 y=$2 i r d a s e c t
  grid_dates "$view" "$CUR"; grid_setup
  [ $COLW -ge 9 ] && [ $x -gt 7 ] && [ $y -ge 5 ] || return 0
  i=$(( (x-8)/(COLW+1) )); [ $i -lt ${#GD[@]} ] || return 0
  d=${GD[$i]}
  if [ $y -eq 5 ]; then if [ "$d" = "$CUR" ]; then view=day; else CUR="$d"; fi; return 0; fi
  r=$((y-7)); [ $r -ge 0 ] && [ $r -lt $(( (HI-LO)/STEP )) ] || return 0
  a=$((LO+r*STEP))
  # Same lane layout as grid_column, to know which of two overlapping blocks was hit.
  local first last l lanes=1 hit="" hl=() ht=() END=() w off
  while IFS='|' read -r s e c t; do
    [ -n "$s" ] || continue
    first=$(( ($(mins "$s")-LO)/STEP )); last=$(( ($(mins "$e")-LO+STEP-1)/STEP ))
    [ $last -le $first ] && last=$((first+1))
    l=0; while [ -n "${END[$l]:-}" ] && [ ${END[$l]} -gt $first ]; do l=$((l+1)); done
    END[$l]=$last; [ $((l+1)) -gt $lanes ] && lanes=$((l+1))
    [ $first -le $r ] && [ $last -gt $r ] && { hl[${#hl[@]}]=$l; ht[${#ht[@]}]="$s|$t"; }
  done < <(day_events "$d")
  if [ ${#ht[@]} -gt 0 ]; then
    off=$(( (x-8)%(COLW+1) )); w=$((off/(COLW/lanes))); [ $w -ge $lanes ] && w=$((lanes-1))
    hit="${ht[0]}"
    for ((l=0;l<${#ht[@]};l++)); do [ ${hl[$l]} = $w ] && hit="${ht[$l]}"; done
    CUR="$d"; clicked_event "$d" "${hit%%|*}" "${hit#*|}"; NEXT=e; return 0
  fi
  if [ "$d" = "$CUR" ]; then printf -v PREFILL '%02d:%02d:00' $((a/60)) $((a%60)); NEXT=a; else CUR="$d"; fi
}
