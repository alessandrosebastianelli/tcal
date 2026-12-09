# Obsidian vault mode. With VAULT_DIR set, the data folder is VAULT_DIR/TCAL and everything is sorted by calendar:
#   TCAL/WORK/meeting-notes/DATE_title.md          notes, by template
#   TCAL/WORK/events/2026/12/09/DATE_TIME_title.md events, by year, month and day
#   TCAL/WORK/events/gcal/...                      events imported from GNOME/Google (read only, no tags or hubs)
# Every folder has a hub note named after its path (WORK, WORK-events, WORK-events-2026, WORK-events-2026-12, ...)
# that links the level above and lists what is inside, and every note and event carries #tcal tags and an
# "Up:" link, so the graph in Obsidian is a clean tree. Without VAULT_DIR none of this is used.
vault_on() { [ -n "${VAULT_DIR:-}" ]; }
EV_NAME='[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]_*.md'
# NROOTS: the folders that contain notes (the template folders); EVROOTS: the folders that contain events.
note_roots() {
  NROOTS=(); ev_roots
  if vault_on; then
    local d n
    for d in "$DATA"/*/*/; do
      [ -d "$d" ] || continue; n=${d%/}; n=${n##*/}
      case "$n" in events|templates|audio|.state|.trash|.git) continue ;; esac
      case "${d%/}" in "$DATA"/templates/*|"$DATA"/audio/*|"$DATA"/.state/*|"$DATA"/.trash/*|"$DATA"/events/*) continue ;; esac
      NROOTS[${#NROOTS[@]}]="${d%/}"
    done
  fi
  [ ${#NROOTS[@]} -gt 0 ] || NROOTS=("$DATA/notes")
}
ev_roots() {
  EVROOTS=()
  if vault_on; then
    local d
    for d in "$DATA"/*/events; do [ -d "$d" ] && EVROOTS[${#EVROOTS[@]}]="$d"; done
  fi
  [ -d "$DATA/events" ] && EVROOTS[${#EVROOTS[@]}]="$DATA/events"
  [ ${#EVROOTS[@]} -gt 0 ] || EVROOTS=("$DATA/events")
  return 0
}
nfind() { note_roots; find "${NROOTS[@]}" "$@" 2>/dev/null; }
# Notes (and encrypted notes) whose file name starts with DATE.
notes_on() { nfind -type f \( -name "$1_*.md" -o -name "$1_*.md.gpg" \) | sort; }
# Event files of the vault whose name starts with PREFIX (a date, a month, a year or nothing), oldest first.
vault_event_files() {
  ev_roots
  find "${EVROOTS[@]}" -type f -name "${1:-}*" -name "$EV_NAME" 2>/dev/null | awk -F/ '{print $NF"|"$0}' | sort | cut -d'|' -f2-
}
vault_cat_dir() { local c; c=$(slug "${1:-uncategorized}" | tr '[:lower:]' '[:upper:]'); echo "$c"; }
vault_kind_dir() { case "$1" in meeting) echo meeting-notes ;; ''|notes) echo notes ;; *) slug "$1" ;; esac; }
# Folder of an event: CALENDAR/events/YYYY/MM/DD.
vault_event_dir() { # DATE CATEGORY
  echo "$DATA/$(vault_cat_dir "${2:-}")/events/${1:0:4}/${1:5:2}/${1:8:2}"
}
# Hub notes: the name of a folder's hub is the folder name for a calendar, the parent's hub name + "-" + folder below.
vault_hub_name() { # DIR
  local d="$1" p
  [ "$d" = "$DATA" ] && { echo "${d##*/}"; return; }
  p="${d%/*}"
  if [ "$p" = "$DATA" ]; then echo "${d##*/}"; else echo "$(vault_hub_name "$p")-${d##*/}"; fi
}
vault_hub_file() { echo "$1/$(vault_hub_name "$1").md"; }
# Link to a note of the vault, without extension: [[TCAL/WORK/WORK|WORK]]
vault_ref() { local r="${1#$VAULT_DIR/}"; r="${r%.md}"; printf '[[%s|%s]]' "$r" "${r##*/}"; }
# Create (if needed) the hub note of folder DIR and link it from the hub of PARENT_DIR (empty for the top).
vault_hub() { # DIR [PARENT_DIR]
  local dir="$1" parent="${2:-}" name hub
  name=$(vault_hub_name "$dir"); hub="$dir/$name.md"
  mkdir -p "$dir"
  if [ ! -f "$hub" ]; then
    { printf -- '---\ntitle: %s\ntags: [tcal, tcal/hub]\n---\n\n# %s\n\n' "$name" "$name"
      [ -n "$parent" ] && printf 'Up: %s\n\n' "$(vault_ref "$(vault_hub_file "$parent")")"
      printf '## Contents\n'; } > "$hub"
  fi
  [ -n "$parent" ] && vault_add_link "$(vault_hub_file "$parent")" "$(vault_ref "$hub")"
  return 0
}
vault_add_link() { # HUB_FILE LINK
  grep -qF -- "$2" "$1" 2>/dev/null || printf -- '- %s\n' "$2" >> "$1"
}
# Tags and an Up link right after the front matter of FILE.
vault_decorate() { # FILE TAGS UP
  grep -q '^#tcal ' "$1" && return 0
  awk -v t="$2" -v u="$3" 'n<2&&/^---$/{n++; print; if(n==2){print ""; print t; print u}; next} {print}' "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}
# vault_register NOTE CATEGORY: tags, link to the hub of its template folder, hubs up the tree.
vault_register() {
  vault_on || return 0
  local f="$1" cat kinddir catdir kind base
  case "$f" in *.gpg) return 0 ;; esac
  [ -f "$f" ] || return 0
  kinddir="${f%/*}"; catdir="${kinddir%/*}"; cat=$(slug "${2:-uncategorized}"); kind="${kinddir##*/}"
  vault_hub "$DATA"; vault_hub "$catdir" "$DATA"; vault_hub "$kinddir" "$catdir"
  base="${f##*/}"; base="${base%.md}"
  vault_decorate "$f" "#tcal #tcal/$cat #tcal/$cat/$kind" "Up: $(vault_ref "$(vault_hub_file "$kinddir")")"
  vault_add_link "$(vault_hub_file "$kinddir")" "[[$base]]"
}
# The same for an event, whose hubs go calendar > events > year > month > day.
vault_register_event() { # EVENT_FILE
  vault_on || return 0
  local f="$1" cat dd base catdir evdir
  [ -f "$f" ] || return 0
  [ -n "$(field "$f" src)" ] && return 0
  cat=$(field "$f" category); [ -n "$cat" ] || cat=uncategorized; cat=$(slug "$cat")
  dd="${f%/*}"; catdir="$DATA/$(vault_cat_dir "$cat")"; evdir="$catdir/events"
  case "$dd" in "$evdir"/*/*/*) ;; *) return 0 ;; esac
  vault_hub "$DATA"; vault_hub "$catdir" "$DATA"; vault_hub "$evdir" "$catdir"
  vault_hub "${dd%/*/*}" "$evdir"; vault_hub "${dd%/*}" "${dd%/*/*}"; vault_hub "$dd" "${dd%/*}"
  base="${f##*/}"; base="${base%.md}"
  vault_decorate "$f" "#tcal #tcal/$cat #tcal/$cat/events" "Up: $(vault_ref "$(vault_hub_file "$dd")")"
  vault_add_link "$(vault_hub_file "$dd")" "[[$base]]"
}
# One folder with its hub note for every calendar (category), so they exist before the first note.
vault_sync_calendars() {
  vault_on || return 0
  local c n; [ -f "$DATA/categories" ] || return 0
  vault_hub "$DATA"
  while IFS='|' read -r c n; do [ -n "$c" ] && vault_hub "$DATA/$(vault_cat_dir "$c")" "$DATA"; done < "$DATA/categories"
}
# Put every event in the folder of its calendar and day, and give new ones their tags and hubs.
vault_organize() {
  vault_on || return 0
  local f exp base new n
  ev_roots
  while IFS='|' read -r f exp; do
    [ -n "$f" ] || continue
    base=${f##*/}; new="$exp/$base"; n=1
    mkdir -p "$exp"
    while [ -e "$new" ]; do n=$((n+1)); new="$exp/${base%.md}-$n.md"; done
    mv "$f" "$new" && vault_strip "$new"
  done < <(find "${EVROOTS[@]}" -type f -name "$EV_NAME" -exec awk -v data="$DATA" '
    function slugup(s){s=tolower(s); gsub(/[^a-z0-9]+/,"-",s); sub(/^-/,"",s); sub(/-$/,"",s); if(s=="")s="untitled"; return toupper(s)}
    FNR==1{n=0;c="";d="";src=""}
    /^---$/{n++; if(n==2){
      if(c=="")c="uncategorized"
      p=FILENAME; sub(/\/[^\/]*$/,"",p)
      if(src!="")ex=data "/" slugup(c) "/events/gcal"
      else if(d ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/)ex=data "/" slugup(c) "/events/" substr(d,1,4) "/" substr(d,6,2) "/" substr(d,9,2)
      else ex=""
      if(ex!=""&&ex!=p)print FILENAME "|" ex
    } next}
    n==1{v=$0; sub(/^[^:]*: */,"",v); sub(/\r$/,"",v)
      if($0 ~ /^category:/)c=v; else if($0 ~ /^date:/)d=v; else if($0 ~ /^src:/)src=v}' {} + 2>/dev/null)
  ev_roots
  while IFS= read -r f; do [ -n "$f" ] && vault_register_event "$f"; done < <(find "${EVROOTS[@]}" -type f -name "$EV_NAME" ! -path '*/events/gcal/*' -exec grep -L '^#tcal ' {} + 2>/dev/null)
  # tidy: empty folders left behind
  find "${EVROOTS[@]}" -mindepth 1 -type d -empty -delete 2>/dev/null
  return 0
}
# Remove the tags and the Up link that vault_decorate added.
vault_strip() { # FILE
  grep -q '^#tcal ' "$1" 2>/dev/null || return 0
  awk 'function flush(){if(held){print "";held=0}}
    /^$/{flush(); held=1; next}
    held&&/^#tcal /{held=0; skip=1; next}
    skip&&/^Up: \[\[/{skip=0; next}
    {flush(); skip=0; print}
    END{flush()}' "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}
# Rebuild every hub, tag and link from scratch (after renaming a calendar, or to repair the vault).
vault_rebuild() {
  vault_on || return 0
  local f
  while IFS= read -r f; do rm -f "$f"; done < <(find "$DATA" -type f -name '*.md' ! -path "$DATA/templates/*" -exec grep -l '^tags: \[tcal, tcal/hub\]$' {} + 2>/dev/null)
  note_roots
  while IFS= read -r f; do vault_strip "$f"; done < <(find "${EVROOTS[@]}" "${NROOTS[@]}" -type f -name '*.md' ! -path '*/events/gcal/*' 2>/dev/null)
  vault_sync_calendars; vault_organize
  note_roots
  while IFS= read -r f; do vault_register "$f" "$(field "$f" category)"; done < <(find "${NROOTS[@]}" -type f -name '*.md' 2>/dev/null)
  return 0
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
    ev_roots
    while IFS= read -r ev; do
      case "$(field "$ev" note)" in "$rel"|"${rel%.gpg}") set_field "$ev" note "${new#$DATA/}" ;; esac
    done < <(find "${EVROOTS[@]}" -type f -name "$EV_NAME" 2>/dev/null)
    vault_register "$new" "$c"
  done < <(find "$1" -type f | sort)
}
# A renamed calendar: move its folder, then rebuild the hubs, links and tags.
vault_rename_calendar() { # OLD NEW (category names)
  vault_on || return 0
  local o n; o=$(vault_cat_dir "$1"); n=$(vault_cat_dir "$2")
  if [ -d "$DATA/$o" ] && [ ! -e "$DATA/$n" ]; then mv "$DATA/$o" "$DATA/$n"; fi
  vault_rebuild
}
# tcal vault PATH | off | rebuild: keep the data and the notes in an Obsidian vault.
vault_cmd() {
  local v="${1:-}" old="$DATA" new
  if [ -z "$v" ]; then
    if vault_on; then echo "Vault: $VAULT_DIR (data in $DATA)"; else echo "Vault mode is off. Use: tcal vault /path/to/vault"; fi; return 0
  fi
  if [ "$v" = rebuild ]; then vault_on || { echo "Vault mode is off."; return 1; }; vault_rebuild; echo "Hubs, tags and links rebuilt."; return 0; fi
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
vault_menu() { local p; ask p "Vault folder (empty: show the current one, off: disable)" "${VAULT_DIR:-}"; vault_cmd "$p"; }
