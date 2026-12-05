# Notes and minutes, created from Markdown templates.
note_files() { find "$DATA/notes" -type f \( -name '*.md' -o -name '*.md.gpg' \) | sort -r; }
note_pick() {
  local f; local a=()
  while IFS= read -r f; do a[${#a[@]}]="$f"; done < <(note_files)
  [ ${#a[@]} -gt 0 ] || { echo "No notes."; return 1; }
  choose "${a[@]}"
}
# Notes live in notes/DATE/CATEGORY/. note_path DATE TITLE CATEGORY
note_path() {
  local dir="$DATA/notes/$1/$(slug "${3:-uncategorized}")" base n=1 p
  mkdir -p "$dir"; base="$dir/$1_$(slug "$2")"
  p="$base.md"; while [ -e "$p" ] || [ -e "$p.gpg" ]; do n=$((n+1)); p="$base-$n.md"; done; echo "$p"
}
# Move notes from the old flat layout into the dated folders and update event links.
migrate_notes() {
  local f b d c ev new rel
  for f in "$DATA"/notes/*.md "$DATA"/notes/*.md.gpg; do
    [ -f "$f" ] || continue
    b=${f##*/}; d=${b:0:10}; valid_date "$d" 2>/dev/null || continue
    rel="notes/$b"; c=""
    ev=$(grep -lxF -e "note: $rel" -e "note: ${rel%.gpg}" "$DATA"/events/*/*.md 2>/dev/null | head -n1)
    case "$b" in
      *_quick.md*) c=quick ;;
      *.md) c=$(field "$f" category) ;;
    esac
    [ -n "$c" ] || { [ -n "$ev" ] && c=$(field "$ev" category); }
    new="notes/$d/$(slug "${c:-uncategorized}")/$b"
    mkdir -p "$DATA/${new%/*}"; [ -e "$DATA/$new" ] && continue
    mv "$f" "$DATA/$new" || continue
    for ev in "$DATA"/events/*/*.md; do
      [ -f "$ev" ] || continue
      case "$(field "$ev" note)" in "$rel"|"${rel%.gpg}") set_field "$ev" note "$new" ;; esac
    done
    echo "Moved $rel -> $new" >&2
  done
}
# Unchecked actions and open questions of the latest note with the same title.
carry_over() {
  local s prev; s=$(slug "$1")
  # Newest first by file name (date), ignoring the folders.
  prev=$(find "$DATA/notes" -type f \( -name "*_$s.md" -o -name "*_$s-[0-9]*.md" \) ! -path "$2" | awk -F/ '{print $NF"|"$0}' | sort -V | tail -n1 | cut -d'|' -f2-)
  [ -n "$prev" ] && [ "$prev" != "$2" ] || return 0
  local body; body=$(awk '/^## /{q=($0=="## Open Questions")} /^- \[ \] .+/{print;next} q&&/^- [^[]/{print}' "$prev")
  [ -n "$body" ] && printf '\n## Follow-up from %s\n%s\n' "${prev##*/}" "$body" >> "$2"
}
# note_create TITLE DATE CATEGORY -> path in NOTE
note_create() {
  local f; local a=()
  for f in "$DATA"/templates/*.md; do a[${#a[@]}]="$f"; done
  echo "Template:"; choose "${a[@]}" || return 1
  NOTE=$(note_path "$2" "$1" "$3")
  T="$1" D_="$2" C="$3" awk '!a&&/^title:/{print "title: "ENVIRON["T"];a=1;next} !b&&/^date:/{print "date: "ENVIRON["D_"];b=1;next} !c&&/^category:/{print "category: "ENVIRON["C"];c=1;next} {print}' "$PICK" > "$NOTE.new"
  carry_over "$1" "$NOTE.new"; mv "$NOTE.new" "$NOTE"
}
note_open() { case "$1" in *.gpg) edit_encrypted "$1" ;; *) edit_file "$1" ;; esac; }
event_note() {
  local rel; rel=$(field "$1" note)
  if [ -n "$rel" ]; then
    [ -f "$DATA/$rel" ] || rel="$rel.gpg"
    [ -f "$DATA/$rel" ] && { note_open "$DATA/$rel"; return; }
  fi
  note_create "$(field "$1" title)" "$(field "$1" date)" "$(field "$1" category)" || return 1
  set_field "$1" note "${NOTE#$DATA/}"; edit_file "$NOTE"
}
note_cmd() {
  local a="${1:-}" t c
  [ -n "$a" ] || ask a "new | quick | open | export | encrypt | decrypt | template" open
  case "$a" in
    new) ask t "Title"; [ -n "$t" ] || return 0; ask c "Category" work
         note_create "$t" "$(today)" "$c" && { edit_file "$NOTE"; confirm "Encrypt this note?" && encrypt_file "$NOTE"; } ;;
    quick) shift 2>/dev/null; t="$*"; [ -n "$t" ] || ask t "Note"; [ -n "$t" ] || return 0
         mkdir -p "$DATA/notes/$(today)/quick"
         printf -- '- %s %s\n' "$(date +%H:%M:%S)" "$t" >> "$DATA/notes/$(today)/quick/$(today)_quick.md"; echo "Saved." ;;
    open) note_pick && note_open "$PICK" ;;
    encrypt) note_pick && case "$PICK" in *.gpg) echo "Already encrypted." ;; *) encrypt_file "$PICK" ;; esac ;;
    decrypt) note_pick && case "$PICK" in *.gpg) decrypt_file "$PICK" ;; *) echo "Not encrypted." ;; esac ;;
    export) note_export "${2:-}" "${3:-}" ;;
    template) ask t "Template name (new or existing)"; [ -n "$t" ] || return 0; t="$DATA/templates/$(slug "$t").md"
         [ -f "$t" ] || cp "$DATA/templates/meeting.md" "$t"; edit_file "$t" ;;
    *) echo "Unknown note command." ;;
  esac
}
search() {
  [ -n "$1" ] || { echo "Nothing to search."; return 1; }
  grep -rniI --include='*.md' -F -- "$1" "$DATA/events" "$DATA/notes" | sed "s|^$DATA/||" || echo "No matches (encrypted notes are not searched)."
}
