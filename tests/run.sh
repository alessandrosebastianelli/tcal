#!/usr/bin/env bash
# Automated tests. They only use a new temporary folder, never your data.
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d) || exit 1
export TCAL_DATA="$T/data" TCAL_CONFIG="$T/config" EXPORT_DIR="$T/export"
FAIL=0
t() { "$BASH" ./tcal "$@"; }
check() { # NAME EXPECTED-TEXT ACTUAL
  case "$3" in *"$2"*) echo "ok   $1" ;; *) echo "FAIL $1: expected '$2' in: $3"; FAIL=1 ;; esac
}
refute() { case "$3" in *"$2"*) echo "FAIL $1: unexpected '$2'"; FAIL=1 ;; *) echo "ok   $1" ;; esac; }
for f in tcal install.sh lib/*.sh; do "$BASH" -n "$f" || FAIL=1; done
check "leap day" "Tuesday 2028-02-29" "$(t day 2028-02-29)"
check "invalid date" "Invalid date" "$(t day 2027-02-29 2>&1)"
check "add event" "Saved:" "$(echo | t add "Secret meeting" 2099-03-02 10:00 11:00 work)"
check "overlap warning" "WARNING" "$(echo | t add "Other" 2099-03-02 10:30 11:30 family)"
check "list" "Secret meeting" "$(t list 2099-03-02)"
# hide/show calendars from the views (legend click) and text-only blocks
VT=$(cd "$T" && TCAL_HOME="$OLDPWD" "$BASH" -c '
  cd "$TCAL_HOME"
  for f in common theme anim date events views grid notes tasks crypto export stats extras slots trash repeat pick form import history menu remind voice sync gcal ui; do . lib/$f.sh; done
  mkdir -p "$DATA/.state"; theme_categories; IN_UI=1
  echo "A:$(event_list 2099-03-02 | wc -l | tr -d " ")"
  legend_toggle work; echo "H:$HIDE_CATS"; echo "B:$(event_list 2099-03-02 | grep -c Secret)"
  echo "C:$(grep -c "^HIDE_CATS" "$CONF")"
  echo "L:$(legend_at 2 "$(legend | sed $'"'"'s/\033\[[0-9;]*m//g'"'"')")"
  legend_toggle work; echo "D:[$HIDE_CATS]"; echo "E:$(event_list 2099-03-02 | grep -c Secret)"
  legend_solo family; echo "S:$HIDE_CATS"; legend_solo family; echo "R:[$HIDE_CATS]"
  GD=(2099-03-02); LO=540; HI=720; STEP=30; COLW=20; CELLS=(); grid_column 0 2099-03-02 6
  echo "G0:$(printf "%s" "${CELLS[2]}" | sed $'"'"'s/\033\[[0-9;]*m//g'"'"')"
  echo "G1:$(printf "%s" "${CELLS[3]}" | sed $'"'"'s/\033\[[0-9;]*m//g'"'"')"
' 2>&1)
check "list shows event" "B:0" "$VT"
check "hidden saved" "H:work" "$VT"
check "hidden in config" "C:1" "$VT"
check "legend click name" "L:work" "$VT"
check "toggle back" "D:[]" "$VT"
check "event visible again" "E:1" "$VT"
check "solo" "S:work" "$VT"
check "solo again shows all" "R:[]" "$VT"
check "block shows title" "G0: Secret" "$VT"
check "long title wraps" "G1: eting" "$VT"
refute "block has no time" "10:00-11:00" "$VT"
out=$(t slots 2099-03-02 txt </dev/null)
check "free before events" "Monday 2099-03-02: 09:00-10:00" "$out"
check "free around lunch" "11:30-13:00, 14:00-18:00" "$out"
refute "no titles shared" "Secret" "$(cat "$T"/export/availability/*.txt)"
t slots 2099-03-02 ics </dev/null >/dev/null
check "ics availability" "SUMMARY:Available" "$(cat "$T"/export/availability/*.ics)"
t export "$T/all.ics" >/dev/null
check "calendar export" "SUMMARY:Secret meeting" "$(cat "$T/all.ics")"
t note quick "remember the milk" >/dev/null
check "search" "remember the milk" "$(t search milk)"
mkdir -p "$TCAL_DATA/notes"; printf -- '---\ntitle: Old\ncategory: work\n---\n- [ ] migrate me\n' > "$TCAL_DATA/notes/2099-01-01_old.md"
check "migration and tasks" "2099-01-01/work/2099-01-01_old.md" "$(t tasks 2>&1)"
. lib/date.sh; . lib/repeat.sh
check "weekly repetition" "2099-03-04 2099-03-09" "$(occurrences 2099-03-02 weekly mon,wed 2099-03-09 | tr '\n' ' ')"
check "monthly skips short months" "2099-03-31 2099-05-31" "$(occurrences 2099-01-31 monthly "" 2099-05-31 | tr '\n' ' ')"
printf 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:abc\r\nSUMMARY:Invited\\, talk\r\nDTSTART:20990401T100000\r\nDTEND:20990401T110000\r\nBEGIN:VALARM\r\nSUMMARY:no\r\nEND:VALARM\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n' > "$T/in.ics"
check "ics import" "Imported 1 events" "$(t import "$T/in.ics" work)"
check "ics duplicate" "skipped 1" "$(t import "$T/in.ics" work)"
check "imported event" "10:00:00-11:00:00" "$(t list 2099-04-01)"
check "imported title" "Invited, talk" "$(t list 2099-04-01)"
echo "- talk with @maria about #quantum" >> "$TCAL_DATA/notes/2099-01-01/work/2099-01-01_old.md"
check "people" "@maria" "$(t people </dev/null)"
check "tags" "#quantum" "$(t tags </dev/null)"
printf '1\ny\n' | { printf '2099-04-01\n'; cat; } >/dev/null
printf '2099-04-01\n1\ny\n' | t delete >/dev/null
check "delete to trash" "No events" "$(t list 2099-04-01)"
printf '1\n' | t restore >/dev/null
check "restore" "Invited" "$(t list 2099-04-01)"
# GNOME calendars (read only): a fake local calendar with a weekly series, an exception and a single event
mkdir -p "$T/gsrc" "$T/glocal/system"
printf '[Data Source]\nDisplayName=Personal\n[Calendar]\nBackendName=local\n' > "$T/gsrc/system-calendar.source"
printf 'BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:w1\nSUMMARY:Weekly sync\nDTSTART:20990105T100000\nDTEND:20990105T110000\nRRULE:FREQ=WEEKLY;BYDAY=MO;COUNT=3\nEXDATE:20990112T100000\nEND:VEVENT\nBEGIN:VEVENT\nUID:s1\nSUMMARY:Lunch\nDTSTART:20990106T120000\nDTEND:20990106T130000\nEND:VEVENT\nEND:VCALENDAR\n' > "$T/glocal/system/calendar.ics"
export GCAL_SOURCES="$T/gsrc" GCAL_LOCAL="$T/glocal" GCAL_CACHE="$T/gcache" GCAL_MAP="system-calendar=family" GCAL_PAST_DAYS=40000 GCAL_FUTURE_DAYS=40000
check "gnome calendar import" "3 new" "$(t gcal sync)"
check "gnome series" "2099-01-19" "$(t list 2099-01-19)"
refute "gnome exdate" "Weekly sync" "$(t list 2099-01-12)"
check "gnome single" "[family] Lunch" "$(t list 2099-01-06)"
check "gnome idempotent" "0 new, 0 updated" "$(t gcal sync)"
refute "gnome not exported" "Weekly sync" "$(t export "$T/g.ics" >/dev/null; cat "$T/g.ics")"
unset GCAL_MAP
# Meeting mix with fake ffmpeg, whisper and editor: notes + transcript end up in the same note
mkdir -p "$T/fbin"
printf '#!/bin/bash\nout="${@: -1}"\ncase " $* " in *volumedetect*) echo "max_volume: -20.0 dB" >&2; exit 0 ;; esac\ncase " $* " in *" dshow "*) read -r -n1 -t 60 _; echo RIFF > "$out"; exit 0 ;; esac\ncase " $* " in *" pulse "*|*" avfoundation "*) trap '"'"'echo RIFF > "$out"; exit 0'"'"' TERM; sleep 60 & wait ;; *) echo conv > "$out" ;; esac\n' > "$T/fbin/ffmpeg"
printf '#!/bin/bash\necho "[00:00:01.000 --> 00:00:03.000]   hello team"\n' > "$T/fbin/whisper-cli"
printf '#!/bin/bash\necho "- my typed note" >> "$1"; sleep 1\n' > "$T/fbin/fakeeditor"
chmod +x "$T/fbin/"*; touch "$T/model.bin"
printf 'WHISPER_BIN=whisper-cli\nWHISPER_MODEL=%s\nEDITOR_CMD=fakeeditor\nMIC_DEVICE=fakemic\nSYSTEM_DEVICE=fakesys\nPROCESS_BG=no\n' "$T/model.bin" > "$T/mixconf"
# model menus, summary context, Windows device menus (all with fakes)
mkdir -p "$T/mbin" "$T/wbin"
cat > "$T/mbin/ollama" <<'E'
#!/bin/bash
case "$1" in
  list) printf 'NAME ID SIZE MODIFIED\nqwen2.5:1.5b abc 1GB now\n' ;;
  create) echo "$*" >> "$MLOG"; cat "$4" >> "$MLOG" ;;
  pull) echo "pull $2" >> "$MLOG" ;;
  run) echo "run $2" >> "$MLOG"; cat > "$MLOG.in"; echo "### Summary fake" ;;
esac
E
printf '#!/bin/bash\nout=""; while [ $# -gt 0 ]; do [ "$1" = -o ] && { out="$2"; shift; }; shift; done; echo MODEL > "$out"\n' > "$T/mbin/curl"
chmod +x "$T/mbin/"*
MM=$(cd "$T" && TCAL_HOME="$OLDPWD" MLOG="$T/mlog" PATH="$T/mbin:$PATH" TCAL_CONFIG="$T/mconf" "$BASH" -c '
  cd "$TCAL_HOME"; for f in common theme anim date events views grid notes tasks crypto export stats extras slots trash repeat pick form import history menu remind voice sync gcal ui; do . lib/$f.sh; done
  WHISPER_MODEL="$T/wm/ggml-base.bin"; export T="'"$T"'"; WHISPER_MODEL="$T/wm/ggml-base.bin"
  whisper_menu <<< $'"'"'5\ny'"'"' >/dev/null; echo "W:$WHISPER_MODEL"; ls "$T/wm"
  ollama_menu <<< $'"'"'3\ny'"'"' >/dev/null; echo "O:$OLLAMA_MODEL"
  echo "N:$(ollama_ctx_model qwen2.5:7b)"
  printf "short transcript\n" | ollama run x >/dev/null
' 2>&1)
check "whisper model chosen" "W:$T/wm/ggml-large-v3-turbo-q5_0.bin" "$MM"
check "whisper model downloaded" "ggml-large-v3-turbo-q5_0.bin" "$MM"
check "ollama model pulled" "pull llama3.2:3b" "$(cat "$T/mlog")"
check "ollama model saved" "O:llama3.2:3b" "$MM"
check "big context copy" "PARAMETER num_ctx 16384" "$(cat "$T/mlog")"
check "context copy name" "N:tcal-ctx-qwen2.5-7b" "$MM"
cat > "$T/wbin/uname" <<'E'
#!/bin/bash
echo MINGW64_NT
E
printf '#!/bin/bash\ncat >&2 <<X\n[in#0 @ 0x1] "Microphone (Trust)" (audio)\n[in#0 @ 0x1] "Stereo Mix (Realtek)" (audio)\nX\n' > "$T/wbin/ffmpeg"
chmod +x "$T/wbin/"*
WM=$(cd "$T" && TCAL_HOME="$OLDPWD" PATH="$T/wbin:$PATH" TCAL_CONFIG="$T/wconf" "$BASH" -c '
  cd "$TCAL_HOME"; for f in common theme anim date events views grid notes tasks crypto export stats extras slots trash repeat pick form import history menu remind voice sync gcal ui; do . lib/$f.sh; done
  pick_mic <<< 1 >/dev/null; echo "M:$MIC_NOW"
  pick_sys <<< 2 >/dev/null; echo "S:$SYS_NOW"
  pick_sys <<< "" >/dev/null; echo "S2:$SYS_NOW"
  pick_sys <<< 1 >/dev/null; echo "S3:[$SYS_NOW]"
  pick_sys <<< 0 >/dev/null; echo "S4:[$SYS_NOW]"
' 2>&1)
check "windows mic menu" "M:Microphone (Trust)" "$WM"
check "windows system menu" "S:Stereo Mix (Realtek)" "$WM"
check "system device remembered" "S2:Stereo Mix (Realtek)" "$WM"
check "same device refused" "S3:[]" "$WM"
check "none option" "S4:[]" "$WM"
# Windows-style stop: ffmpeg gets "q" on stdin, nothing is left running, the audio test reports levels
mkdir -p "$T/w2"
cp "$T/wbin/uname" "$T/w2/uname"
cat > "$T/w2/ffmpeg" <<'E'
#!/bin/bash
out="${@: -1}"
case " $* " in *volumedetect*) echo "max_volume: -20.0 dB" >&2; exit 0 ;; esac
echo RIFF > "$out"; while IFS= read -r -n1 k; do [ "$k" = q ] && exit 0; done
E
chmod +x "$T/w2/"*
AT=$(cd "$T" && TCAL_HOME="$OLDPWD" PATH="$T/w2:$PATH" TCAL_CONFIG="$T/w2conf" MIC_DEVICE=mic SYSTEM_DEVICE=sys TMPDIR="$T" "$BASH" -c '
  cd "$TCAL_HOME"; for f in common theme anim date events views grid notes tasks crypto export stats extras slots trash repeat pick form import history menu remind voice sync gcal ui; do . lib/$f.sh; done
  audio_test
  echo "left:$(pgrep -f "[b]ash [^ ]*w2/ffmpeg " | wc -l | tr -d " ")"; echo "ctl:$(ls "$TMPDIR" | grep -c "tcal-audiotest")"
' 2>&1)
check "audio test mic ok" "Microphone: OK (-20.0 dB)" "$AT"
check "audio test others ok" "Others (system audio): OK" "$AT"
check "no ffmpeg left" "left:0" "$AT"
check "temp files removed" "ctl:0" "$AT"
# Obsidian vault mode: layout, tags, hub notes, no Git, migration of existing data
printf 'VAULT_DIR=%s\nEDITOR_CMD=true\n' "$T/vault" > "$T/vconf"
vt() { env -u TCAL_DATA TCAL_CONFIG="$T/vconf" "$BASH" ./tcal "$@"; }
printf 'Weekly sync\nwork\n5\nn\n' | vt note new >/dev/null 2>&1
VN=$(find "$T"/vault/TCAL/WORK/meeting-notes -name "*_weekly-sync.md" 2>/dev/null | head -n1)
VD=${VN%/*}; VDATE=$(basename "$VN"); VDATE=${VDATE:0:10}
check "vault note by calendar and template" "meeting-notes" "$VN"
check "note in year/month/day" "meeting-notes/${VDATE:0:4}/${VDATE:5:2}/${VDATE:8:2}/" "$VN"
check "vault tags" "#tcal #tcal/work #tcal/work/meeting-notes" "$(cat "$VN" 2>/dev/null)"
check "note links its day hub" "Up: [[TCAL/WORK/meeting-notes/${VDATE:0:4}/${VDATE:5:2}/${VDATE:8:2}/WORK-meeting-notes-${VDATE:0:4}-${VDATE:5:2}-${VDATE:8:2}|WORK-meeting-notes-${VDATE:0:4}-${VDATE:5:2}-${VDATE:8:2}]]" "$(cat "$VN" 2>/dev/null)"
check "day hub lists the note" "[[$(basename "${VN%.md}")]]" "$(cat "$VD/WORK-meeting-notes-${VDATE:0:4}-${VDATE:5:2}-${VDATE:8:2}.md" 2>/dev/null)"
check "year hub links the month" "WORK-meeting-notes-${VDATE:0:4}-${VDATE:5:2}" "$(cat "$T/vault/TCAL/WORK/meeting-notes/${VDATE:0:4}/WORK-meeting-notes-${VDATE:0:4}.md" 2>/dev/null)"
check "calendar hub links the folder" "[[TCAL/WORK/meeting-notes/WORK-meeting-notes|WORK-meeting-notes]]" "$(cat "$T/vault/TCAL/WORK/WORK.md" 2>/dev/null)"
check "folder hub links up" "Up: [[TCAL/WORK/WORK|WORK]]" "$(cat "$T/vault/TCAL/WORK/meeting-notes/WORK-meeting-notes.md" 2>/dev/null)"
check "top hub links calendar" "[[TCAL/WORK/WORK|WORK]]" "$(cat "$T/vault/TCAL/TCAL.md" 2>/dev/null)"
check "search finds vault notes" "Agenda" "$(vt search Agenda)"
vt note quick "vault quick" >/dev/null
check "quick note goes to INBOX" "vault quick" "$(find "$T"/vault/TCAL/INBOX/quick -name "*_quick.md" -exec cat {} + 2>/dev/null)"
[ ! -d "$T/vault/TCAL/.git" ] && echo "ok   vault has no own git" || { echo "FAIL vault has no own git"; FAIL=1; }
check "sync explains vault mode" "not a Git repository" "$(vt sync 2>&1)"
# events in the vault: calendar/events/year/month/day, tags, hubs at every level, moved when the calendar changes
echo | vt add "Vault ev" 2099-03-02 10:00 11:00 work >/dev/null 2>&1
VE="$T/vault/TCAL/WORK/events/2099/03/02/2099-03-02_100000_vault-ev.md"
check "event in calendar/year/month/day" "Vault ev" "$(cat "$VE" 2>/dev/null)"
check "event tags" "#tcal #tcal/work #tcal/work/events" "$(cat "$VE" 2>/dev/null)"
check "event links its day hub" "Up: [[TCAL/WORK/events/2099/03/02/WORK-events-2099-03-02|WORK-events-2099-03-02]]" "$(cat "$VE" 2>/dev/null)"
check "day hub lists the event" "[[2099-03-02_100000_vault-ev]]" "$(cat "$T/vault/TCAL/WORK/events/2099/03/02/WORK-events-2099-03-02.md" 2>/dev/null)"
check "month hub links the day" "[[TCAL/WORK/events/2099/03/02/WORK-events-2099-03-02|WORK-events-2099-03-02]]" "$(cat "$T/vault/TCAL/WORK/events/2099/03/WORK-events-2099-03.md" 2>/dev/null)"
check "calendar hub links events hub" "WORK-events" "$(cat "$T/vault/TCAL/WORK/WORK.md" 2>/dev/null)"
check "events found in the vault" "Vault ev" "$(vt list 2099-03-02)"
echo | vt add "Mover" 2099-03-03 09:00 10:00 personal >/dev/null 2>&1
MV=$(ls "$T"/vault/TCAL/PERSONAL/events/2099/03/03/*mover.md 2>/dev/null | head -n1)
check "event of another calendar" "Mover" "$(cat "$MV" 2>/dev/null)"
sed 's/^category: personal/category: family/' "$MV" > "$MV.tmp" && mv "$MV.tmp" "$MV"
vt list 2099-03-03 >/dev/null 2>&1
check "event moves with its calendar" "Mover" "$(cat "$T"/vault/TCAL/FAMILY/events/2099/03/03/*mover.md 2>/dev/null)"
check "old calendar tags replaced" "#tcal/family/events" "$(cat "$T"/vault/TCAL/FAMILY/events/2099/03/03/*mover.md 2>/dev/null)"
[ ! -e "$T/vault/TCAL/PERSONAL/events/2099/03/03" ] && echo "ok   emptied day folder and hub removed" || { echo "FAIL emptied day folder removed"; FAIL=1; }
refute "parent hub forgets the removed day" "WORK-events-2099-03-03" "$(cat "$T/vault/TCAL/PERSONAL/events/2099/03/PERSONAL-events-2099-03.md" 2>/dev/null)"
# an event linked to a note follows it when the note moves
echo | vt add "Linker" 2097-01-02 10:00 11:00 work >/dev/null 2>&1
LE=$(find "$T/vault/TCAL/WORK/events/2097" -name '*linker.md' | head -n1)
sed "s|^note:.*|note: WORK/meeting-notes/2097-01-02_linked.md|" "$LE" > "$LE.tmp" && mv "$LE.tmp" "$LE"
LN="$T/vault/TCAL/WORK/meeting-notes/2097-01-02_linked.md"
printf -- '---\ntitle: Linked\ndate: 2097-01-02\ncategory: work\n---\n\nx\n' > "$LN"
vt list 2097-01-02 >/dev/null 2>&1
check "event note link follows the moved note" "note: WORK/meeting-notes/2097/01/02/2097-01-02_linked.md" "$(cat "$LE" 2>/dev/null)"
refute "no events folder at the top" "events" "$(ls "$T/vault/TCAL" | tr '\n' ' ' | sed 's/WORK.*//')"
vt vault rebuild >/dev/null 2>&1
check "rebuild keeps the links" "Up: [[TCAL/WORK/events/2099/03/02/WORK-events-2099-03-02|WORK-events-2099-03-02]]" "$(cat "$VE" 2>/dev/null)"
[ "$(grep -c '^#tcal ' "$VE")" = 1 ] && echo "ok   rebuild does not duplicate tags" || { echo "FAIL rebuild duplicates tags"; FAIL=1; }
# a note out of place goes back to calendar/kind/year/month/day and the event link follows
MISPL="$T/vault/TCAL/WORK/meeting-notes/2098-05-06_misplaced.md"
printf -- '---\ntitle: Misplaced\ndate: 2098-05-06\ncategory: work\n---\n\nbody\n' > "$MISPL"
vt list 2098-05-06 >/dev/null 2>&1
check "misplaced note moved" "Misplaced" "$(cat "$T"/vault/TCAL/WORK/meeting-notes/2098/05/06/2098-05-06_misplaced.md 2>/dev/null)"
check "moved note tagged" "#tcal/work/meeting-notes" "$(cat "$T"/vault/TCAL/WORK/meeting-notes/2098/05/06/2098-05-06_misplaced.md 2>/dev/null)"
[ ! -e "$MISPL" ] && echo "ok   old note path empty" || { echo "FAIL old note path empty"; FAIL=1; }
# bash 3.2 (macOS) reads a non-ASCII character right after $name as part of the name: always write ${name}
BADVAR=$(grep -nP '\$[A-Za-z_][A-Za-z0-9_]*[^\x00-\x7F]' lib/*.sh tcal install.sh 2>/dev/null)
[ -z "$BADVAR" ] && echo "ok   no \$name followed by a non-ASCII character" || { echo "FAIL \$name followed by non-ASCII (bash 3.2): $BADVAR"; FAIL=1; }
check "calendar folders exist at once" "title: PERSONAL" "$(cat "$T/vault/TCAL/PERSONAL/PERSONAL.md" 2>/dev/null)"
check "top hub lists every calendar" "[[TCAL/FAMILY/FAMILY|FAMILY]]" "$(cat "$T/vault/TCAL/TCAL.md" 2>/dev/null)"
printf 'a\nclients\n35\n' | vt categories >/dev/null 2>&1
check "new calendar gets folder and hub" "# CLIENTS" "$(cat "$T/vault/TCAL/CLIENTS/CLIENTS.md" 2>/dev/null)"
check "new calendar linked up" "Up: [[TCAL/TCAL|TCAL]]" "$(cat "$T/vault/TCAL/CLIENTS/CLIENTS.md" 2>/dev/null)"
printf 'r\nclients\nacme\n' | vt categories >/dev/null 2>&1
check "renamed calendar hub" "title: ACME" "$(cat "$T/vault/TCAL/ACME/ACME.md" 2>/dev/null)"
check "renamed calendar linked" "[[TCAL/ACME/ACME|ACME]]" "$(cat "$T/vault/TCAL/TCAL.md" 2>/dev/null)"
[ ! -d "$T/vault/TCAL/CLIENTS" ] && echo "ok   old calendar folder gone" || { echo "FAIL old calendar folder gone"; FAIL=1; }
# migration of a normal data folder
OLD="$T/olddata"; printf 'EDITOR_CMD=true\n' > "$T/oconf"
echo | TCAL_DATA="$OLD" TCAL_CONFIG="$T/oconf" "$BASH" ./tcal add "Mig ev" 2099-04-01 10:00 11:00 work >/dev/null
printf 'Old note\nwork\n5\nn\n' | TCAL_DATA="$OLD" TCAL_CONFIG="$T/oconf" "$BASH" ./tcal note new >/dev/null 2>&1
echo y | TCAL_DATA="$OLD" TCAL_CONFIG="$T/oconf" "$BASH" ./tcal vault "$T/vault2" >/dev/null 2>&1
check "migrated config" "VAULT_DIR" "$(cat "$T/oconf")"
check "migrated event" "Mig ev" "$(cat "$T"/vault2/TCAL/WORK/events/2099/04/01/*.md 2>/dev/null)"
check "migrated note" "Old note" "$(find "$T"/vault2/TCAL/WORK/notes -name "*_old-note.md" -exec cat {} + 2>/dev/null)"
MIXNOTE=$(printf '\n\n1\ny\n\nn\n' | PATH="$T/fbin:$PATH" TCAL_CONFIG="$T/mixconf" "$BASH" ./tcal meeting 2>&1 | sed -n 's/.*Note saved: //p')
check "mix keeps typed notes" "my typed note" "$(cat "$TCAL_DATA/$MIXNOTE")"
check "mix has transcript" "Me: hello team" "$(cat "$TCAL_DATA/$MIXNOTE")"
AUD=$(find "$TCAL_DATA/audio" -name mic.ogg 2>/dev/null | head -n1)
check "recording folder is named with date, time and title" "_meeting/mic.ogg" "$AUD"
check "note points to its audio folder" "audio: audio/" "$(cat "$TCAL_DATA/$MIXNOTE" 2>/dev/null)"
# tcal process asks where the transcript goes: here, an existing note
mkdir -p "$TCAL_DATA/notes/2100-01-01/work"
printf -- '---\ntitle: Attach test\ndate: 2100-01-01\ncategory: work\n---\n\nmy own words\n' > "$TCAL_DATA/notes/2100-01-01/work/2100-01-01_attach-test.md"
echo x > "$T/a.wav"
printf '2\n1\nit\nn\nn\nn\n' | PATH="$T/fbin:$PATH" TCAL_CONFIG="$T/mixconf" "$BASH" ./tcal process "$T/a.wav" >/dev/null 2>&1
ATT=$(cat "$TCAL_DATA/notes/2100-01-01/work/2100-01-01_attach-test.md")
check "process keeps the note text" "my own words" "$ATT"
check "process adds the transcript to the chosen note" "Me: hello team" "$ATT"
# tcal summarize: summary added once to a note that has a transcript (fake ollama)
printf '#!/bin/bash\ncase "$1" in list) echo "NAME ID SIZE"; echo "qwen2.5:1.5b x 1GB" ;; create) exit 0 ;; run) cat >/dev/null; echo "### Summary fake" ;; esac\n' > "$T/fbin/ollama"; chmod +x "$T/fbin/ollama"
SN="$TCAL_DATA/notes/2100-01-01/work/2100-01-01_attach-test.md"
for _ in 1 2; do PATH="$T/fbin:$PATH" OLLAMA_MODEL=qwen2.5:1.5b TCAL_CONFIG="$T/mixconf" "$BASH" ./tcal summarize "$SN" >/dev/null 2>&1; done
SNC=$(cat "$SN")
check "summarize adds the summary" "### Summary fake" "$SNC"
check "summarize keeps the transcript" "Me: hello team" "$SNC"
[ "$(grep -c '^## AI Summary' "$SN")" = 1 ] && echo "ok   summarize twice keeps one summary" || { echo "FAIL summarize twice duplicates the summary"; FAIL=1; }
# the Ollama server is started when it is not running
mkdir -p "$T/obin"; export OFLAG="$T/ollama.up"; rm -f "$OFLAG"
printf '#!/bin/bash\ncase "$1" in list) [ -f "$OFLAG" ] || exit 1; echo "NAME ID SIZE"; echo "qwen2.5:1.5b x 1GB" ;; serve) touch "$OFLAG"; sleep 4 ;; create) exit 0 ;; run) cat >/dev/null; echo "### Summary autostart" ;; esac\n' > "$T/obin/ollama"; chmod +x "$T/obin/ollama"
PATH="$T/obin:$PATH" OLLAMA_START="ollama serve" OLLAMA_MODEL=qwen2.5:1.5b TCAL_CONFIG="$T/mixconf" "$BASH" ./tcal summarize "$SN" >/dev/null 2>&1
check "summarize starts the Ollama server" "### Summary autostart" "$(cat "$SN")"
PATH="$T/fbin:$PATH" OLLAMA_MODEL=missing:1b TCAL_CONFIG="$T/mixconf" "$BASH" ./tcal summarize "$SN" 2>&1 | grep -q "not installed" && echo "ok   summarize explains a missing model" || { echo "FAIL summarize missing model message"; FAIL=1; }
git -C "$TCAL_DATA" init -q; git -C "$TCAL_DATA" config user.email t@example.com; git -C "$TCAL_DATA" config user.name test
t sync >/dev/null
t autocommit >/dev/null
echo | t add "Versioned" 2099-05-05 10:00 11:00 family >/dev/null
check "descriptive commit" "event(family): add 2099-05-05_100000_versioned" "$(git -C "$TCAL_DATA" log -1 --format=%s)"
check "clean tree" "[]" "[$(git -C "$TCAL_DATA" status --porcelain)]"
check "history" "event(family)" "$(printf '1\n' | t history)"
# Regression: files of a recording in progress (STAMP.mic.wav inside its STAMP folder) must never be moved
RD="$TCAL_DATA/audio/2099/01/01/2099-01-01_120000"; mkdir -p "$RD"; echo wav > "$RD/2099-01-01_120000.mic.wav"
echo ogg > "$TCAL_DATA/audio/2099-01-02_130000.mic.ogg"
t list >/dev/null 2>&1
[ -f "$RD/2099-01-01_120000.mic.wav" ] && echo "ok   recording in progress not moved" || { echo "FAIL recording in progress not moved"; FAIL=1; }
# Background processing: questions first, work in a detached job, status file, note and audio folder at the end
cp "$T/mixconf" "$T/bgconf"; echo "PROCESS_BG=yes" >> "$T/bgconf"
BGOUT=$(printf '\nBg test\nit\nn\nn\n' | PATH="$T/fbin:$PATH" TCAL_CONFIG="$T/bgconf" "$BASH" ./tcal process "$T/a.wav" 2>&1)
check "background job starts" "background" "$BGOUT"
for _ in $(seq 1 40); do ls "$TCAL_DATA"/.state/jobs/*.status >/dev/null 2>&1 && [ "$(head -n1 "$TCAL_DATA"/.state/jobs/*.status 2>/dev/null | grep -c done)" -ge 1 ] && break; sleep 1; done
check "background job finished" "done" "$(cat "$TCAL_DATA"/.state/jobs/*.status 2>/dev/null)"
check "background note has the transcript" "Me: hello team" "$(find "$TCAL_DATA" -name '*_bg-test.md' -exec cat {} + 2>/dev/null)"
check "background audio folder" "_bg-test/mic.ogg" "$(find "$TCAL_DATA/audio" -name mic.ogg 2>/dev/null)"
check "jobs command shows it" "Bg test" "$(TCAL_CONFIG="$T/bgconf" "$BASH" ./tcal jobs 2>&1)"
# Auto sync: pull on open, push on close (own Git repository, only the data folder)
AD="$T/asdata"; AC0="$T/asconf"; RM="$T/autoremote"; printf 'REMIND_DEFAULT=15\n' > "$AC0"
git init -q --bare -b main "$RM" 2>/dev/null || git init -q --bare "$RM"
echo | TCAL_DATA="$AD" TCAL_CONFIG="$AC0" "$BASH" ./tcal add "Pushed on close" 2099-07-01 10:00 11:00 work >/dev/null
TCAL_DATA="$AD" TCAL_CONFIG="$AC0" "$BASH" ./tcal sync-setup <<< "$RM" >/dev/null 2>&1
AUTOS='cd "$TCAL_HOME"; for f in common theme anim date events views grid notes tasks crypto export stats extras slots trash repeat pick form import history menu remind voice sync gcal ui; do . lib/$f.sh; done'
TCAL_DATA="$AD" TCAL_CONFIG="$AC0" TCAL_HOME="$PWD" "$BASH" -c "$AUTOS; auto_push" >/dev/null 2>&1
check "auto push on close" "pushed-on-close" "$(git -C "$RM" ls-tree -r --name-only main 2>/dev/null)"
AC="$T/autoclone"; git clone -q "$RM" "$AC" 2>/dev/null; echo x > "$AC/from-other-pc.txt"
git -C "$AC" add -A; git -C "$AC" -c user.email=a@b -c user.name=t commit -qm other; git -C "$AC" push -q origin HEAD:main 2>/dev/null
TCAL_DATA="$AD" TCAL_CONFIG="$AC0" TCAL_HOME="$PWD" "$BASH" -c "$AUTOS; auto_pull" >/dev/null 2>&1
[ -f "$AD/from-other-pc.txt" ] && echo "ok   auto pull on open" || { echo "FAIL auto pull on open"; FAIL=1; }
# Vault under its own Git (like the Obsidian Git plugin): tcal syncs that repository, with an empty nested one removed
VR="$T/vremote"; VG="$T/vgit"; VC="$T/vgconf"; git init -q --bare -b main "$VR" 2>/dev/null || git init -q --bare "$VR"
mkdir -p "$VG/TCAL" "$VG/CODE"; git -C "$VG" init -q -b main 2>/dev/null || git -C "$VG" init -q; git -C "$VG" remote add origin "$VR"
echo code > "$VG/CODE/a.txt"; git -C "$VG" add -A; git -C "$VG" -c user.email=a@b -c user.name=t commit -qm "vault backup"; git -C "$VG" push -q origin HEAD:main
git -C "$VG/TCAL" init -q; printf 'REMIND_DEFAULT=15\nVAULT_DIR=%s\nAUTO_SYNC=1\n' "$VG" > "$VC"
echo | TCAL_DATA="$VG/TCAL" TCAL_CONFIG="$VC" "$BASH" ./tcal add "Vault synced" 2099-08-01 10:00 11:00 work >/dev/null 2>&1
TCAL_DATA="$VG/TCAL" TCAL_CONFIG="$VC" "$BASH" ./tcal sync-setup >/dev/null 2>&1
[ ! -d "$VG/TCAL/.git" ] && echo "ok   empty nested repository removed" || { echo "FAIL empty nested repository removed"; FAIL=1; }
echo "dirty" > "$VG/CODE/a.txt"
TCAL_DATA="$VG/TCAL" TCAL_CONFIG="$VC" TCAL_HOME="$PWD" "$BASH" -c "$AUTOS; auto_pull; auto_push" >/dev/null 2>&1
check "vault event pushed to the vault repository" "TCAL/WORK/events/2099/08/01/2099-08-01_100000_vault-synced.md" "$(git -C "$VR" ls-tree -r --name-only main 2>/dev/null)"
check "other vault files left alone" "dirty" "$(cat "$VG/CODE/a.txt")"
echo "Temporary files: $T"
[ $FAIL = 0 ] && echo "ALL TESTS PASSED"
exit $FAIL
