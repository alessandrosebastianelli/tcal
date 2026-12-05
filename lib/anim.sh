# Small ASCII animations shown under the main screen. One is picked at each start.
# Set ANIM=off to disable, or ANIM=1..20 to always use the same one.
ANIM="${ANIM:-random}"
ANIM_COUNT=20
anim_init() {
  case "$ANIM" in off) ANIM_ID=0 ;; [1-9]|1[0-9]|20) ANIM_ID=$ANIM ;; *) ANIM_ID=$((RANDOM%ANIM_COUNT+1)) ;; esac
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
    11) if [ $((n/4%2)) = 0 ]; then a='( o.o )'; else a='( -.- )'; fi # cat playing with a ball of yarn
        i=$((w/2)); c=$((n%12)); [ $c -gt 6 ] && c=$((12-c))
        put $i 223 ' /\_/\' $w; put $i 223 "$a" $w
        printf -v b '%*s' $((c+1)) ''; local t='~'; put $i 223 " > ^ <${b// /$t}@" $w ;;
    12) if [ $p = 0 ]; then a='<=o=o=o=>'; else a='<o=o=o=o>'; fi # UFO with tractor beam
        put $x 80 '    _.---._' $w; put $x 114 "  $a" $w
        if [ $((n/6%2)) = 0 ]; then put $x 229 '    / : : \' $w; else put 0 103 '' $w; fi ;;
    13) for i in 1 2 3; do a="" # starfield with a ringed planet
          for ((c=0;c<w;c++)); do case $(((c+n/i+i*17)*(i*31+7)%97)) in 0) a="$a*" ;; 1) a="$a." ;; 2) a="$a+" ;; *) a="$a " ;; esac; done
          case $i in 1) b=' .-. ' ;; 2) b='-(O)-' ;; 3) b=" '-' " ;; esac
          c=$((w*2/3)); put 0 $((i==2 ? 189 : 103)) "${a:0:$c}$b${a:$((c+5))}" $w
        done ;;
    14) i=$((w/2-8)); c=$((n%4)) # black hole swallowing matter
        case $c in 0) a='.-~~~-.' ;; 1) a='.~~~-~.' ;; 2) a='.~-~~~.' ;; *) a='.~~-~~.' ;; esac
        x=$((n%(i>1 ? i : 1))); printf -v b '%*s' $x ''
        put $i 141 "    $a" $w
        printf -v b '%-*s' $i "$b* ."; b=${b:0:$i}
        put 0 215 "$b===(  @@@  )===" $w
        put $i 141 "    '-~~~-'" $w ;;
    15) put $((x-6)) 103 '      . . .' $w; put $x 229 '- - ====@@' $w; put $((x-3)) 103 '    . .' $w ;; # comet
    16) i=$((n/3%4)); [ $i = 3 ] && i=1 # floating astronaut
        a='  _O_'; b=' /[_]\~~~~o'; c='  / \'
        if [ $i = 0 ]; then put $x 255 "$a" $w; put $x 255 "$b" $w; put $x 255 "$c" $w
        elif [ $i = 1 ]; then put $x 255 " $a" $w; put $x 255 " $b" $w; put $x 255 " $c" $w
        else put $x 255 "  $a" $w; put $x 255 "  $b" $w; put $x 255 "  $c" $w; fi ;;
    17) if [ $p = 0 ]; then a=' /   \'; else a='  | |'; fi # penguin
        put $x 255 '  (o>' $w; put $x 255 ' //\' $w; put $x 215 "$a" $w ;;
    18) c=$((n%12)); i=$((w/3 + (n/12*29)%(w/3+1))) # fireworks
        if [ $c -lt 4 ]; then
          if [ $c = 0 ]; then put 0 103 '' $w; put 0 103 '' $w; put $i 229 '  |' $w
          else put 0 103 '' $w; put $i 229 '  |' $w; put 0 103 '' $w; fi
        elif [ $c -lt 8 ]; then put $i 211 ' \|/' $w; put $i 215 ' -*-' $w; put $i 211 ' /|\' $w
        else put $((i-2)) 141 " .  '  ." $w; put $((i-2)) 80 "'       '" $w; put $((i-2)) 141 " '  .  '" $w; fi ;;
    19) i=$((w/2-6)); case $((n/2%4)) in 0) a='-'; b='o        ' ;; 1) a='\'; b='   o     ' ;; 2) a='|'; b='      o  ' ;; *) a='/'; b='        o' ;; esac # qubit
        put $i 80 "   $b" $w; put $i 141 "|psi> ( $a )" $w; put $i 103 "   a|0>+b|1>" $w ;;
    20) put $x 215 '   /\' $w; put $x 255 '  |==|>' $w # little shuttle above clouds
        a='  .--.     (    )   '; b="$a$a$a$a$a$a$a$a$a$a"; put 0 103 "${b:$((n%19)):$w}" $w ;;
  esac
}
# Switch to the next animation.
anim_next() { ANIM_ID=$((ANIM_ID%ANIM_COUNT+1)); FRAME=0; }
# Draw the next frame at screen row ANIM_ROW, if there is room.
animate() {
  [ "$ANIM_ID" -gt 0 ] || return 0
  local rows cols out; rows=$(tput lines 2>/dev/null || echo 24); cols=$(tput cols 2>/dev/null || echo 80)
  [ $((ANIM_ROW+3)) -le $rows ] || return 0
  FRAME=$((FRAME+1))
  out=$(anim_frame $FRAME $((cols-1)))
  printf '\033[%d;1H%s' $ANIM_ROW "$out"
}
