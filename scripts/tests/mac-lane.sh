#!/usr/bin/env bash
# Offline test of what `rebuild` says of CI's Mac lane (scripts/lib/mac-lane.sh),
# against a curl that answers the runs API from $answer.
# Usage: mac-lane.sh <path to lib/mac-lane.sh>
set -euo pipefail

# shellcheck source=SCRIPTDIR/../lib/mac-lane.sh
. "$1"

answer=
asked="$(mktemp)"
trap 'rm -f "$asked"' EXIT
curl() {
  printf '%s\n' "$*" >"$asked"
  [[ -n "$answer" ]] || return 22
  printf '%s' "$answer"
}
# expect <what mac_lane_report prints> <the runs the API lists, or empty when it cannot be read>
expect() {
  local got
  answer="$2"
  got="$(mac_lane_report c0ffee)"
  [[ "$got" == "$1" ]] || {
    printf 'FAIL: for %s\n  expected: %s\n  got:      %s\n' "$2" "$1" "$got" >&2
    exit 1
  }
}
# run <id> <status> <conclusion>
run() { printf '{"id":%s,"status":"%s","conclusion":%s,"html_url":"https://run/%s"}' "$1" "$2" "$3" "$1"; }

expect "" "{\"workflow_runs\":[$(run 1 completed '"success"')]}"
expect "CI did not get this commit to build for the Macs: https://run/1" \
  "{\"workflow_runs\":[$(run 1 completed '"failure"')]}"
expect "CI is still building this commit for the Macs: https://run/1" \
  "{\"workflow_runs\":[$(run 1 in_progress null)]}"
# The newest run speaks, whatever the order they are listed in.
expect "" "{\"workflow_runs\":[$(run 1 completed '"failure"'),$(run 2 completed '"success"')]}"
expect "CI did not get this commit to build for the Macs: https://run/2" \
  "{\"workflow_runs\":[$(run 2 completed '"cancelled"'),$(run 1 completed '"success"')]}"
# Never ran, no answer, or one that is not the API's: nothing to say.
expect "" '{"workflow_runs":[]}'
expect "" ""
expect "" "<html>rate limited</html>"
grep -q 'head_sha=c0ffee' "$asked" || {
  echo "FAIL: it must ask for the commit's own runs" >&2
  exit 1
}
echo "mac-lane: all cases pass"
