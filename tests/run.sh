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
echo "Temporary files: $T"
[ $FAIL = 0 ] && echo "ALL TESTS PASSED"
exit $FAIL
