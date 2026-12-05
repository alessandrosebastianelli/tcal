# Pure bash date arithmetic (avoids GNU/BSD "date" differences).
today() { date +%Y-%m-%d; }
# date -> Julian day number (result in JD)
to_jd() {
  local y=$((10#${1:0:4})) m=$((10#${1:5:2})) d=$((10#${1:8:2}))
  local a=$(((14-m)/12)); local yy=$((y+4800-a)) mm=$((m+12*a-3))
  JD=$((d+(153*mm+2)/5+365*yy+yy/4-yy/100+yy/400-32045))
}
# Julian day number -> date (result in D)
from_jd() {
  local a=$(($1+32044)); local b=$(((4*a+3)/146097)); local c=$((a-146097*b/4))
  local d=$(((4*c+3)/1461)); local e=$((c-1461*d/4)); local m=$(((5*e+2)/153))
  printf -v D '%04d-%02d-%02d' $((100*b+d-4800+m/10)) $((m+3-12*(m/10))) $((e-(153*m+2)/5+1))
}
add_days() { to_jd "$1"; from_jd $((JD+$2)); echo "$D"; }
weekday() { to_jd "$1"; echo $((JD%7)); } # 0 = Monday
valid_date() {
  case "$1" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;; *) return 1 ;; esac
  to_jd "$1"; from_jd "$JD"; [ "$D" = "$1" ]
}
# Normalise HH:MM or HH:MM:SS to HH:MM:SS
norm_time() {
  local t="$1"; [[ "$t" =~ ^[0-9]{2}:[0-9]{2}$ ]] && t="$t:00"
  [[ "$t" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$ ]] && echo "$t"
}
secs() { echo $((10#${1:0:2}*3600+10#${1:3:2}*60+10#${1:6:2})); }
month_len() {
  local y=$((10#${1:0:4})) m=$((10#${1:5:2}))
  to_jd "$(printf '%04d-%02d-01' "$y" "$m")"; local s=$JD
  if [ $m -eq 12 ]; then y=$((y+1)); m=1; else m=$((m+1)); fi
  to_jd "$(printf '%04d-%02d-01' "$y" "$m")"; echo $((JD-s))
}
shift_month() { # shift_month DATE N
  local t=$((10#${1:0:4}*12+10#${1:5:2}-1+$2)) d=$((10#${1:8:2})) f l
  printf -v f '%04d-%02d-01' $((t/12)) $((t%12+1)); l=$(month_len "$f")
  [ $d -gt "$l" ] && d=$l
  printf '%s-%02d\n' "${f:0:7}" "$d"
}
MONTHS=(January February March April May June July August September October November December)
DAYS=(Monday Tuesday Wednesday Thursday Friday Saturday Sunday)
