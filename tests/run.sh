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
printf '#!/bin/bash\nout="${@: -1}"\ncase " $* " in *" pulse "*) trap '"'"'echo RIFF > "$out"; exit 0'"'"' TERM; sleep 60 & wait ;; *) echo conv > "$out" ;; esac\n' > "$T/fbin/ffmpeg"
printf '#!/bin/bash\necho "[00:00:01.000 --> 00:00:03.000]   hello team"\n' > "$T/fbin/whisper-cli"
printf '#!/bin/bash\necho "- my typed note" >> "$1"; sleep 1\n' > "$T/fbin/fakeeditor"
chmod +x "$T/fbin/"*; touch "$T/model.bin"
printf 'WHISPER_BIN=whisper-cli\nWHISPER_MODEL=%s\nEDITOR_CMD=fakeeditor\n' "$T/model.bin" > "$T/mixconf"
MIXNOTE=$(printf '\n\n1\ny\n\nn\n' | PATH="$T/fbin:$PATH" TCAL_CONFIG="$T/mixconf" "$BASH" ./tcal meeting 2>&1 | sed -n 's/.*Note saved: //p')
check "mix keeps typed notes" "my typed note" "$(cat "$TCAL_DATA/$MIXNOTE")"
check "mix has transcript" "Me: hello team" "$(cat "$TCAL_DATA/$MIXNOTE")"
git -C "$TCAL_DATA" init -q; git -C "$TCAL_DATA" config user.email t@example.com; git -C "$TCAL_DATA" config user.name test
t sync >/dev/null
t autocommit >/dev/null
echo | t add "Versioned" 2099-05-05 10:00 11:00 family >/dev/null
check "descriptive commit" "event(family): add 2099-05-05_100000_versioned" "$(git -C "$TCAL_DATA" log -1 --format=%s)"
check "clean tree" "[]" "[$(git -C "$TCAL_DATA" status --porcelain)]"
check "history" "event(family)" "$(printf '1\n' | t history)"
echo "Temporary files: $T"
[ $FAIL = 0 ] && echo "ALL TESTS PASSED"
exit $FAIL
