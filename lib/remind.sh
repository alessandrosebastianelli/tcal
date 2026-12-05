# Desktop notifications for Linux, macOS and Windows (Git Bash).
notify() { # TITLE BODY
  case "$(uname -s)" in
    Darwin) osascript -e 'on run a' -e 'display notification (item 2 of a) with title (item 1 of a)' -e 'end run' "$1" "$2" ;;
    MINGW*|MSYS*|CYGWIN*) T="$1" B="$2" powershell.exe -NoProfile -Command 'Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $n=New-Object System.Windows.Forms.NotifyIcon; $n.Icon=[System.Drawing.SystemIcons]::Information; $n.Visible=$true; $n.ShowBalloonTip(10000,$env:T,$env:B,"Info"); Start-Sleep 8; $n.Dispose()' ;;
    *) export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}"
       if have notify-send; then notify-send "$1" "$2"; else echo "$1: $2"; return 1; fi ;;
  esac
}
# Run every minute. Each reminder is sent once.
remind_check() {
  local now d t f s r delta key
  now=$(date '+%Y-%m-%d %H:%M:%S'); d=${now% *}; t=$(secs "${now#* }")
  to_jd "$d"; local j=$JD
  for f in $d "$(add_days "$d" 1)"; do
    while IFS= read -r s; do
      r=$(field "$s" remind); case "$r" in ''|0|*[!0-9]*) continue ;; esac
      to_jd "$(field "$s" date)"; delta=$(( (JD-j)*86400 + $(secs "$(field "$s" start)") - t ))
      key="${s##*/} $(field "$s" date) $(field "$s" start)"
      if [ $delta -le $((10#$r*60)) ] && [ $delta -gt -60 ] && ! grep -qxF "$key" "$DATA/.state/sent" 2>/dev/null; then
        notify "tcal: $(field "$s" title)" "$(field "$s" date) at $(field "$s" start)" && echo "$key" >> "$DATA/.state/sent"
      fi
    done < <(event_files "$f")
  done
}
morning_agenda() {
  local f body=""
  while IFS= read -r f; do body="$body$(field "$f" start) $(field "$f" title)
"; done < <(event_files "$(today)")
  notify "tcal: today's agenda" "${body:-No events today.}"
}
