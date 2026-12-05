# Trash: deleted events and notes are kept for 30 days (not synchronised).
# Files are stored as .trash/EPOCH__path with "/" replaced by "%".
trash_put() { local rel=${1#$DATA/}; mkdir -p "$DATA/.trash"; mv "$1" "$DATA/.trash/$(date +%s)__${rel//\//%}"; }
trash_purge() {
  local f b limit=$(( $(date +%s) - ${TRASH_DAYS:-30}*86400 ))
  for f in "$DATA"/.trash/*__*; do
    [ -f "$f" ] || continue; b=${f##*/}
    [ "${b%%__*}" -lt $limit ] && rm -f -- "$f"
  done
  return 0
}
trash_restore() {
  local f b dest; local a=()
  for f in "$DATA"/.trash/*__*; do [ -f "$f" ] && a[${#a[@]}]="$f"; done
  [ ${#a[@]} -gt 0 ] || { echo "The trash is empty."; return 0; }
  choose "${a[@]}" || return 0
  b=${PICK##*/}; b=${b#*__}; dest="$DATA/${b//%//}"
  [ -e "$dest" ] && { echo "A file already exists: ${dest#$DATA/}"; return 1; }
  mkdir -p "$(dirname "$dest")"; mv "$PICK" "$dest"; echo "Restored: ${dest#$DATA/}"
}
note_delete() { note_pick && confirm "Move this note to the trash?" && trash_put "$PICK" && echo "Moved to the trash."; }
