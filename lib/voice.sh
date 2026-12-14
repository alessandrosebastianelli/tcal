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
  printf 'Choose [%s]: ' "$def"; read -r c; c=${c//[$'\r\n ']/}; c=${c:-$def}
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
  printf 'Choose [%s]: ' "$def"; read -r c; c=${c//[$'\r\n ']/}; c=${c:-$def}
  case "$c" in ''|*[!0-9]*) echo "Invalid choice."; return 1 ;; esac
  [ "$c" -le ${#DEVS[@]} ] || { echo "Invalid choice."; return 1; }
  if [ "$c" = 0 ]; then SYS_NOW=""; set_conf SYS_LAST ""
  else SYS_NOW="${DEVS[$((c-1))]}"; set_conf SYS_LAST "$SYS_NOW"
    [ "$SYS_NOW" != "$MIC_NOW" ] || { echo "That is the microphone: choose another device or none."; SYS_NOW=""; return 1; }
  fi
  return 0
}
record() {
  local k
  record_bg || return 0
  echo "Recording... press q to stop."
  while IFS= read -r -s -n1 k; do [ "$k" = q ] && break; done
  echo "Stopping the recording..."; rec_stop; rec_check
  [ -s "${REC_FILES[0]}" ] || { echo "Recording failed."; return 1; }
  if [ -n "${REC_FILES[1]:-}" ] && [ -s "${REC_FILES[1]}" ]; then process_audio "${REC_FILES[0]}" "${REC_FILES[1]}"; else process_audio "${REC_FILES[0]}"; fi
}
# transcribe WAV SPEAKER [-tr] -> "[time] Speaker: text"
whisper_threads() { local n; n=$(nproc 2>/dev/null || echo "${NUMBER_OF_PROCESSORS:-4}"); [ "$n" -gt 8 ] && n=8; [ "$n" -ge 1 ] 2>/dev/null || n=4; echo "$n"; }
transcribe() {
  local out outf wl pid p
  # -mc 0: no text carried from one segment to the next (avoids loops and invented sentences);
  # -bs 5: beam search, slower but noticeably more accurate.
  if [ -n "${JOB_STATUS:-}" ]; then
    outf="$SESSION_TMP/wout.$$"; wl="$SESSION_TMP/wlog.$$"
    "$WHISPER_BIN" -m "$WHISPER_MODEL" -l "$LANG_A" -t "$(whisper_threads)" -mc 0 -bs 5 -pp ${3:-} -f "$1" > "$outf" 2> "$wl" &
    pid=$!
    while kill -0 $pid 2>/dev/null; do
      p=$(sed -n 's/.*progress = *\([0-9]*\)%.*/\1/p' "$wl" 2>/dev/null | tail -n1)
      [ -n "$p" ] && job_status_set running "Transcribing ${JOB_WHO:-}" $(( ${JOB_BASE:-0} + p * ${JOB_SPAN:-80} / 100 ))
      sleep 2
    done
    wait $pid || return 1
    out=$(cat "$outf")
  else
    out=$("$WHISPER_BIN" -m "$WHISPER_MODEL" -l "$LANG_A" -t "$(whisper_threads)" -mc 0 -bs 5 ${3:-} -f "$1" 2>/dev/null) || return 1
  fi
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
# Make sure the Ollama server answers: start it when it is not running (no sudo needed).
# OLLAMA_START in the config overrides the command used to start it.
ollama_up() {
  have ollama || return 1
  ollama list >/dev/null 2>&1 && return 0
  echo "Starting the Ollama server..." >&2
  if [ -n "${OLLAMA_START:-}" ]; then { nohup $OLLAMA_START >"${TMPDIR:-/tmp}/tcal-ollama.log" 2>&1 & }
  elif [ "$(uname -s)" = Darwin ] && open -Ra Ollama >/dev/null 2>&1; then open -ga Ollama >/dev/null 2>&1
  else { nohup ollama serve >"${TMPDIR:-/tmp}/tcal-ollama.log" 2>&1 & }
  fi
  local i
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do ollama list >/dev/null 2>&1 && return 0; sleep 1; done
  echo "Could not start the Ollama server (log: ${TMPDIR:-/tmp}/tcal-ollama.log). Try: ollama serve" >&2
  return 1
}
# Summary from a transcript read on stdin. Errors go to stderr with the reason.
summarize_text() {
  local instr="You write meeting minutes in English from an automatic transcript that may contain recognition errors. Use only facts that are in the transcript; never invent names, dates or decisions. Output Markdown with the headings: ### Summary, ### Decisions, ### Actions (as '- [ ] task (@owner, due: date)'), ### Open Questions. Write 'none' if nothing applies." tr out err m
  tr=$(cat)
  have ollama || { echo "Ollama not found." >&2; return 1; }
  ollama_up || return 1
  m="$OLLAMA_MODEL"; case "$m" in *:*) ;; *) m="$m:latest" ;; esac
  ollama list 2>/dev/null | awk 'NR>1{print $1}' | grep -qxF "$m" || { echo "Model $OLLAMA_MODEL is not installed: run tcal summary-model." >&2; return 1; }
  err=$(mktemp "${TMPDIR:-/tmp}/ollama.XXXXXX")
  out=$({ echo "$instr"; echo; echo "TRANSCRIPT:"; printf '%s\n' "$tr"; echo; echo "END OF TRANSCRIPT."; echo "$instr"; } | ollama run "$(ollama_ctx_model "$OLLAMA_MODEL")" 2>"$err") || out=""
  if [ -z "$out" ]; then echo "Ollama failed: $(head -c 300 "$err")" >&2; rm -f "$err"; return 1; fi
  rm -f "$err"; printf '%s' "$out"
}
# tcal summarize [NOTE]: add (or replace) the AI summary of a note that already has a transcript.
summarize_cmd() {
  local note="${1:-}" tr sf t1 t2
  if [ -z "$note" ]; then note_pick || return 1; note="$PICK"; fi
  [ -f "$note" ] || { echo "No such note: $note"; return 1; }
  case "$note" in *.gpg) echo "That note is encrypted: decrypt it first (Notes menu)."; return 1 ;; esac
  tr=$(awk '/^## Transcript in English/{f=1;next} f&&/^## /{f=0} f{print}' "$note")
  [ -n "$tr" ] || tr=$(awk '/^## Original Transcript/{f=1;next} f&&/^## /{f=0} f{print}' "$note")
  [ -n "$tr" ] || { echo "This note has no transcript."; return 1; }
  echo "Summarizing with $OLLAMA_MODEL (it can take a few minutes)..."
  sf=$(mktemp "${TMPDIR:-/tmp}/sum.XXXXXX"); t1=$(mktemp "${TMPDIR:-/tmp}/note.XXXXXX"); t2=$(mktemp "${TMPDIR:-/tmp}/note.XXXXXX")
  printf '%s\n' "$tr" | summarize_text > "$sf" || { rm -f "$sf" "$t1" "$t2"; return 1; }
  awk '/^## AI Summary/{s=1;next} s&&/^## /{s=0} !s{print}' "$note" > "$t1"
  awk -v sf="$sf" '/^---$/{n++; print; if(n==2){print ""; print "## AI Summary (generated by Ollama - please verify)"; while((getline l < sf)>0) print l}; next} {print}' "$t1" > "$t2"
  cp "$t2" "$note"; rm -f "$sf" "$t1" "$t2"
  echo "Summary added to ${note#$DATA/}"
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
  ollama_up || return 1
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
# Recordings: audio/ (in a vault: audio/YYYY/MM/DD).
audio_dir() { if vault_on; then echo "$DATA/audio/${1:0:4}/${1:5:2}/${1:8:2}"; else echo "$DATA/audio"; fi; }
process_audio() {
  have ffmpeg && have "$WHISPER_BIN" && [ -f "$WHISPER_MODEL" ] || { echo "ffmpeg, $WHISPER_BIN or model missing. Audio kept; run install.sh, then: tcal process FILE"; return 1; }
  local PASS="" bg=0
  if [ -n "${MIX_NOTE:-}" ]; then JB_TITLE="${REC_TITLE:-Meeting}"; else ask JB_TITLE "Title of this recording" "${REC_TITLE:-Recording}"; fi
  ask JB_LANG "Spoken language (it | en | auto)" auto
  JB_SECRET=0; JB_SUMMARY=0
  if confirm "Private (encrypt note and audio)?"; then get_pass new || return 1; JB_SECRET=1; fi
  if have ollama && confirm "Generate summary, actions and questions with Ollama ($OLLAMA_MODEL)?"; then JB_SUMMARY=1; fi
  case "${PROCESS_BG:-ask}" in
    yes) bg=1 ;;
    no) ;;
    *) read_line "Run in the background, so you can keep using tcal? [Y/n]: " && [ "$LINE" != n ] && [ "$LINE" != N ] && bg=1 ;;
  esac
  if [ $bg = 1 ]; then
    job_spawn "$@" && { echo "Processing in the background: you will get a notification when the note is ready."; return 0; }
  fi
  process_run "$@"
}
# The work itself, with the answers already given (JB_*): transcription, summary, note, audio folder.
process_run() {
  local title="$JB_TITLE" LANG_A="$JB_LANG" tmp i=0 n=$# f who orig="" en="" summary="" w secret="$JB_SECRET"
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/work.XXXXXX") || { JOB_ERR="no temporary folder"; return 1; }
  [ -n "${JOB_STATUS:-}" ] || echo "Transcribing, this can take a while..."
  for f in "$@"; do
    if [ $i = 0 ]; then who=Me; else who=Others; fi
    JOB_WHO="($who)"; JOB_BASE=$((i*80/n)); JOB_SPAN=$((80/n))
    job_status_set running "Preparing audio" $JOB_BASE
    w="$tmp/$i.wav"; ffmpeg -nostdin -loglevel error -y -i "$f" -ac 1 -ar 16000 -af "highpass=f=80,dynaudnorm=f=250:g=15" "$w" || { JOB_ERR="audio conversion failed"; rm -rf "$tmp"; return 1; }
    transcribe "$w" $who >> "$tmp/orig" || { echo "Transcription failed. Audio kept."; JOB_ERR="transcription failed (audio kept)"; rm -rf "$tmp"; return 1; }
    [ "$LANG_A" = en ] || [ "${TRANSLATE_EN:-1}" = 0 ] || transcribe "$w" $who -tr >> "$tmp/en"
    i=$((i+1))
  done
  orig=$(sort "$tmp/orig"); [ -f "$tmp/en" ] && en=$(sort "$tmp/en")
  if [ "$JB_SUMMARY" = 1 ]; then
    job_status_set running "Summarising" 85
    summary=$(printf '%s\n' "${en:-$orig}" | summarize_text) || { echo "Summary skipped. Later: tcal summarize"; summary=""; }
  fi
  job_status_set running "Saving note" 92
  local note
  if [ -n "${MIX_NOTE:-}" ]; then
    # Mix: keep what was typed during the meeting and add the AI summary on top and the transcripts at the end.
    note="$MIX_NOTE"; local merged="$tmp/merged.md"
    { awk '/^---$/{n++} {print} n==2{exit}' "$MIX_NOTE"; echo
      [ -n "$summary" ] && printf '## AI Summary (generated by Ollama - please verify)\n%s\n\n' "$summary"
      awk 'n>=2{print} /^---$/{n++}' "$MIX_NOTE"; echo
      [ -n "$en" ] && printf '## Transcript in English (automatic translation)\n%s\n\n' "$en"
      printf '## Original Transcript (automatic)\n%s\n' "$orig"; } > "$merged"
    if [ $secret = 1 ]; then enc_to "$merged" "$MIX_NOTE.gpg" || { JOB_ERR="encryption failed (files in $tmp)"; echo "Encryption failed, files in $tmp"; return 1; }; rm -f "$MIX_NOTE"; note="$MIX_NOTE.gpg"
    else cp "$merged" "$MIX_NOTE"; fi
  else
  note=$(note_path "$(today)" "$title" "${REC_CAT:-work}" recordings)
  [ $secret = 1 ] && note="$tmp/note.md"
  { printf -- '---\ntitle: %s\ndate: %s\ncategory: %s\n---\n\n## Notes\n\n' "$title" "$(today)" "${REC_CAT:-work}"
    [ -n "$summary" ] && printf '## AI Summary (generated by Ollama - please verify)\n%s\n\n' "$summary"
    [ -n "$en" ] && printf '## Transcript in English (automatic translation)\n%s\n\n' "$en"
    printf '## Original Transcript (automatic)\n%s\n' "$orig"; } > "$note"
  if [ $secret = 1 ]; then local out; out="$(note_path "$(today)" "$title" "${REC_CAT:-work}" recordings).gpg"; enc_to "$note" "$out" || { JOB_ERR="encryption failed (files in $tmp)"; echo "Encryption failed, files in $tmp"; return 1; }; note="$out"; fi
  [ $secret = 1 ] || vault_register "$note" "${REC_CAT:-work}"
  fi
  # Audio: one folder per recording, DATE_HHMMSS_title, with mic.ogg and system.ogg (Opus).
  local d0 sd dest nm k2=0 ts
  d0=$(dirname "$1"); sd=$(basename "$d0")
  case "$sd" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]_[0-9][0-9][0-9][0-9][0-9][0-9]*) ts="${sd:0:17}"; dest="$(dirname "$d0")/${ts}_$(slug "${title:-recording}")" ;;
    *) ts=$(date +%Y-%m-%d_%H%M%S); dest="$(audio_dir "$(today)")/${ts}_$(slug "${title:-recording}")" ;;
  esac
  mkdir -p "$dest"
  job_status_set running "Saving audio" 96
  for f in "$@"; do
    if [ $k2 = 0 ]; then nm=mic; else nm=system; fi; k2=$((k2+1))
    w="$dest/$nm.ogg"
    [ "$f" = "$w" ] && continue
    ffmpeg -nostdin -loglevel error -y -i "$f" -c:a libopus -b:a 24k "$w" || continue
    [ $secret = 1 ] && enc_to "$w" "$w.gpg" && rm -f "$w"
    case "$f" in "$DATA"/audio/*.wav) rm -f "$f" ;; esac
  done
  [ "$dest" = "$d0" ] || rmdir "$d0" 2>/dev/null
  [ $secret = 1 ] || add_field "$note" audio "${dest#$DATA/}"
  rm -rf "$tmp"
  LAST_NOTE="$note"
  [ -n "${JB_EV:-}" ] && [ -f "$JB_EV" ] && set_field "$JB_EV" note "${note#$DATA/}"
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

# Level (dB) of the loudest sample of a recording; empty when the file is empty or unreadable.
wav_level() { ffmpeg -nostdin -hide_banner -i "$1" -af volumedetect -f null - 2>&1 | awk '/max_volume/{print $(NF-1)}'; }
# Start one capture in the background: cap_start INDEX FILE (FF holds the input).
# On Windows ffmpeg.exe is a native program that a kill would end without closing the file, and it could keep the
# microphone busy for other applications. So it is stopped the polite way: tcal sends it "q" through a pipe.
cap_start() {
  local k=$1 out=$2 fd=$((20+$1)) fifo
  REC_FILES[$k]="$out"; REC_FDS[$k]=""
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      fifo="$out.ctl"; rm -f "$fifo"
      if mkfifo "$fifo" 2>/dev/null; then
        ffmpeg -loglevel error "${FF[@]}" -ac 1 -ar 16000 "$out" < "$fifo" & REC_PIDS[$k]=$!
        eval "exec $fd>\"\$fifo\""; REC_FDS[$k]=$fd; REC_CTL[$k]="$fifo"
        return 0
      fi ;;
  esac
  ffmpeg -nostdin -loglevel error "${FF[@]}" -ac 1 -ar 16000 "$out" & REC_PIDS[$k]=$!
}
# Choose the devices and start the captures of BASE.mic.wav (and BASE.system.wav). Sets REC_PIDS and REC_FILES.
start_capture() { # BASE
  local base=$1 sys i
  pick_mic || return 1
  pick_sys || return 1
  sys="$SYS_NOW"
  if [ -z "$sys" ] && [ "$(uname -s)" = Linux ] && have pactl; then sys="$(pactl get-default-sink 2>/dev/null).monitor"; [ "$sys" = .monitor ] && sys=""; fi
  [ -n "$sys" ] && { want_sys || sys=""; }
  REC_PIDS=(); REC_FILES=(); REC_FDS=(); REC_CTL=()
  ff_input "$MIC_NOW" || { echo "Set MIC_DEVICE in $CONF"; return 1; }
  cap_start 0 "$base.mic.wav"
  if [ -n "$sys" ] && ff_input "$sys"; then cap_start 1 "$base.system.wav"; fi
  sleep 1
  for i in "${!REC_PIDS[@]}"; do
    kill -0 "${REC_PIDS[$i]}" 2>/dev/null || { echo "The recording did not start. Check the audio devices; on Windows another application may hold the device in exclusive mode (see the guide)."; rec_stop; return 1; }
  done
}
# Start the recording in the background (microphone, and system audio when available).
record_bg() {
  have ffmpeg || { echo "ffmpeg is not installed. Run install.sh."; return 1; }
  echo "Reminder: tell all participants that the meeting is being recorded."
  confirm "Do you have their consent / are you alone?" || return 1
  local stamp rdir; stamp=$(date +%Y-%m-%d_%H%M%S); rdir="$(audio_dir "$(today)")/$stamp"
  mkdir -p "$rdir"
  start_capture "$rdir/$stamp"
}
# Stop the captures and make sure no ffmpeg keeps the microphone or the audio device busy.
rec_stop() {
  local k p fd n
  for ((k=0;k<${#REC_PIDS[@]};k++)); do
    p=${REC_PIDS[$k]}; fd=${REC_FDS[$k]:-}
    if [ -n "$fd" ]; then printf 'q' >&"$fd" 2>/dev/null; eval "exec $fd>&-"; else kill -TERM "$p" 2>/dev/null; fi
  done
  for ((k=0;k<${#REC_PIDS[@]};k++)); do
    p=${REC_PIDS[$k]}; n=0
    while kill -0 "$p" 2>/dev/null && [ $n -lt 40 ]; do sleep 0.25; n=$((n+1)); done
    if kill -0 "$p" 2>/dev/null; then
      have taskkill && taskkill //F //T //PID "$(cat "/proc/$p/winpid" 2>/dev/null || echo "$p")" >/dev/null 2>&1
      kill -KILL "$p" 2>/dev/null
    fi
    wait "$p" 2>/dev/null
    [ -n "${REC_CTL[$k]:-}" ] && rm -f "${REC_CTL[$k]}"
  done
  return 0
}
# Warn when a track is empty or silent (typically the other participants on Windows).
rec_check() {
  local k lvl name
  for ((k=0;k<${#REC_FILES[@]};k++)); do
    [ $k = 0 ] && name="Your microphone" || name="The other participants"
    lvl=$(wav_level "${REC_FILES[$k]}")
    if [ -z "$lvl" ]; then echo "WARNING: $name: the recording is empty or damaged."
    elif awk -v l="$lvl" 'BEGIN{exit !(l+0 < -65)}'; then echo "WARNING: $name: the track is silent. Run: tcal audiotest"; fi
  done
}
# Records 6 seconds from the chosen devices and shows the levels, to check them before a meeting.
audio_test() {
  have ffmpeg || { echo "ffmpeg is not installed. Run install.sh."; return 1; }
  local base k lvl name
  base="${TMPDIR:-/tmp}/tcal-audiotest.$$"
  start_capture "$base" || return 1
  echo "Recording 6 seconds: speak, and play some sound (a video, a call) at the same time..."
  sleep 6; rec_stop
  for ((k=0;k<${#REC_FILES[@]};k++)); do
    [ $k = 0 ] && name="Microphone" || name="Others (system audio)"
    lvl=$(wav_level "${REC_FILES[$k]}")
    if [ -z "$lvl" ]; then echo "  $name: nothing recorded"
    elif awk -v l="$lvl" 'BEGIN{exit !(l+0 < -65)}'; then echo "  $name: SILENT ($lvl dB)"
    else echo "  $name: OK ($lvl dB)"; fi
  done
  [ -n "${REC_FILES[1]:-}" ] || echo "  Others: not recorded (no device chosen)"
  rm -f "$base".*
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
  echo "Stopping the recording..."; rec_stop; rec_check
  [ -s "${REC_FILES[0]}" ] || { echo "Recording failed. Your notes are in ${note#$DATA/}"; return 1; }
  for f in "${REC_FILES[@]}"; do [ -s "$f" ] && files[${#files[@]}]="$f"; done
  LAST_NOTE=""
  JB_EV="$ev" MIX_NOTE="$note" REC_TITLE="$title" REC_CAT="$cat" process_audio "${files[@]}"
  if [ -n "$LAST_NOTE" ] && [ -n "$ev" ]; then set_field "$ev" note "${LAST_NOTE#$DATA/}"; fi
  return 0
}
# tcal process FILE...: ask where the transcript goes (the note of an event, an existing note, or a new note).
process_cmd() {
  local c ev="" note="" title="" rel
  if [ -z "${MIX_NOTE:-}" ]; then
    echo "Attach the transcript to:"
    echo "  1) the note of an event"
    echo "  2) an existing note"
    echo "  3) a new note"
    ask c "Choice" 3
    case "$c" in
      1) event_pick "$(today)" || return 1
         ev="$PICK"; title=$(field "$ev" title); rel=$(field "$ev" note)
         case "$rel" in *.gpg) echo "The note of this event is encrypted: decrypt it first (Notes menu)."; return 1 ;; esac
         if [ -n "$rel" ] && [ -f "$DATA/$rel" ]; then note="$DATA/$rel"
         else
           note_create "$title" "$(field "$ev" date)" "$(field "$ev" category)" || return 1
           note="$NOTE"; set_field "$ev" note "${note#$DATA/}"
         fi ;;
      2) note_pick || return 1
         note="$PICK"; case "$note" in *.gpg) echo "That note is encrypted: decrypt it first (Notes menu)."; return 1 ;; esac
         title=$(field "$note" title) ;;
    esac
  fi
  if [ -n "$note" ]; then
    LAST_NOTE=""
    JB_EV="$ev" MIX_NOTE="$note" REC_TITLE="${title:-Meeting}" process_audio "$@" || return 1
    [ -n "$ev" ] && [ -n "$LAST_NOTE" ] && set_field "$ev" note "${LAST_NOTE#$DATA/}"
    return 0
  fi
  process_audio "$@"
}
# From the menu: link the meeting to an event of the selected day, or use a free title.
meeting_start() {
  local n=0 f
  while IFS= read -r f; do n=$((n+1)); done < <(event_files "${CUR:-$(today)}")
  if [ $n -gt 0 ] && confirm "Link it to an event of ${CUR:-$(today)}?"; then
    event_pick "${CUR:-$(today)}" && meeting_mix "$PICK"
  else meeting_mix; fi
}
