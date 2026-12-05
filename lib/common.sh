# Shared configuration and helpers.
CONF="${TCAL_CONFIG:-$HOME/.config/tcal/config}"
[ -f "$CONF" ] && . "$CONF"
DATA="${TCAL_DATA:-${DATA:-$HOME/tcal-data}}"
PATH="$PATH:$HOME/.local/bin"
REMIND_DEFAULT="${REMIND_DEFAULT:-15}"
WHISPER_BIN="${WHISPER_BIN:-whisper-cli}"
WHISPER_MODEL="${WHISPER_MODEL:-$HOME/.local/share/tcal/ggml-base.bin}"
OLLAMA_MODEL="${OLLAMA_MODEL:-qwen2.5:1.5b}"
MIC_DEVICE="${MIC_DEVICE:-}"
SYSTEM_DEVICE="${SYSTEM_DEVICE:-}"
umask 077

die() { echo "Error: $*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
ask() { # ask VAR "Prompt" [default]
  local _a
  read -r -p $'\033[38;5;80m'"$2"$'\033[38;5;103m'"${3:+ [$3]}"$'\033[0m: ' _a || exit 1
  printf -v "$1" '%s' "${_a:-${3:-}}"
}
confirm() { local a; read -r -p "$1 [y/N]: " a; [ "$a" = y ] || [ "$a" = Y ]; }
slug() { local s; s=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-'); s=${s#-}; s=${s%-}; echo "${s:-untitled}"; }
# Read a front matter field: field FILE KEY
field() { awk -v k="$2" 'NR==1&&$0=="---"{f=1;next} f&&$0=="---"{exit} f&&index($0,k":")==1{sub("^[^:]*: *","");print;exit}' "$1"; }
edit_file() {
  local e="${EDITOR_CMD:-${EDITOR:-}}"
  [ -n "$e" ] || { if have vim; then e=vim; else e=nano; fi; }
  have "${e%% *}" || { echo "Editor not found: $e (choose another with: tcal editor)"; return 1; }
  $e "$1"
}
# Choose the editor and save it in the config file.
choose_editor() {
  local x e; local a=()
  echo "Current editor: ${EDITOR_CMD:-${EDITOR:-automatic}}"
  for x in vim nvim nano emacs micro gedit gnome-text-editor kate code; do
    have "$x" || continue
    case "$x" in
      emacs) x="emacs -nw" ;;
      gedit|code) x="$x --wait" ;;
      gnome-text-editor) x="$x --standalone" ;;
      kate) x="kate --block" ;;
    esac
    a[${#a[@]}]="$x"
  done
  a[${#a[@]}]="other (type a command)"; a[${#a[@]}]="automatic"
  choose "${a[@]}" || return 0
  e="$PICK"
  case "$e" in
    other*) ask e "Editor command (GUI editors need their wait option)"; [ -n "$e" ] || return 0
            have "${e%% *}" || { echo "Command not found."; return 1; } ;;
    automatic) e="" ;;
  esac
  mkdir -p "$(dirname "$CONF")"; touch "$CONF"
  { grep -v '^EDITOR_CMD=' "$CONF"; [ -n "$e" ] && printf 'EDITOR_CMD=%q\n' "$e"; } > "$CONF.tmp"
  mv "$CONF.tmp" "$CONF"; EDITOR_CMD="$e"
  echo "Editor set to: ${e:-automatic}"
}
# Category colors are shown with softer 256-color tones. The data file is not modified.
theme_categories() {
  CATS="$DATA/.state/categories"
  awk -F'|' 'BEGIN{OFS="|";m[31]=203;m[32]=114;m[33]=215;m[34]=111;m[35]=141;m[36]=80;m[91]=210;m[92]=150;m[93]=222;m[94]=117;m[95]=211;m[96]=123}
    {print $1,"38;5;"(($2 in m)?m[$2]:252)}' "$DATA/categories" > "$CATS"
}
# Choose among arguments; result in PICK.
choose() {
  local i=1 x n
  [ $# -gt 0 ] || { echo "Nothing to choose."; return 1; }
  for x in "$@"; do printf '\033[1;38;5;215m%3d)\033[0m %s\n' "$i" "${x#$DATA/}"; i=$((i+1)); done
  read -r -p "Number (empty to cancel): " n || return 1
  case "$n" in ''|*[!0-9]*) return 1 ;; esac
  [ "$n" -ge 1 ] && [ "$n" -le $# ] || return 1
  PICK="${!n}"
}
init_data() {
  mkdir -p "$DATA/events" "$DATA/notes" "$DATA/audio" "$DATA/templates" "$DATA/.state"
  [ -f "$DATA/categories" ] || printf '%s\n' 'work|34' 'professional|35' 'personal|32' 'family|33' > "$DATA/categories"
  [ -f "$DATA/.gitignore" ] || printf '%s\n' 'audio/' '.state/' '*.wav' > "$DATA/.gitignore"
  theme_categories
  migrate_notes
  local t
  for t in "$TCAL_HOME"/templates/*.md; do
    [ -f "$DATA/templates/${t##*/}" ] || cp "$t" "$DATA/templates/"
  done
}
