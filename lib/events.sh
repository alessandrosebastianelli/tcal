# Events: one Markdown file per event in events/YYYY/.
cat_color() { awk -F'|' -v c="$1" '$1==c{print $2;f=1} END{if(!f)print "38;5;252"}' "$CATS"; }
cat_exists() { awk -F'|' -v c="$1" '$1==c{f=1} END{exit !f}' "$DATA/categories"; }
# All event files, chronological (file names start with date and time).
# Like event_files, but in the interface it skips the calendars hidden from the views (HIDE_CATS="a|b").
ev_grep() { ev_roots; grep -r --include='*.md' "$@" "${EVROOTS[@]}" 2>/dev/null; }
view_files() {
  if [ -z "${IN_UI:-}" ] || [ -z "${HIDE_CATS:-}" ]; then event_files "$@"; return; fi
  local a=() f; while IFS= read -r f; do a[${#a[@]}]="$f"; done < <(event_files "$@")
  [ ${#a[@]} -gt 0 ] || return 0
  awk -v h="$HIDE_CATS" 'BEGIN{n=split(h,x,"|");for(i=1;i<=n;i++)H[x[i]]=1}
    FNR==1{c="";k=0} /^---\r?$/{k++} k==1&&/^category:/{c=$0;sub(/^category: */,"",c);sub(/\r$/,"",c)}
    k==2&&!(FILENAME in s){s[FILENAME]=1; if(!(c in H))print FILENAME}' "${a[@]}"
}
event_files() {
  if vault_on; then vault_event_files "${1:-}"; return; fi
  local f; for f in "$DATA"/events/*/${1:-}*.md; do [ -f "$f" ] && echo "$f"; done
}
# Read the front matter once, without starting external programs.
load_event() {
  local l n=0; E_title=""; E_date=""; E_start=""; E_end=""; E_category=""
  while IFS= read -r l && [ $n -lt 2 ]; do
    case "$l" in ---) n=$((n+1)) ;; title:*) E_title=${l#title: } ;; date:*) E_date=${l#date: } ;; start:*) E_start=${l#start: } ;; end:*) E_end=${l#end: } ;; category:*) E_category=${l#category: } ;; esac
  done < "$1"
}
event_line() {
  load_event "$1"
  printf '%s %s-%s \033[%sm[%s] %s\033[0m\n' "$E_date" "$E_start" "$E_end" "$(cat_color "$E_category")" "$E_category" "$E_title"
}
event_list() { local f n=0; while IFS= read -r f; do event_line "$f"; n=1; done < <(view_files "${1:-}"); [ $n = 1 ] || echo "No events."; }
# Remember the event under the mouse, so that it opens without asking.
clicked_event() { # DATE START TITLE
  local f; CLICKED=""
  while IFS= read -r f; do
    load_event "$f"; [ "$E_start" = "$2" ] && [ "$E_title" = "$3" ] && { CLICKED="$f"; return 0; }
  done < <(view_files "$1")
}
event_pick() {
  local d f; local a=()
  if [ -n "${CLICKED:-}" ] && [ -f "$CLICKED" ]; then PICK="$CLICKED"; event_line "$PICK"; return 0; fi
  if [ -n "${IN_UI:-}" ]; then d="${CUR}"; else ask d "Date (YYYY-MM-DD, 'all' for every event)" "${1:-$(today)}"; fi
  [ "$d" = all ] && d=""
  while IFS= read -r f; do a[${#a[@]}]="$f"; done < <(view_files "$d")
  [ ${#a[@]} -gt 0 ] || { echo "No events."; return 1; }
  if [ -n "${IN_UI:-}" ] && [ ${#a[@]} -eq 1 ]; then PICK="${a[0]}"; return 0; fi
  choose "${a[@]}"
}
# Warn about overlaps: conflicts DATE START END [IGNORE_FILE]
conflicts() {
  local f
  while IFS= read -r f; do
    [ "$f" = "${4:-}" ] && continue
    if [[ "$2" < "$(field "$f" end)" && "$3" > "$(field "$f" start)" ]]; then echo "WARNING: overlaps with: $(field "$f" title)"; fi
  done < <(event_files "$1")
}
event_path() { # DATE START TITLE [CATEGORY]
  local dir="$DATA/events/${1:0:4}" base n=1 p
  vault_on && dir=$(vault_event_dir "$1" "${4:-inbox}")
  mkdir -p "$dir"; base="$dir/$1_${2//:/}_$(slug "$3")"; p="$base.md"
  while [ -e "$p" ]; do n=$((n+1)); p="$base-$n.md"; done
  echo "$p"
}
event_add() {
  local title="${1:-}" d="${2:-}" s="${3:-}" e="${4:-}" c="${5:-}" r
  [ -n "$title" ] || ask title "Title"
  [ -n "$title" ] || { echo "Cancelled."; return 1; }
  [ -n "$d" ] || ask d "Date" "${CUR:-$(today)}"
  valid_date "$d" || { echo "Invalid date."; return 1; }
  [ -n "$s" ] || ask s "Start (HH:MM[:SS])" "${PREFILL:-09:00:00}"
  s=$(norm_time "$s") || { echo "Invalid start time."; return 1; }
  [ -n "$e" ] || ask e "End (HH:MM[:SS])" "$(printf '%02d:%s' $(( (10#${s:0:2}+1)%24 )) "${s:3}")"
  e=$(norm_time "$e") || { echo "Invalid end time."; return 1; }
  [[ "$e" > "$s" ]] || { echo "End must be after start (same day)."; return 1; }
  [ -n "$c" ] || ask c "Category ($(cut -d'|' -f1 "$DATA/categories" | tr '\n' ' '))" work
  cat_exists "$c" || { echo "Unknown category."; return 1; }
  ask r "Reminder, minutes before (0 = none)" "$REMIND_DEFAULT"
  case "$r" in ''|*[!0-9]*) r=$REMIND_DEFAULT ;; esac
  conflicts "$d" "$s" "$e"
  local p; p=$(event_path "$d" "$s" "$title" "$c")
  printf -- '---\ntitle: %s\ndate: %s\nstart: %s\nend: %s\ncategory: %s\nremind: %s\nnote:\n---\n' "$title" "$d" "$s" "$e" "$c" "$r" > "$p"
  echo "Saved: ${p#$DATA/}"
}
set_field() { # FILE KEY VALUE
  local t="$1.tmp"
  V="$3" awk -v k="$2" '!done&&index($0,k":")==1{print k": "ENVIRON["V"];done=1;next}{print}' "$1" > "$t" && mv "$t" "$1"
}
# add_field FILE KEY VALUE: set a front matter field, adding it before the closing --- when it is missing.
add_field() {
  local t="$1.tmp"
  [ -n "$(field "$1" "$2")" ] && { set_field "$1" "$2" "$3"; return 0; }
  V="$3" awk -v k="$2" '/^---$/{n++; if(n==2){print k": "ENVIRON["V"]}} {print}' "$1" > "$t" && mv "$t" "$1"
}
event_edit() {
  event_pick "${CUR:-}" || return 0
  local f="$PICK" c
  [ -n "$(field "$f" src)" ] && echo "NOTE: imported from a GNOME calendar; changes are overwritten at the next import."
  echo "1) edit form  2) create/open linked note  3) record audio  4) edit file in editor  5) meeting: my notes + recording (mix)"
  ask c "Choice" 1
  if [ "$c" = 2 ]; then event_note "$f"; return; fi
  if [ "$c" = 3 ]; then event_record "$f"; return; fi
  if [ "$c" = 5 ]; then meeting_mix "$f"; return; fi
  if [ "$c" != 4 ]; then event_form "$f"; return; fi
  edit_file "$f"
  local d s e t new
  d=$(field "$f" date); s=$(norm_time "$(field "$f" start)"); e=$(norm_time "$(field "$f" end)"); t=$(field "$f" title)
  if ! valid_date "$d" || [ -z "$s" ] || [ -z "$e" ] || ! [[ "$e" > "$s" ]]; then echo "WARNING: invalid date or time, please edit again: $f"; return 1; fi
  set_field "$f" start "$s"; set_field "$f" end "$e"
  conflicts "$d" "$s" "$e" "$f"
  case "${f##*/}" in "${d}_${s//:/}_"*) ;; *) new=$(event_path "$d" "$s" "$t" "$(field "$f" category)"); mv "$f" "$new" ;; esac
}
event_delete() {
  event_pick "${CUR:-}" || return 0
  local f="$PICK" x
  [ -n "$(field "$f" src)" ] && echo "NOTE: imported from a GNOME calendar; it comes back at the next import (delete it there)."
  if [ -n "$(field "$f" series)" ]; then
    ask x "Recurring event. Delete: 1) only this one  2) this and following" 1
    if [ "$x" = 2 ]; then
      confirm "Move all of them to the trash?" || return 0
      series_from "$f" | while IFS= read -r x; do trash_put "$x"; done; echo "Moved to the trash."; return 0
    fi
  fi
  confirm "Move $(field "$f" title) to the trash? (linked note is kept)" && trash_put "$f" && echo "Moved to the trash."
}
category_menu() {
  local a n c new f
  paste -d'|' "$DATA/categories" "$CATS" | awk -F'|' '{printf "\033[%sm%s\033[0m (color %s)\n",$4,$1,$2}'
  ask a "a)dd  r)ename  c)olor  d)elete  (empty to exit)"
  [ -n "$a" ] || return 0
  ask n "Category name"; n=$(slug "$n")
  if [ "$a" = a ]; then cat_exists "$n" && { echo "Already exists."; return 1; }; else cat_exists "$n" || { echo "Unknown category."; return 1; }; fi
  case "$a" in
    a|c) ask c "Color (31 red, 32 green, 33 yellow, 34 blue, 35 magenta, 36 cyan, 91-96 bright)" 36
         case "$c" in ''|*[!0-9]*) c=36 ;; esac
         { grep -v "^$n|" "$DATA/categories"; echo "$n|$c"; } > "$DATA/categories.tmp" ;;
    r) ask new "New name"; new=$(slug "$new"); cat_exists "$new" && { echo "Already exists."; return 1; }
       sed "s/^$n|/$new|/" "$DATA/categories" > "$DATA/categories.tmp" ;;
    d) new=""; if event_files | while IFS= read -r f; do [ "$(field "$f" category)" = "$n" ] && echo x; done | grep -q x; then
         ask new "Category is in use; move its events to"; { cat_exists "$new" && [ "$new" != "$n" ]; } || { echo "Cancelled."; return 1; }; fi
       grep -v "^$n|" "$DATA/categories" > "$DATA/categories.tmp" ;;
    *) return 0 ;;
  esac
  mv "$DATA/categories.tmp" "$DATA/categories"; theme_categories
  if [ "$a" = r ]; then vault_rename_calendar "$n" "$new"; else vault_sync_calendars; fi
  if [ "$a" = r ] || { [ "$a" = d ] && [ -n "$new" ]; }; then
    while IFS= read -r f; do [ "$(field "$f" category)" = "$n" ] && set_field "$f" category "$new"; done < <(event_files)
  fi
}
free_slots() {
  valid_date "$1" || die "Invalid date"
  local f s e cur="09:00:00" end="18:00:00"
  echo "Free slots on $1:"
  while IFS= read -r f; do
    s=$(field "$f" start); e=$(field "$f" end)
    [[ "$s" > "$cur" && "$cur" < "$end" ]] && { if [[ "$s" < "$end" ]]; then echo "  $cur - $s"; else echo "  $cur - $end"; fi; }
    [[ "$e" > "$cur" ]] && cur="$e"
  done < <(event_files "$1")
  [[ "$cur" < "$end" ]] && echo "  $cur - $end"
  return 0
}
export_ics() {
  local f t
  { printf 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//tcal//EN\r\n'
    while IFS= read -r f; do
      [ -n "$(field "$f" src)" ] && continue # imported from another calendar
      t=$(field "$f" title | sed 's/\\/\\\\/g;s/;/\;/g;s/,/\\,/g')
      local d s e; d=$(field "$f" date); s=$(field "$f" start); e=$(field "$f" end)
      printf 'BEGIN:VEVENT\r\nUID:%s@tcal\r\nDTSTAMP:%s\r\nDTSTART:%sT%s\r\nDTEND:%sT%s\r\nSUMMARY:%s\r\nCATEGORIES:%s\r\nEND:VEVENT\r\n' \
        "$(basename "$f" .md)" "$(date -u +%Y%m%dT%H%M%SZ)" "${d//-/}" "${s//:/}" "${d//-/}" "${e//:/}" "$t" "$(field "$f" category)" | awk -v l="$(field "$f" location | sed 's/[;,]/\\&/g')" '/^END:VEVENT/&&l!=""{printf "LOCATION:%s\r\n",l}{print}'
    done < <(event_files)
    printf 'END:VCALENDAR\r\n'; } > "$1"
  echo "Exported to $1"
}
