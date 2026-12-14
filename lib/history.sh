# Tidy Git history of the data folder: one descriptive commit per changed file.
dgit() { git -C "$DATA" -c core.quotepath=false "$@"; }
# The data folder is in a Git work tree: its own repository, or (vault mode) the repository of the whole vault.
repo_ok() { have git && [ "$(git -C "$DATA" rev-parse --is-inside-work-tree 2>/dev/null)" = true ]; }
has_repo() { repo_ok; }
# describe VERB PATH -> commit message
describe() {
  local p="$2" kind cat="" name
  name=${p##*/}; name=${name%.gpg}; name=${name%.md}
  case "$p" in
    */events/gcal/*) kind=data; name="$p" ;;
    */events/*) kind=event; cat=${p%%/*}; cat=$(printf '%s' "$cat" | tr 'A-Z' 'a-z') ;;
    */meeting-notes/*|*/notes/*|*/quick/*|*/inbox/*) kind=note; cat=${p%%/*}; cat=$(printf '%s' "$cat" | tr 'A-Z' 'a-z') ;;
    events/*) kind=event
      if [ -f "$DATA/$p" ]; then cat=$(field "$DATA/$p" category); else cat=$(dgit show "HEAD:$p" 2>/dev/null | sed -n 's/^category: //p' | head -n1); fi ;;
    notes/*/*/*) kind=note; cat=${p%/*}; cat=${cat##*/} ;;
    templates/*) kind=template ;;
    *) kind=data; name="$p" ;;
  esac
  echo "$kind${cat:+($cat)}: $1 $name"
}
commit_changes() {
  has_repo || return 0
  [ -d "$DATA/.git/rebase-merge" ] || [ -d "$DATA/.git/rebase-apply" ] && return 0
  local line st p verb list
  local pre; pre=$(dgit rev-parse --show-prefix 2>/dev/null)
  list=$(dgit status --porcelain --no-renames -uall -- . ) || return 1
  [ -n "$list" ] || return 0
  while IFS= read -r line; do
    st=${line:0:2}; p=${line:3}; p=${p#\"}; p=${p%\"}; p=${p#"$pre"}
    case "$st" in *D*) verb=delete ;; '??'|A*) verb=add ;; *) verb=update ;; esac
    dgit add -A -- "$p" && dgit commit -qm "$(describe $verb "$p")" -- "$p" ||
      { echo "Commit failed (check git user.name and user.email)."; return 1; }
  done <<< "$list"
}
auto_commit() { [ "${AUTOCOMMIT:-0}" = 1 ] && commit_changes; return 0; }
toggle_autocommit() {
  if [ "${AUTOCOMMIT:-0}" = 1 ]; then set_conf AUTOCOMMIT 0; echo "Auto-commit disabled."
  else set_conf AUTOCOMMIT 1; echo "Auto-commit enabled (local commits; use sync to push)."; fi
}
# Show the versions of a note or event and optionally restore one.
history_menu() {
  has_repo || { echo "The data folder is not a Git repository. Run install.sh."; return 1; }
  local c f l h="" meta="" rel
  ask c "1) recent changes  2) versions of a note  3) versions of an event" 1
  case "$c" in
    1) dgit log -30 --graph --date=short --format='%C(yellow)%h%Creset %C(cyan)%ad%Creset %s'; return ;;
    2) note_pick || return 0; f="$PICK" ;;
    3) event_pick || return 0; f="$PICK" ;;
    *) return 0 ;;
  esac
  rel=${f#$DATA/}
  local V=() P=()
  while IFS= read -r l; do
    case "$l" in
      '') ;;
      @*) meta=${l#@}; h=${meta%% *} ;;
      *) V[${#V[@]}]="$meta"; P[${#P[@]}]="$h:$l" ;;
    esac
  done < <(dgit log --follow --name-only --date=format:'%Y-%m-%d %H:%M:%S' --format='@%h %ad %s' -- "$rel")
  [ ${#V[@]} -gt 0 ] || { echo "No committed versions yet."; return 0; }
  choose "${V[@]}" || return 0
  local i spec=""
  for ((i=0;i<${#V[@]};i++)); do [ "${V[$i]}" = "$PICK" ] && { spec="${P[$i]}"; break; }; done
  case "$f" in *.gpg) echo "(encrypted version)" ;; *) dgit show "$spec" ;; esac
  confirm "Restore this version?" || return 0
  commit_changes || return 1
  dgit show "$spec" > "$f.restore" && mv "$f.restore" "$f" && echo "Restored." && auto_commit
}
