# Recording (ffmpeg), transcription (whisper.cpp), summary (Ollama).
ff_input() { # DEVICE -> array FF
  case "$(uname -s)" in
    Darwin) FF=(-f avfoundation -i ":${1:-0}") ;;
    MINGW*|MSYS*|CYGWIN*) [ -n "$1" ] || return 1; FF=(-f dshow -i "audio=$1") ;;
    *) FF=(-f pulse -i "${1:-default}") ;;
  esac
}
# On Windows the other participants' device was just chosen from the menu: no need to ask again.
want_sys() { case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; esac; confirm "Also record system audio (other participants)?"; }
# Windows: list the audio devices (DirectShow) into DEVS.
dshow_devices() {
  local a; DEVS=()
  while IFS= read -r a; do [ -n "$a" ] && DEVS[${#DEVS[@]}]="$a"; done < <(ffmpeg -hide_banner -list_devices true -f dshow -i dummy 2>&1 | tr -d '\r' | sed -n 's/^.*"\(.*\)" (audio).*$/\1/p')
}
# Windows: choose the microphone at recording time (a configured MIC_DEVICE wins). Sets MIC_NOW.
pick_mic() {
  MIC_NOW="$MIC_DEVICE"
  case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) ;; *) return 0 ;; esac
  [ -n "$MIC_NOW" ] && return 0
  local i c def=1 DEVS
  dshow_devices
  [ ${#DEVS[@]} -gt 0 ] || { echo "No microphone found."; return 1; }
  echo "Microphone (your voice):"
  for i in "${!DEVS[@]}"; do [ "${DEVS[$i]}" = "${MIC_LAST:-}" ] && def=$((i+1)); echo "  $((i+1))) ${DEVS[$i]}"; done
  printf 'Choose [%s]: ' "$def"; read -r c; c=${c:-$def}
  case "$c" in ''|*[!0-9]*) echo "Invalid choice."; return 1 ;; esac
  [ "$c" -ge 1 ] && [ "$c" -le ${#DEVS[@]} ] || { echo "Invalid choice."; return 1; }
  MIC_NOW="${DEVS[$((c-1))]}"; set_conf MIC_LAST "$MIC_NOW"
}
# Windows: choose the device that carries the other participants (Stereo Mix, a virtual cable...), or none.
# Sets SYS_NOW. Elsewhere SYSTEM_DEVICE is used as it is.
pick_sys() {
  SYS_NOW="$SYSTEM_DEVICE"
  case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) ;; *) return 0 ;; esac
  [ -n "$SYS_NOW" ] && return 0
  local i c def=0 DEVS
  dshow_devices
  echo "Other participants (what you hear in the headphones):"
  echo "  0) none: record only my microphone"
  for i in "${!DEVS[@]}"; do [ "${DEVS[$i]}" = "${SYS_LAST:-}" ] && def=$((i+1)); echo "  $((i+1))) ${DEVS[$i]}"; done
  printf 'Choose [%s]: ' "$def"; read -r c; c=${c:-$def}
  case "$c" in ''|*[!0-9]*) echo "Invalid choice."; return 1 ;; esac
  [ "$c" -le ${#DEVS[@]} ] || { echo "Invalid choice."; return 1; }
  if [ "$c" = 0 ]; then SYS_NOW=""; set_conf SYS_LAST ""
  else SYS_NOW="${DEVS[$((c-1))]}"; set_conf SYS_LAST "$SYS_NOW"
    [ "$SYS_NOW" = "$MIC_NOW" ] && { echo "That is the microphone: choose another device or none."; SYS_NOW=""; return 1; }
  fi
}
record() {
  have ffmpeg || { echo "ffmpeg is not installed. Run install.sh."; return 1; }
  echo "Reminder: tell all participants that the meeting is being recorded."
  confirm "Do you have their consent / are you alone?" || return 0
  pick_mic || return 1
  pick_sys || return 1
  local stamp base sys="$SYS_NOW" pid=""
  stamp=$(date +%Y-%m-%d_%H%M%S); base="$DATA/audio/$stamp"
  if [ -z "$sys" ] && [ "$(uname -s)" = Linux ] && have pactl; then sys="$(pactl get-default-sink 2>/dev/null).monitor"; [ "$sys" = .monitor ] && sys=""; fi
  want_sys || sys=""
  if [ -n "$sys" ]; then
    ff_input "$sys" || return 1
    ffmpeg -nostdin -loglevel error "${FF[@]}" -ac 1 -ar 16000 "$base.system.wav" & pid=$!
  fi
  ff_input "$MIC_NOW" || { echo "Set MIC_DEVICE in $CONF"; [ -n "$pid" ] && kill -TERM $pid; return 1; }
  echo "Recording... press q to stop."
  ffmpeg -loglevel error "${FF[@]}" -ac 1 -ar 16000 "$base.mic.wav"
  [ -n "$pid" ] && { kill -TERM $pid 2>/dev/null; wait $pid 2>/dev/null; }
  [ -s "$base.mic.wav" ] || { echo "Recording failed."; return 1; }
  if [ -n "$pid" ] && [ -s "$base.system.wav" ]; then process_audio "$base.mic.wav" "$base.system.wav"; else process_audio "$base.mic.wav"; fi
}
# transcribe WAV SPEAKER [-tr] -> "[time] Speaker: text"
whisper_threads() { local n; n=$(nproc 2>/dev/null || echo "${NUMBER_OF_PROCESSORS:-4}"); [ "$n" -gt 8 ] && n=8; [ "$n" -ge 1 ] 2>/dev/null || n=4; echo "$n"; }
transcribe() {
  local out
  # -mc 0: no text carried from one segment to the next (avoids loops and invented sentences);
  # -bs 5: beam search, slower but noticeably more accurate.
  out=$("$WHISPER_BIN" -m "$WHISPER_MODEL" -l "$LANG_A" -t "$(whisper_threads)" -mc 0 -bs 5 ${3:-} -f "$1" 2>/dev/null) || return 1
  printf '%s\n' "$out" | awk -v s="$2" '/^\[[0-9]/{t=substr($0,2,8); sub(/^[^]]*\] */,""); if($0!="") print "["t"] "s": "$0}'
}
# Ollama reads only 2-4k tokens by default and silently drops the rest of a long transcript.
# We run the summary on a copy of the model with a larger context (OLLAMA_CTX, default 16384).
ollama_ctx_model() { # MODEL -> model name to run
  local m="$1" n mf
  n="tcal-ctx-$(printf '%s' "$m" | tr ':/' '--')"
  if ollama list 2>/dev/null | awk '{print $1}' | grep -qx "$n:latest"; then printf '%s' "$n"; return 0; fi
  mf=$(mktemp "${TMPDIR:-/tmp}/modelfile.XXXXXX") || { printf '%s' "$m"; return 0; }
  printf 'FROM %s\nPARAMETER num_ctx %s\n' "$m" "${OLLAMA_CTX:-16384}" > "$mf"
  if ollama create "$n" -f "$mf" >/dev/null 2>&1; then printf '%s' "$n"; else printf '%s' "$m"; fi
  rm -f "$mf"
}
# Choose the transcription model (downloads it when missing). Bigger = more accurate and slower.
whisper_menu() {
  local dir cur l name size note f items=() mark PICK
  dir=$(dirname "$WHISPER_MODEL"); cur=$(basename "$WHISPER_MODEL" .bin); cur=${cur#ggml-}
  while IFS='|' read -r name size note; do
    mark=""; [ -f "$dir/ggml-$name.bin" ] && mark=" [installed]"; [ "$name" = "$cur" ] && mark="$mark [in use]"
    printf -v l '%-20s %-8s %s%s' "$name" "$size" "$note" "$mark"; items[${#items[@]}]="$l"
  done <<'M'
tiny|75 MB|fastest, rough
base|142 MB|fast, fair for clear voices
small|466 MB|good, a sensible minimum for meetings
medium|1.5 GB|very good, slow on a laptop
large-v3-turbo-q5_0|574 MB|best quality for its size (recommended)
large-v3-turbo|1.6 GB|best quality
M
  echo "Transcription model (bigger = more accurate, slower):"
  choose "${items[@]}" || return 0
  name=${PICK%% *}; size=$(printf '%s' "$PICK" | awk '{print $2" "$3}'); f="$dir/ggml-$name.bin"
  if [ ! -f "$f" ]; then
    have curl || { echo "curl is needed to download the model."; return 1; }
    confirm "Download $name ($size)?" || return 0
    mkdir -p "$dir"
    curl -fL --progress-bar -o "$f.part" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-$name.bin" && mv "$f.part" "$f" || { rm -f "$f.part"; echo "Download failed."; return 1; }
  fi
  set_conf WHISPER_MODEL "$f"; echo "Transcription model: $name"
}
# Choose the model that writes the summary (installed ones first, then suggestions to download).
ollama_menu() {
  have ollama || { echo "Ollama is not installed."; return 1; }
  local installed name size note items=() l mark PICK sel
  installed=$(ollama list 2>/dev/null | awk 'NR>1{print $1}' | grep -v '^tcal-ctx-')
  while IFS= read -r name; do
    [ -n "$name" ] || continue; mark=""; [ "$name" = "$OLLAMA_MODEL" ] && mark=" [in use]"
    printf -v l '%-22s %s%s' "$name" "(installed)" "$mark"; items[${#items[@]}]="$l"
  done <<< "$installed"
  while IFS='|' read -r name size note; do
    printf '%s\n' "$installed" | grep -qx "$name" && continue
    printf -v l '%-22s %-9s %s' "$name" "~$size" "$note"; items[${#items[@]}]="$l"
  done <<'M'
qwen2.5:3b|1.9 GB|small, fast, much better than 1.5b
llama3.2:3b|2 GB|small, fast
gemma3:4b|3.3 GB|good quality
qwen2.5:7b|4.7 GB|very good, needs about 8 GB of free RAM
llama3.1:8b|4.9 GB|very good, needs about 8 GB of free RAM
gemma3:12b|8.1 GB|best, needs about 12 GB of free RAM
M
  echo "Summary model (bigger = better summaries, slower):"
  choose "${items[@]}" || return 0
  sel=${PICK%% *}
  if ! printf '%s\n' "$installed" | grep -qx "$sel"; then
    confirm "Download $sel?" || return 0
    ollama pull "$sel" || { echo "Download failed (is the server running? try: ollama serve)."; return 1; }
  fi
  set_conf OLLAMA_MODEL "$sel"; echo "Summary model: $sel"
  ollama_ctx_model "$sel" >/dev/null
}
process_audio() {
  have ffmpeg && have "$WHISPER_BIN" && [ -f "$WHISPER_MODEL" ] || { echo "ffmpeg, $WHISPER_BIN or model missing. Audio kept; run install.sh, then: tcal process FILE"; return 1; }
  local title LANG_A tmp i=0 f who orig="" en="" summary="" w secret=0 PASS=""
  if [ -n "${MIX_NOTE:-}" ]; then title="${REC_TITLE:-Meeting}"; else ask title "Title of this recording" "${REC_TITLE:-Recording}"; fi
  ask LANG_A "Spoken language (it | en | auto)" auto
  if confirm "Private (encrypt note and audio)?"; then get_pass new || return 1; secret=1; fi
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/work.XXXXXX") || return 1
  echo "Transcribing, this can take a while..."
  for f in "$@"; do
    if [ $i = 0 ]; then who=Me; else who=Others; fi
    w="$tmp/$i.wav"; ffmpeg -nostdin -loglevel error -y -i "$f" -ac 1 -ar 16000 -af "highpass=f=80,dynaudnorm=f=250:g=15" "$w" || { rm -rf "$tmp"; return 1; }
    transcribe "$w" $who >> "$tmp/orig" || { echo "Transcription failed. Audio kept."; rm -rf "$tmp"; return 1; }
    [ "$LANG_A" = en ] || transcribe "$w" $who -tr >> "$tmp/en"
    i=$((i+1))
  done
  orig=$(sort "$tmp/orig"); [ -f "$tmp/en" ] && en=$(sort "$tmp/en")
  if have ollama && confirm "Generate summary, actions and questions with Ollama ($OLLAMA_MODEL)?"; then
    local instr="You write meeting minutes in English from an automatic transcript that may contain recognition errors. Use only facts that are in the transcript; never invent names, dates or decisions. Output Markdown with the headings: ### Summary, ### Decisions, ### Actions (as '- [ ] task (@owner, due: date)'), ### Open Questions. Write 'none' if nothing applies."
    summary=$({ echo "$instr"; echo; echo "TRANSCRIPT:"; printf '%s\n' "${en:-$orig}"; echo; echo "END OF TRANSCRIPT."; echo "$instr"; } | ollama run "$(ollama_ctx_model "$OLLAMA_MODEL")" 2>/dev/null) || summary=""
    [ -n "$summary" ] || echo "Ollama failed; skipping summary."
  fi
  local note
  if [ -n "${MIX_NOTE:-}" ]; then
    # Mix: keep what was typed during the meeting and add the AI summary on top and the transcripts at the end.
    note="$MIX_NOTE"; local merged="$tmp/merged.md"
    { awk '/^---$/{n++} {print} n==2{exit}' "$MIX_NOTE"; echo
      [ -n "$summary" ] && printf '## AI Summary (generated by Ollama - please verify)\n%s\n\n' "$summary"
      awk 'n>=2{print} /^---$/{n++}' "$MIX_NOTE"; echo
      [ -n "$en" ] && printf '## Transcript in English (automatic translation)\n%s\n\n' "$en"
      printf '## Original Transcript (automatic)\n%s\n' "$orig"; } > "$merged"
    if [ $secret = 1 ]; then enc_to "$merged" "$MIX_NOTE.gpg" || { echo "Encryption failed, files in $tmp"; return 1; }; rm -f "$MIX_NOTE"; note="$MIX_NOTE.gpg"
    else cp "$merged" "$MIX_NOTE"; fi
  else
  note=$(note_path "$(today)" "$title" "${REC_CAT:-work}")
  [ $secret = 1 ] && note="$tmp/note.md"
  { printf -- '---\ntitle: %s\ndate: %s\ncategory: %s\n---\n\n## Notes\n\n' "$title" "$(today)" "${REC_CAT:-work}"
    [ -n "$summary" ] && printf '## AI Summary (generated by Ollama - please verify)\n%s\n\n' "$summary"
    [ -n "$en" ] && printf '## Transcript in English (automatic translation)\n%s\n\n' "$en"
    printf '## Original Transcript (automatic)\n%s\n' "$orig"; } > "$note"
  if [ $secret = 1 ]; then local out; out="$(note_path "$(today)" "$title" "${REC_CAT:-work}").gpg"; enc_to "$note" "$out" || { echo "Encryption failed, files in $tmp"; return 1; }; note="$out"; fi
  fi
  # Compress audio to Opus; remove the source only if it is our own recording.
  for f in "$@"; do
    w="$DATA/audio/$(basename "${f%.*}").ogg"
    [ "$f" = "$w" ] && continue
    ffmpeg -nostdin -loglevel error -y -i "$f" -c:a libopus -b:a 24k "$w" || continue
    [ $secret = 1 ] && enc_to "$w" "$w.gpg" && rm -f "$w"
    case "$f" in "$DATA"/audio/*.wav) rm -f "$f" ;; esac
  done
  rm -rf "$tmp"
  LAST_NOTE="$note"
  echo "Note saved: ${note#$DATA/}"
}
# Record and attach the result to an event.
event_record() {
  local rel old=""
  rel=$(field "$1" note)
  if [ -n "$rel" ]; then
    if [ -f "$DATA/$rel" ]; then old="$DATA/$rel"; elif [ -f "$DATA/$rel.gpg" ]; then old="$DATA/$rel.gpg"; fi
  fi
  LAST_NOTE=""; REC_TITLE="$(field "$1" title)"; REC_CAT="$(field "$1" category)"
  record
  REC_TITLE=""; REC_CAT=""
  [ -n "$LAST_NOTE" ] || return 1
  if [ -z "$old" ]; then
    set_field "$1" note "${LAST_NOTE#$DATA/}"; echo "Linked to the event."
  elif [[ "$old" != *.gpg && "$LAST_NOTE" != *.gpg ]]; then
    # Append everything after the front matter to the existing note.
    { echo; awk 'n>=2{print} /^---$/{n++}' "$LAST_NOTE"; } >> "$old" && rm -f "$LAST_NOTE"
    echo "Appended to ${old#$DATA/}"
  else
    echo "The event already has a note and one of the two is encrypted: the recording stays in ${LAST_NOTE#$DATA/} (not linked)."
  fi
}

# Start the recording in the background (microphone, and system audio when available).
# Sets REC_PIDS and REC_FILES (microphone first).
record_bg() {
  have ffmpeg || { echo "ffmpeg is not installed. Run install.sh."; return 1; }
  echo "Reminder: tell all participants that the meeting is being recorded."
  confirm "Do you have their consent / are you alone?" || return 1
  pick_mic || return 1
  pick_sys || return 1
  local stamp base sys="$SYS_NOW" i
  stamp=$(date +%Y-%m-%d_%H%M%S); base="$DATA/audio/$stamp"; mkdir -p "$DATA/audio"
  if [ -z "$sys" ] && [ "$(uname -s)" = Linux ] && have pactl; then sys="$(pactl get-default-sink 2>/dev/null).monitor"; [ "$sys" = .monitor ] && sys=""; fi
  [ -n "$sys" ] && { want_sys || sys=""; }
  REC_PIDS=(); REC_FILES=()
  ff_input "$MIC_NOW" || { echo "Set MIC_DEVICE in $CONF"; return 1; }
  ffmpeg -nostdin -loglevel error "${FF[@]}" -ac 1 -ar 16000 "$base.mic.wav" & REC_PIDS[0]=$!; REC_FILES[0]="$base.mic.wav"
  if [ -n "$sys" ] && ff_input "$sys"; then
    ffmpeg -nostdin -loglevel error "${FF[@]}" -ac 1 -ar 16000 "$base.system.wav" & REC_PIDS[1]=$!; REC_FILES[1]="$base.system.wav"
  fi
  sleep 1
  for i in "${!REC_PIDS[@]}"; do kill -0 "${REC_PIDS[$i]}" 2>/dev/null || { echo "The recording did not start (check the audio devices in $CONF)."; rec_stop; return 1; }; done
}
rec_stop() {
  local p
  for p in ${REC_PIDS[@]+"${REC_PIDS[@]}"}; do kill -TERM "$p" 2>/dev/null; done
  for p in ${REC_PIDS[@]+"${REC_PIDS[@]}"}; do wait "$p" 2>/dev/null; done
}
# Meeting "mix": you type notes in the editor while the meeting is recorded. When the editor closes,
# the recording stops and ONE note gets your notes, the AI summary and the transcripts.
# meeting_mix [EVENT_FILE]
meeting_mix() {
  local ev="${1:-}" title cat d rel note="" files=() f
  if [ -n "$ev" ]; then
    title=$(field "$ev" title); cat=$(field "$ev" category); d=$(field "$ev" date); rel=$(field "$ev" note)
    case "$rel" in *.gpg) echo "The note of this event is encrypted: decrypt it first (Notes menu), then try again."; return 1 ;; esac
    [ -n "$rel" ] && [ -f "$DATA/$rel" ] && note="$DATA/$rel"
  else
    ask title "Meeting title" Meeting; ask cat "Category" work; d=$(today)
  fi
  if [ -z "$note" ]; then
    note_create "$title" "$d" "$cat" || return 1
    note="$NOTE"; [ -n "$ev" ] && set_field "$ev" note "${note#$DATA/}"
  fi
  record_bg || return 1
  echo "Recording. Write your notes; CLOSE THE EDITOR to stop the recording."
  edit_file "$note" || { rec_stop; echo "Editor failed: recording stopped."; return 1; }
  echo "Stopping the recording..."; rec_stop
  [ -s "${REC_FILES[0]}" ] || { echo "Recording failed. Your notes are in ${note#$DATA/}"; return 1; }
  for f in "${REC_FILES[@]}"; do [ -s "$f" ] && files[${#files[@]}]="$f"; done
  LAST_NOTE=""
  MIX_NOTE="$note" REC_TITLE="$title" REC_CAT="$cat" process_audio "${files[@]}"
  if [ -n "$LAST_NOTE" ] && [ -n "$ev" ]; then set_field "$ev" note "${LAST_NOTE#$DATA/}"; fi
  return 0
}
# From the menu: link the meeting to an event of the selected day, or use a free title.
meeting_start() {
  local n=0 f
  while IFS= read -r f; do n=$((n+1)); done < <(event_files "${CUR:-$(today)}")
  if [ $n -gt 0 ] && confirm "Link it to an event of ${CUR:-$(today)}?"; then
    event_pick "${CUR:-$(today)}" && meeting_mix "$PICK"
  else meeting_mix; fi
}
