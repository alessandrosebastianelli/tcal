#!/usr/bin/env bash
# Idempotent installer for tcal. Every optional step asks first.
set -u
SRC="$(cd "$(dirname "$0")" && pwd)"
have() { command -v "$1" >/dev/null 2>&1; }
yes_() { local a; read -r -p "$1 [y/N]: " a; [ "$a" = y ] || [ "$a" = Y ]; }
OS=$(uname -s)
pkg() {
  if have brew; then brew install "$@"
  elif have apt-get; then sudo apt-get install -y "$@"
  elif have dnf; then sudo dnf install -y "$@"
  elif have pacman; then sudo pacman -S --needed "$@"
  else echo "Please install manually: $*"; fi
}
CONF="$HOME/.config/tcal/config"; mkdir -p "$(dirname "$CONF")" "$HOME/.local/bin" "$HOME/.local/share/tcal"
conf_set() { { grep -v "^$1=" "$CONF" 2>/dev/null; printf '%s=%q\n' "$1" "$2"; } > "$CONF.tmp" && mv "$CONF.tmp" "$CONF"; }
NEWCONF=0; [ -f "$CONF" ] || NEWCONF=1
echo "Where should tcal keep your data and notes?"
echo "  1) Obsidian vault (tags, hub notes and links; your vault sync is the backup)"
echo "  2) Plain folder with Git (history, optional private remote)"
echo "  3) Plain folder, no Git"
[ "$NEWCONF" = 0 ] && echo "  4) Keep the current setting"
read -r -p "Number [$([ "$NEWCONF" = 1 ] && echo 2 || echo 4)]: " WHERE
WHERE="${WHERE:-$([ "$NEWCONF" = 1 ] && echo 2 || echo 4)}"
GITMODE=ask
if [ "$NEWCONF" = 1 ]; then
  { echo 'REMIND_DEFAULT=15'; echo 'OLLAMA_MODEL=qwen2.5:1.5b'
    echo '#WHISPER_BIN=whisper-cli'; echo '#MIC_DEVICE=""'; echo '#SYSTEM_DEVICE=""'; } > "$CONF"
fi
case "$WHERE" in
  1) read -r -p "Vault folder [$HOME/Documents/tcal-vault]: " V; V="${V:-$HOME/Documents/tcal-vault}"; V="${V/#\~/$HOME}"
     if [ "$NEWCONF" = 1 ]; then conf_set DATA "$V/TCAL"; conf_set VAULT_DIR "$V"
     else VAULT_PENDING="$V"; fi ;;
  2|3) read -r -p "Data folder [$HOME/tcal-data]: " DIR; DIR="${DIR:-$HOME/tcal-data}"; DIR="${DIR/#\~/$HOME}"
     [ "$WHERE" = 2 ] && GITMODE=yes || GITMODE=no
     if [ "$NEWCONF" = 1 ]; then conf_set DATA "$DIR"
     else grep -q '^VAULT_DIR=.' "$CONF" && VAULT_OFF=1; conf_set DATA "$DIR"; fi ;;
esac
. "$CONF"
[ -n "${VAULT_DIR:-}" ] && DATA="$VAULT_DIR/TCAL"
chmod +x "$SRC/tcal"
[ -n "${VAULT_PENDING:-}" ] && "$SRC/tcal" vault "$VAULT_PENDING" && . "$CONF"
[ -n "${VAULT_OFF:-}" ] && { grep -v '^VAULT_DIR=' "$CONF" > "$CONF.tmp"; mv "$CONF.tmp" "$CONF"; VAULT_DIR=""; }
case "$(uname -s)" in
  # Git Bash turns a link into a plain copy, which cannot find its lib folder: use a small launcher.
  MINGW*|MSYS*|CYGWIN*) printf '#!/usr/bin/env bash\nexec bash "%s/tcal" "$@"\n' "$SRC" > "$HOME/.local/bin/tcal"; chmod +x "$HOME/.local/bin/tcal" ;;
  *) ln -sf "$SRC/tcal" "$HOME/.local/bin/tcal" ;;
esac
yes_ "Choose the text editor now?" && "$SRC/tcal" editor
"$SRC/tcal" help >/dev/null
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) case "${SHELL:-}" in */zsh) RC="$HOME/.zshrc" ;; *) RC="$HOME/.bashrc" ;; esac
     if ! grep -q '^# >>> tcal' "$RC" 2>/dev/null && yes_ "Add ~/.local/bin to PATH in $RC?"; then
       printf '\n# >>> tcal\nexport PATH="$HOME/.local/bin:$PATH"\n# <<< tcal\n' >> "$RC"
     fi
     echo "Open a new terminal (or run: source $RC) before using tcal."
     PATH="$HOME/.local/bin:$PATH" ;;
esac

have gpg || { yes_ "Install gpg (encryption)?" && pkg gnupg; }
have ffmpeg || { yes_ "Install ffmpeg (recording)?" && pkg ffmpeg; }
[ "$OS" = Linux ] && ! have notify-send && yes_ "Install notify-send?" && pkg libnotify-bin

have pandoc || { yes_ "Install pandoc (export to docx, odt, html, pptx)?" && pkg pandoc; }
have soffice || have libreoffice || { yes_ "Install LibreOffice (export to pdf and odp, large download)?" && { if have brew; then brew install --cask libreoffice; else pkg libreoffice; fi; }; }

if [ "$OS" = Linux ] && ! have wl-copy && ! have xclip; then
  yes_ "Install a clipboard tool (to share free slots)?" && { if [ -n "${WAYLAND_DISPLAY:-}" ]; then pkg wl-clipboard; else pkg xclip; fi; }
fi

if yes_ "Set up speech-to-text (whisper.cpp)?"; then
  if ! have whisper-cli && ! have brew && { ! have git || ! have cmake || ! have c++; } && yes_ "Install build tools (git, cmake, compiler)?"; then
    if have apt-get; then pkg git cmake build-essential
    elif have dnf; then pkg git cmake gcc-c++ make
    elif have pacman; then pkg git cmake base-devel
    fi
  fi
  if ! have whisper-cli; then
    if have brew; then brew install whisper-cpp
    elif have git && have cmake && yes_ "Build whisper.cpp from source?"; then
      W="$HOME/.local/share/tcal/whisper.cpp"
      [ -d "$W" ] || git clone --depth 1 https://github.com/ggml-org/whisper.cpp "$W"
      cmake -S "$W" -B "$W/build" -DBUILD_SHARED_LIBS=OFF && cmake --build "$W/build" -j 2 --config Release &&
        ln -sf "$W/build/bin/whisper-cli" "$HOME/.local/bin/whisper-cli"
    else echo "Install git and cmake (or whisper.cpp manually) and run again."; fi
  fi
  if have whisper-cli; then
    echo "Choose the transcription model (it is downloaded for you):"
    "$SRC/tcal" whisper-model
  fi
fi
if have ollama; then
  if ! ollama list >/dev/null 2>&1; then
    echo "The Ollama server is not running."
    if yes_ "Start it now?"; then
      { sudo systemctl start ollama 2>/dev/null || { nohup ollama serve >/dev/null 2>&1 & }; }; sleep 4
    fi
  fi
  if ollama list >/dev/null 2>&1; then
    if yes_ "Choose the summary model now (installed and suggested ones, auto-download)?"; then "$SRC/tcal" summary-model; fi
  else echo "Ollama is not running: choose the model later with: tcal summary-model"; fi
else echo "Ollama not found (optional): https://ollama.com/download"; fi

if [ -n "${VAULT_DIR:-}" ]; then echo "Obsidian vault: $VAULT_DIR (tcal does not use its own Git; sync the vault as you already do)."
elif [ "$GITMODE" != no ] && have git && { [ "$GITMODE" = yes ] || yes_ "Use Git for the data folder?"; }; then
  mkdir -p "$DATA"; [ -d "$DATA/.git" ] || { git -C "$DATA" init -q && git -C "$DATA" symbolic-ref HEAD refs/heads/main; }
  if ! git -C "$DATA" remote get-url origin >/dev/null 2>&1; then
    read -r -p "Private remote URL (empty to skip): " URL; [ -n "$URL" ] && git -C "$DATA" remote add origin "$URL"
  fi
fi
if yes_ "Enable reminders and the 08:30 agenda?"; then
  T="$HOME/.local/bin/tcal"
  case "$OS" in
    Darwin)
      A="$HOME/Library/LaunchAgents"; mkdir -p "$A"
      plist() { cat > "$A/$1.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>Label</key><string>$1</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>$T</string><string>$2</string></array>
<key>EnvironmentVariables</key><dict><key>PATH</key><string>$PATH</string></dict>
$3
</dict></plist>
P
        launchctl unload "$A/$1.plist" 2>/dev/null; launchctl load "$A/$1.plist"; }
      plist local.tcal.remind remind-check '<key>StartInterval</key><integer>60</integer>'
      plist local.tcal.agenda agenda '<key>StartCalendarInterval</key><dict><key>Hour</key><integer>8</integer><key>Minute</key><integer>30</integer></dict>' ;;
    MINGW*|MSYS*|CYGWIN*)
      # The tasks start through a tiny VBScript so that no console window flashes every minute.
      B=$(cygpath -w "$(command -v bash)"); S="$SRC/tcal"; VBS="$HOME/.local/share/tcal/hidden.vbs"
      printf 'Set sh = CreateObject("WScript.Shell")\r\nsh.Run """" & WScript.Arguments(0) & """ -lc ""\x27"" & WScript.Arguments(1) & ""\x27 "" & WScript.Arguments(2) & """", 0, False\r\n' > "$VBS"
      V=$(cygpath -w "$VBS")
      MSYS_NO_PATHCONV=1 schtasks /Create /F /TN tcal-remind /SC MINUTE /MO 1 /TR "wscript.exe //B \"$V\" \"$B\" \"$S\" remind-check"
      MSYS_NO_PATHCONV=1 schtasks /Create /F /TN tcal-agenda /SC DAILY /ST 08:30 /TR "wscript.exe //B \"$V\" \"$B\" \"$S\" agenda" ;;
    *)
      if have crontab; then
        { crontab -l 2>/dev/null | awk '/^# >>> tcal/{s=1} !s{print} /^# <<< tcal/{s=0}'
          echo "# >>> tcal"; echo "* * * * * PATH=\"$PATH\" \"$T\" remind-check"; echo "30 8 * * * PATH=\"$PATH\" \"$T\" agenda"; echo "# <<< tcal"; } | crontab -
      else echo "crontab not found: install cron and run again."; fi ;;
  esac
fi
echo "Done. Run: tcal"
