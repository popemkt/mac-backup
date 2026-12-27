#!/usr/bin/env bash
# What CI's Mac lane (.github/workflows/validate-macs.yml; docs/ci.md → Lanes)
# made of a commit, for `rebuild` on a Mac. shared-server does not wait for
# that lane, so a commit on main may be one a Mac cannot build.

# mac_lane_report <sha>: prints one line when the lane's newest run on the
# commit did not pass or has not ended, and nothing when it passed, never ran
# (a commit GitHub does not have) or cannot be read (no network): a rebuild
# waits for no answer. The repository is public, so the read needs no login.
mac_lane_report() {
  local sha="$1" runs
  runs="$(curl -fsS --max-time 5 \
    "https://api.github.com/repos/popemkt/mac-backup/actions/workflows/validate-macs.yml/runs?head_sha=$sha&per_page=100" 2>/dev/null)" || return 0
  jq -r '
    [.workflow_runs[]?] | max_by(.id) // empty
    | if .status != "completed" then "CI is still building this commit for the Macs: \(.html_url)"
      elif .conclusion != "success" then "CI did not get this commit to build for the Macs: \(.html_url)"
      else empty end' <<<"$runs" 2>/dev/null || true
}
