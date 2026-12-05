# Symmetric encryption with GnuPG (AES256).
get_pass() { # sets PASS; "new" asks twice
  local p2
  [ -n "${PASS:-}" ] && return 0
  have gpg || { echo "gpg is not installed."; return 1; }
  read_line "Password: " silent || return 1; PASS="$LINE"
  [ -n "$PASS" ] || return 1
  if [ "${1:-}" = new ]; then read_line "Repeat password: " silent || { PASS=""; return 1; }; p2="$LINE"; [ "$PASS" = "$p2" ] || { PASS=""; echo "Passwords differ."; return 1; }; fi
}
gpg_run() { gpg --batch --quiet --yes --no-symkey-cache --pinentry-mode loopback --passphrase-fd 3 "$@" 3<<<"$PASS"; }
enc_to() { gpg_run --symmetric --cipher-algo AES256 -o "$2" "$1"; }
encrypt_file() { local PASS=""; get_pass new && enc_to "$1" "$1.gpg" && rm -f "$1" && echo "Encrypted."; }
decrypt_file() { local PASS=""; get_pass && gpg_run -o "${1%.gpg}" --decrypt "$1" && rm -f "$1" && echo "Decrypted."; }
edit_encrypted() {
  local PASS="" dir tmp
  get_pass || return 1
  dir=$(mktemp -d "${TMPDIR:-/tmp}/work.XXXXXX") || return 1; tmp="$dir/$(basename "${1%.gpg}")"
  if gpg_run -o "$tmp" --decrypt "$1"; then
    edit_file "$tmp"
    if enc_to "$tmp" "$1.new"; then mv "$1.new" "$1"; else mkdir -p "$DATA/.state/recovered"; cp "$tmp" "$DATA/.state/recovered/"; echo "Encryption failed, plain text copy kept in $DATA/.state/recovered"; return 1; fi
  else echo "Wrong password?"; fi
  rm -rf "$dir"
}
