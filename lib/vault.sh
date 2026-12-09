# Obsidian vault mode. With VAULT_DIR set, the data folder is VAULT_DIR/TCAL and notes are stored by
# calendar and template: TCAL/WORK/meeting-notes/DATE_title.md. Every folder has a hub note named like
# the folder that links its parent and its content, and every note carries #tcal tags. Without VAULT_DIR
# nothing of this is used: notes stay in notes/DATE/CATEGORY/.
vault_on() { [ -n "${VAULT_DIR:-}" ]; }
# NROOTS: the folders that contain notes.
note_roots() {
  NROOTS=()
  if vault_on; then
    local d n
    for d in "$DATA"/*/; do
      [ -d "$d" ] || continue; n=${d%/}; n=${n##*/}
      case "$n" in events|templates|audio|.state|.trash|.git) continue ;; esac
      NROOTS[${#NROOTS[@]}]="${d%/}"
    done
  fi
  [ ${#NROOTS[@]} -gt 0 ] || NROOTS=("$DATA/notes")
}
nfind() { note_roots; find "${NROOTS[@]}" "$@" 2>/dev/null; }
# Notes (and encrypted notes) whose file name starts with DATE.
notes_on() { nfind -type f \( -name "$1_*.md" -o -name "$1_*.md.gpg" \) | sort; }
vault_cat_dir() { local c; c=$(slug "${1:-uncategorized}" | tr '[:lower:]' '[:upper:]'); echo "$c"; }
vault_kind_dir() { case "$1" in meeting) echo meeting-notes ;; ''|notes) echo notes ;; *) slug "$1" ;; esac; }
# Link to a note of the vault, without extension: [[TCAL/WORK/WORK|WORK]]
vault_ref() { local r="${1#$VAULT_DIR/}"; r="${r%.md}"; printf '[[%s|%s]]' "$r" "${r##*/}"; }
# Create (if needed) the hub note of folder DIR; PARENT_DIR is the folder above, or empty for the top.
vault_hub() { # DIR [PARENT_DIR]
  local dir="$1" parent="${2:-}" name hub
  name=${dir##*/}; hub="$dir/$name.md"
  mkdir -p "$dir"
  if [ ! -f "$hub" ]; then
    { printf -- '---\ntitle: %s\ntags: [tcal, tcal/hub]\n---\n\n# %s\n\n' "$name" "$name"
      [ -n "$parent" ] && printf 'Up: %s\n\n' "$(vault_ref "$parent/${parent##*/}.md")"
      printf '## Contents\n'; } > "$hub"
  fi
  if [ -n "$parent" ]; then vault_add_link "$parent/${parent##*/}.md" "$(vault_ref "$hub")"; fi
}
vault_add_link() { # HUB_FILE LINK
  grep -qF -- "$2" "$1" 2>/dev/null || printf -- '- %s\n' "$2" >> "$1"
}
# vault_register NOTE CATEGORY KIND: tags, link to the hub, hub links up and down.
vault_register() {
  vault_on || return 0
  local f="$1" cat kind catdir kinddir base tags up
  case "$f" in *.gpg) return 0 ;; esac
  [ -f "$f" ] || return 0
  kinddir="${f%/*}"; catdir="${kinddir%/*}"; cat=$(slug "${2:-uncategorized}"); kind="${kinddir##*/}"
  vault_hub "$DATA"; vault_hub "$catdir" "$DATA"; vault_hub "$kinddir" "$catdir"
  base="${f##*/}"; base="${base%.md}"
  tags="#tcal #tcal/$cat #tcal/$cat/$kind"; up="Up: $(vault_ref "$kinddir/$kind.md")"
  if ! grep -q '^#tcal ' "$f"; then
    awk -v t="$tags" -v u="$up" 'n<2&&/^---$/{n++; print; if(n==2){print ""; print t; print u}; next} {print}' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  fi
  vault_add_link "$kinddir/$kind.md" "[[$base]]"
}
# Notes of the old layout (notes/DATE/CATEGORY/file) into the vault layout; links in events are updated.
vault_migrate_notes() { # OLD_NOTES_DIR
  local f b c kind new ev rel
  [ -d "$1" ] || return 0
  while IFS= read -r f; do
    b=${f##*/}; case "$b" in *.md|*.md.gpg) ;; *) continue ;; esac
    case "$b" in *_quick.md*) c=inbox; kind=quick ;; *) c=$(field "${f%.gpg}" category 2>/dev/null); [ -n "$c" ] || c=$(basename "$(dirname "$f")"); kind=notes ;; esac
    new="$DATA/$(vault_cat_dir "$c")/$(vault_kind_dir "$kind")/$b"
    mkdir -p "${new%/*}"; [ -e "$new" ] && continue
    mv "$f" "$new" || continue
    rel="notes/${f#$1/}"
    for ev in "$DATA"/events/*/*.md; do
      [ -f "$ev" ] || continue
      case "$(field "$ev" note)" in "$rel"|"${rel%.gpg}") set_field "$ev" note "${new#$DATA/}" ;; esac
    done
    vault_register "$new" "$c"
  done < <(find "$1" -type f | sort)
}
# tcal vault PATH | off: keep the data and the notes in an Obsidian vault.
vault_cmd() {
  local v="${1:-}" old="$DATA" new
  if [ -z "$v" ]; then
    if vault_on; then echo "Vault: $VAULT_DIR (data in $DATA)"; else echo "Vault mode is off. Use: tcal vault /path/to/vault"; fi; return 0
  fi
  if [ "$v" = off ]; then set_conf VAULT_DIR ""; echo "Vault mode off. Set DATA in $CONF if you want another data folder."; return 0; fi
  v="${v/#\~/$HOME}"; mkdir -p "$v" || return 1; v=$(cd "$v" && pwd); new="$v/TCAL"
  if [ "$old" != "$new" ] && [ -d "$old/events" ]; then
    if [ -e "$new/events" ]; then echo "$new already has data: not moving anything."
    elif confirm "Move your current data from $old to $new?"; then
      mkdir -p "$new"; local x
      for x in events templates categories audio .state .gitignore; do [ -e "$old/$x" ] && mv "$old/$x" "$new/"; done
      DATA="$new"; VAULT_DIR="$v"; init_data; vault_migrate_notes "$old/notes"
      echo "Moved. The old folder $old keeps only its Git history (.git) and anything left over."
    fi
  fi
  set_conf VAULT_DIR "$v"; DATA="$new"; init_data
  echo "Vault mode on: $v (data in $DATA). tcal no longer uses its own Git: your vault sync does."
}
# One folder with its hub note for every calendar (category), so they exist before the first note.
vault_sync_calendars() {
  vault_on || return 0
  local c n; [ -f "$DATA/categories" ] || return 0
  vault_hub "$DATA"
  while IFS='|' read -r c n; do [ -n "$c" ] && vault_hub "$DATA/$(vault_cat_dir "$c")" "$DATA"; done < "$DATA/categories"
}
# A renamed calendar: move its folder and hub note and fix the links and tags that name it.
vault_rename_calendar() { # OLD NEW (category names)
  vault_on || return 0
  local o n ol nl pre f
  o=$(vault_cat_dir "$1"); n=$(vault_cat_dir "$2"); ol=$(slug "$1"); nl=$(slug "$2"); pre="${DATA#$VAULT_DIR/}"
  if [ -d "$DATA/$o" ] && [ ! -e "$DATA/$n" ]; then
    mv "$DATA/$o" "$DATA/$n"; [ -f "$DATA/$n/$o.md" ] && mv "$DATA/$n/$o.md" "$DATA/$n/$n.md"
    while IFS= read -r f; do
      sed "s|$pre/$o/$o|$pre/$n/$n|g;s|$pre/$o/|$pre/$n/|g;s/|$o\]\]/|$n]]/g;s|#tcal/$ol|#tcal/$nl|g;s/^title: $o\$/title: $n/;s/^# $o\$/# $n/" "$f" > "$f.tmp" && mv "$f.tmp" "$f"
    done < <(find "$DATA/$n" -name '*.md'; echo "$DATA/$(basename "$DATA").md")
  fi
  vault_sync_calendars
}
vault_menu() { local p; ask p "Vault folder (empty: show the current one, off: disable)" "${VAULT_DIR:-}"; vault_cmd "$p"; }
