# Background processing of recordings: queue, progress bar in the interface, notification when done.
jobs_dir() { echo "$DATA/.state/jobs"; }
# job_status_set STATE STAGE PERCENT: STATE is queued|running|done|failed (file written by the job, read by the interface).
job_status_set() {
  [ -n "${JOB_STATUS:-}" ] || return 0
  printf '%s\n%s\n%s\n%s\n%s\n%s\n' "$1" "$2" "$3" "${JOB_TITLE:-}" "$$" "$(date +%s)" > "$JOB_STATUS.tmp" && mv -f "$JOB_STATUS.tmp" "$JOB_STATUS"
}
# job_read FILE -> JS_STATE JS_STAGE JS_PCT JS_TITLE JS_PID JS_TIME
job_read() { { read -r JS_STATE; read -r JS_STAGE; read -r JS_PCT; read -r JS_TITLE; read -r JS_PID; read -r JS_TIME; } < "$1"; }
jobs_running() {
  local f; for f in "$(jobs_dir)"/*.status; do
    [ -f "$f" ] || continue
    job_read "$f"
    case "$JS_STATE" in queued|running) kill -0 "$JS_PID" 2>/dev/null && return 0 ;; esac
  done
  return 1
}
# Lines for the interface: one per job. Finished jobs disappear after a while.
jobs_bar() {
  local f now filled bar i
  now=$(date +%s)
  for f in "$(jobs_dir)"/*.status; do
    [ -f "$f" ] || continue
    job_read "$f"
    case "$JS_STATE" in queued|running) kill -0 "$JS_PID" 2>/dev/null || { JS_STATE=failed; JS_STAGE="interrupted"; } ;; esac
    case "$JS_STATE" in
      done) [ $((now-${JS_TIME:-0})) -gt 120 ] && { rm -f "$f" "${f%.status}.log"; continue; }
            printf '\033[38;5;114m  ✔ %s: note ready\033[0m\n' "$JS_TITLE" ;;
      failed) [ $((now-${JS_TIME:-0})) -gt 600 ] && { rm -f "$f"; continue; }
            printf '\033[38;5;203m  ✘ %s: %s (log: %s)\033[0m\n' "$JS_TITLE" "$JS_STAGE" "${f%.status}.log" ;;
      queued) printf '\033[38;5;103m  … %s: waiting for the previous job\033[0m\n' "$JS_TITLE" ;;
      *) filled=$(( ${JS_PCT:-0} * 20 / 100 )); bar=""
         for ((i=0;i<20;i++)); do if [ $i -lt $filled ]; then bar="${bar}█"; else bar="${bar}░"; fi; done
         printf '\033[38;5;215m  ▶ %s %s%% [%s] %s\033[0m\n' "$JS_STAGE" "${JS_PCT:-0}" "$bar" "$JS_TITLE" ;;
    esac
  done
}
jobs_sig() { cat "$(jobs_dir)"/*.status 2>/dev/null | cksum; }
jobs_cmd() { local out; out=$(jobs_bar | sed $'s/\033\\[[0-9;]*m//g'); echo "${out:-No background jobs.}"; }
job_lock() {
  local d; d="$(jobs_dir)/lock"
  until mkdir "$d" 2>/dev/null; do
    if [ -f "$d/pid" ] && ! kill -0 "$(cat "$d/pid")" 2>/dev/null; then rm -rf "$d"; continue; fi
    sleep 3
  done
  echo $$ > "$d/pid"; JOB_HOLD=1
}
job_unlock() { [ -n "${JOB_HOLD:-}" ] && rm -rf "$(jobs_dir)/lock"; JOB_HOLD=""; return 0; }
# Start the work for the answers already collected (JB_*), detached from this terminal.
job_spawn() {
  local id jd jf f
  jd=$(jobs_dir); mkdir -p "$jd"; id="$(date +%Y%m%d_%H%M%S)_$$"; jf="$jd/$id.job"
  {
    printf 'JB_TITLE=%q\nJB_LANG=%q\nJB_SECRET=%q\nJB_SUMMARY=%q\nJB_EV=%q\n' "$JB_TITLE" "$JB_LANG" "$JB_SECRET" "$JB_SUMMARY" "${JB_EV:-}"
    printf 'MIX_NOTE=%q\nREC_TITLE=%q\nREC_CAT=%q\n' "${MIX_NOTE:-}" "${REC_TITLE:-}" "${REC_CAT:-}"
    printf 'JB_FILES=('; for f in "$@"; do printf '%q ' "$f"; done; printf ')\n'
  } > "$jf"
  # the passphrase goes only through the environment of the new process, never into a file
  TCAL_JOB_PASS="${PASS:-}" TMPDIR="${ORIG_TMPDIR:-/tmp}" nohup bash "$TCAL_HOME/tcal" job "$jf" > "$jd/$id.log" 2>&1 &
  printf 'queued\nStarting\n0\n%s\n%s\n%s\n' "$JB_TITLE" "$!" "$(date +%s)" > "$jd/$id.status"
}
# tcal job FILE: run a queued job (internal).
job_cmd() {
  local jf="$1" jd id
  [ -f "$jf" ] || return 1
  jd=$(dirname "$jf"); id=$(basename "$jf" .job)
  . "$jf"
  PASS="${TCAL_JOB_PASS:-}"; unset TCAL_JOB_PASS
  JOB_STATUS="$jd/$id.status"; JOB_TITLE="$JB_TITLE"
  trap 'job_unlock; cleanup' EXIT
  job_status_set queued "Waiting" 0
  job_lock
  job_status_set running "Starting" 1
  JOB_ERR=""
  if process_run "${JB_FILES[@]}"; then
    job_status_set done "Note ready" 100
    notify "tcal: transcript ready" "$JB_TITLE" >/dev/null 2>&1
  else
    job_status_set failed "${JOB_ERR:-failed}" 0
    notify "tcal: processing failed" "$JB_TITLE: ${JOB_ERR:-see the log}" >/dev/null 2>&1
  fi
  rm -f "$jf"
}
