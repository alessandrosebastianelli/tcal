# Export notes to md, txt, html, pdf, docx, odt, pptx and odp.
# txt and md need nothing; the others need pandoc; pdf and odp also need LibreOffice.
EXPORT_DIR="${EXPORT_DIR:-$HOME/tcal-exports}"
FORMATS="pdf docx odt txt md html pptx odp"
office() { if have soffice; then echo soffice; elif have libreoffice; then echo libreoffice; else return 1; fi; }
# Turn the front matter into a readable heading and list (also avoids YAML parsing errors).
readable_note() {
  awk 'NR==1&&$0=="---"{f=1;next}
    f&&$0=="---"{f=0; if(t!="")print "# " t "\n"; printf "%s\n", m; next}
    f{k=$0;sub(/:.*/,"",k);v=$0;sub(/^[^:]*: */,"",v); if(k=="title")t=v; else if(v!=""&&v!="[]")m=m "- " k ": " v "\n"; next}
    {print}' "$1"
}
# convert NOTE.md FORMAT OUTPUT WORKDIR
convert() {
  local src="$4/note.src.md" o
  readable_note "$1" > "$src"
  case "$2" in
    md) cp "$1" "$3" ;;
    txt) cp "$src" "$3" ;;
    *) have pandoc || { echo "pandoc is needed for $2 (run install.sh)."; return 1; }
       case "$2" in
         html|docx|odt) pandoc -f gfm -s --metadata pagetitle="$(basename "${1%.md}")" -o "$3" "$src" ;;
         pptx) pandoc -f gfm --slide-level=2 -o "$3" "$src" ;;
         pdf|odp)
           o=$(office) || { echo "LibreOffice is needed for $2 (run install.sh)."; return 1; }
           local mid=odt; [ "$2" = odp ] && mid=pptx
           convert "$1" $mid "$4/out.$mid" "$4" || return 1
           "$o" --headless --convert-to "$2" --outdir "$4" "$4/out.$mid" >/dev/null 2>&1
           [ -s "$4/out.$2" ] && mv "$4/out.$2" "$3" ;;
         *) echo "Unknown format: $2"; return 1 ;;
       esac ;;
  esac
}
# export_one NOTE FORMAT
export_one() {
  local tmp src="$1" name rel out n=1 PASS=""
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/work.XXXXXX") || return 1
  if [[ "$1" == *.gpg ]]; then
    echo "Encrypted note: the exported file will NOT be encrypted."
    confirm "Continue?" && get_pass || { rm -rf "$tmp"; return 1; }
    src="$tmp/$(basename "${1%.gpg}")"
    gpg_run -o "$src" --decrypt "$1" || { echo "Wrong password?"; rm -rf "$tmp"; return 1; }
  fi
  rel=${1#$DATA/notes/}; name=$(basename "${src%.md}")
  out="$EXPORT_DIR/$(dirname "$rel")"; mkdir -p "$out"
  local p="$out/$name.$2"; while [ -e "$p" ]; do n=$((n+1)); p="$out/$name-$n.$2"; done
  if convert "$src" "$2" "$p" "$tmp"; then echo "Exported: $p"; else echo "Export failed: $rel"; fi
  rm -rf "$tmp"
}
# note_export [FORMAT] [DATE]: one chosen note, or every note of DATE.
note_export() {
  local fmt="${1:-}" d="${2:-}" f
  if [ -z "$fmt" ]; then echo "Format:"; choose $FORMATS || return 0; fmt="$PICK"; fi
  case " $FORMATS " in *" $fmt "*) ;; *) echo "Unknown format. Use: $FORMATS"; return 1 ;; esac
  if [ -z "$d" ]; then ask d "Export all notes of a date (YYYY-MM-DD), empty to pick one note" ""; fi
  if [ -z "$d" ]; then note_pick && export_one "$PICK" "$fmt"; return; fi
  valid_date "$d" || { echo "Invalid date."; return 1; }
  [ -d "$DATA/notes/$d" ] || { echo "No notes on $d."; return 0; }
  local a=()
  while IFS= read -r f; do a[${#a[@]}]="$f"; done < <(find "$DATA/notes/$d" -type f \( -name '*.md' -o -name '*.md.gpg' \) | sort)
  [ ${#a[@]} -gt 0 ] || { echo "No notes on $d."; return 0; }
  for f in "${a[@]}"; do export_one "$f" "$fmt"; done
}
