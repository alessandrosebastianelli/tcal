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
  read -r -p "$2${3:+ [$3]}: " _a || exit 1
  printf -v "$1" '%s' "${_a:-${3:-}}"
}
confirm() { local a; read -r -p "$1 [y/N]: " a; [ "$a" = y ] || [ "$a" = Y ]; }
slug() { local s; s=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-'); s=${s#-}; s=${s%-}; echo "${s:-untitled}"; }
# Read a front matter field: field FILE KEY
field() { awk -v k="$2" 'NR==1&&$0=="---"{f=1;next} f&&$0=="---"{exit} f&&index($0,k":")==1{sub("^[^:]*: *","");print;exit}' "$1"; }
edit_file() { local e="${EDITOR:-}"; [ -n "$e" ] || { if have vim; then e=vim; else e=nano; fi; }; $e "$1"; }
# Matrix theme: category colors are shown as shades of green. The data file is not modified.
theme_categories() {
  CATS="$DATA/.state/categories"
  awk -F'|' 'BEGIN{OFS="|";m[31]=154;m[32]=34;m[33]=190;m[34]=46;m[35]=121;m[36]=43;m[91]=118;m[92]=82;m[93]=156;m[94]=40;m[95]=158;m[96]=49}
    {print $1,"38;5;"(($2 in m)?m[$2]:40)}' "$DATA/categories" > "$CATS"
}
# Choose among arguments; result in PICK.
choose() {
  local i=1 x n
  [ $# -gt 0 ] || { echo "Nothing to choose."; return 1; }
  for x in "$@"; do printf '%3d) %s\n' "$i" "${x#$DATA/}"; i=$((i+1)); done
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
  local t
  for t in "$TCAL_HOME"/templates/*.md; do
    [ -f "$DATA/templates/${t##*/}" ] || cp "$t" "$DATA/templates/"
  done
}
