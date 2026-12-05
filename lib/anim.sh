# Small ASCII animations shown under the main screen. One is picked at each start.
# Set ANIM=off to disable, or ANIM=1..10 to always use the same one.
ANIM="${ANIM:-random}"
anim_init() {
  case "$ANIM" in off) ANIM_ID=0 ;; [1-9]|10) ANIM_ID=$ANIM ;; *) ANIM_ID=$((RANDOM%10+1)) ;; esac
  FRAME=0
  if [ "${BASH_VERSINFO[0]}" -ge 4 ]; then TICK=0.2; else TICK=1; fi
}
# put X COLOR TEXT WIDTH: draw one clipped line with TEXT starting at column X.
put() {
  local x=$1 s="$3" w=$4 pad=""
  if [ $x -lt 0 ]; then s=${s:$((-x))}; x=0; fi
  [ $x -ge $w ] && s=""
  s=${s:0:$((w>x ? w-x : 0))}
  [ $x -gt 0 ] && [ -n "$s" ] && printf -v pad '%*s' $x ''
  printf '%s\033[38;5;%sm%s\033[0m\033[K\n' "$pad" "$2" "$s"
}
# anim_frame N WIDTH: print exactly three lines.
anim_frame() {
  local n=$1 w=$2 x p i a b c
  x=$(( n % (w+36) - 34 )); p=$((n%2))
  case $ANIM_ID in
    1) if [ $p = 0 ]; then a='   o O o'; else a='   O o O'; fi # train
       put $x 103 "$a" $w; put $x 215 ' __][__ _____  _____  _____' $w; put $x 215 '(o____o)(o___o)(o___o)(o___o)' $w ;;
    2) if [ $p = 0 ]; then a='~=-'; else a='-=~'; fi # rocket
       put $x 111 '     |\' $w; put $x 203 "$a[##|=====>" $w; put $x 111 '     |/' $w ;;
    3) put $((w-x-20)) 80 '<><' $w; put $x 215 '      ><(((o>     ><>' $w # fish
       if [ $p = 0 ]; then a='~ ^ '; else a='^ ~ '; fi; put 0 67 "$a$a$a$a$a$a$a$a" $w ;;
    4) put $x 223 ' /\_/\' $w; put $x 223 '( o.o )~' $w # cat
       if [ $p = 0 ]; then a=' /    \'; else a='  |  |'; fi; put $x 223 "$a" $w ;;
    5) put $x 111 '[###]-(o)-[###]' $w # satellite over Earth
       if [ $p = 0 ]; then a='      : :'; else a='     :   :'; fi; put $x 103 "$a" $w
       b='_.-~-._.-~~-.__'; put 0 114 "$b$b$b$b$b" $w ;;
    6) put $x 211 '    ______' $w; put $x 211 ' __/_|__|_\__' $w # car
       if [ $p = 0 ]; then a="'-(o)----(o)-'"; else a="'-(O)----(O)-'"; fi; put $x 211 "$a" $w ;;
    7) i=$((n%(2*w-4))); [ $i -ge $((w-2)) ] && i=$((2*w-4-i)) # bouncing ball
       if [ $((n%4)) = 0 ]; then put $i 215 'O' $w; put 0 103 '' $w; else put 0 103 '' $w; put $i 215 'o' $w; fi
       printf -v b '%*s' $w ''; put 0 67 "${b// /_}" $w ;;
    8) if [ $p = 0 ]; then a='_/\_/\_/\_/\_:>'; else a='\_/\_/\_/\_/\:<'; fi # snake
       put 0 103 '' $w; put $x 114 "$a" $w; put $((w-8)) 203 '@' $w ;;
    9) for i in 1 2 3; do a="" # digital rain
         for ((c=0;c<w;c++)); do if [ $(((c*7+n*3-i*5+c*c)%23)) -lt 3 ]; then a="$a$((RANDOM%10))"; else a="$a "; fi; done
         put 0 $((i==3 ? 46 : 28)) "$a" $w; done ;;
    10) x=$(( n/3 % (w+12) - 10 )) # snail
        put 0 103 '' $w; put $x 180 "    __@/'" $w; put $x 180 ' __(___)__' $w ;;
  esac
}
# Draw the next frame at screen row ANIM_ROW, if there is room.
animate() {
  [ "$ANIM_ID" -gt 0 ] || return 0
  local rows cols out; rows=$(tput lines 2>/dev/null || echo 24); cols=$(tput cols 2>/dev/null || echo 80)
  [ $((ANIM_ROW+3)) -le $rows ] || return 0
  FRAME=$((FRAME+1))
  out=$(anim_frame $FRAME $((cols-1)))
  printf '\033[%d;1H%s' $ANIM_ROW "$out"
}
