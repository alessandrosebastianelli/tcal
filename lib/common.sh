# Shared configuration and helpers.
CONF="${TCAL_CONFIG:-$HOME/.config/tcal/config}"
[ -f "$CONF" ] && . "$CONF"
DATA="${TCAL_DATA:-${DATA:-$HOME/tcal-data}}"
VAULT_DIR="${VAULT_DIR:-}"
[ -n "$VAULT_DIR" ] && [ -z "${TCAL_DATA:-}" ] && DATA="$VAULT_DIR/TCAL"
PATH="$PATH:$HOME/.local/bin"
REMIND_DEFAULT="${REMIND_DEFAULT:-15}"
WHISPER_BIN="${WHISPER_BIN:-whisper-cli}"
WHISPER_MODEL="${WHISPER_MODEL:-$HOME/.local/share/tcal/ggml-base.bin}"
OLLAMA_MODEL="${OLLAMA_MODEL:-qwen2.5:1.5b}"
HIDE_CATS="${HIDE_CATS:-}"
MIC_DEVICE="${MIC_DEVICE:-}"
SYSTEM_DEVICE="${SYSTEM_DEVICE:-}"
umask 077

die() { echo "Error: $*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
# read_line "Prompt" [silent]: result in LINE. In the interface Esc cancels (returns 1).
read_line() {
  LINE=""
  if [ -z "${IN_UI:-}" ]; then
    if [ -n "${2:-}" ]; then read -r -s -p "$1" LINE || return 1; echo; else read -r -p "$1" LINE || return 1; fi
    return 0
  fi
  local c rest wait=1; [ "${BASH_VERSINFO[0]}" -ge 4 ] && wait=0.05
  printf '%s' "$1"
  while IFS= read -r -s -n1 c; do
    case "$c" in
      '') echo; return 0 ;;
      $'\033') rest=""; read -r -s -n1 -t $wait rest
          [ -n "$rest" ] || { echo; return 1; }
          while read -r -s -n1 -t $wait rest; do case "$rest" in [A-Za-z~]) break ;; esac; done ;; # ignore arrows
      $'\177'|$'\b') [ -n "$LINE" ] && { LINE=${LINE%?}; [ -n "${2:-}" ] || printf '\b \b'; } ;;
      *) LINE="$LINE$c"; [ -n "${2:-}" ] || printf '%s' "$c" ;;
    esac
  done
  return 1
}
# Leave the current action and go straight back to the main screen.
cancel_action() { [ -n "${IN_ACTION:-}" ] && exit 99; exit 1; }
ask() { # ask VAR "Prompt" [default]
  read_line $'\033[38;5;80m'"$2"$'\033[38;5;103m'"${3:+ [$3]}"$'\033[0m: ' || cancel_action
  printf -v "$1" '%s' "${LINE:-${3:-}}"
}
confirm() { read_line "$1 [y/N]: " || return 1; [ "$LINE" = y ] || [ "$LINE" = Y ]; }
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
# An empty choice also goes back when running inside the interface.
cancel_action_ui() { [ -n "${IN_ACTION:-}" ] && exit 99; return 0; }
# Choose among arguments; result in PICK.
choose() {
  local i=1 x n
  [ $# -gt 0 ] || { echo "Nothing to choose."; return 1; }
  for x in "$@"; do printf '\033[1;38;5;215m%3d)\033[0m %s\n' "$i" "${x#$DATA/}"; i=$((i+1)); done
  read_line "Number (Esc or empty to go back): " || cancel_action
  n="$LINE"
  [ -n "$n" ] || cancel_action_ui
  case "$n" in ''|*[!0-9]*) return 1 ;; esac
  [ "$n" -ge 1 ] && [ "$n" -le $# ] || return 1
  PICK="${!n}"
}
init_data() {
  mkdir -p "$DATA/audio" "$DATA/templates" "$DATA/.state"
  if vault_on; then mkdir -p "$DATA/INBOX"; else mkdir -p "$DATA/events" "$DATA/notes"; fi
  [ -f "$DATA/categories" ] || printf '%s\n' 'work|34' 'professional|35' 'personal|32' 'family|33' > "$DATA/categories"
  [ -f "$DATA/.gitignore" ] || printf '%s\n' 'audio/' '.state/' '*.wav' > "$DATA/.gitignore"
  grep -qxF '.trash/' "$DATA/.gitignore" || echo '.trash/' >> "$DATA/.gitignore"
  grep -qxF 'events/gcal/' "$DATA/.gitignore" || echo 'events/gcal/' >> "$DATA/.gitignore"
  vault_on && { grep -qxF '*/events/gcal/' "$DATA/.gitignore" || echo '*/events/gcal/' >> "$DATA/.gitignore"; }
  trash_purge
  theme_categories
  vault_on || migrate_notes
  vault_sync_calendars; vault_organize
  local t
  for t in "$TCAL_HOME"/templates/*.md; do
    [ -f "$DATA/templates/${t##*/}" ] || cp "$t" "$DATA/templates/"
  done
}
