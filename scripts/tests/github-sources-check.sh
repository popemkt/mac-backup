#!/usr/bin/env bash
# Fixture test for the github-sources app: how check's freshness run and hold
# probe combine into a verdict, how verify answers, and which sources update
# asks nvfetcher for. The app under test is the flake's own wrapper built with
# scripts/tests/nvfetcher-stub.sh in place of nvfetcher and a gh stub, so the
# test is offline and deterministic.
#
# Every case runs the app the way CI does: `env -i`, an empty HOME, no
# TMPDIR, and PATH=/usr/bin:/bin, so nothing from the caller's environment
# (a newer bash, a token, a temp dir) can make it pass.
#
# Usage: github-sources-check.sh <app's bin/github-sources> <scripts/github-sources>

set -euo pipefail

app="$1"
script="$2"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0
fail() {
  echo "FAIL: $*" >&2
  failures=$((failures + 1))
}

# fixture <name> <pin>: a repo root with one filtered source pinned at <pin>,
# plus the generated files a consistent regeneration would produce.
fixture() {
  local root="$work/$1" pin="$2"
  mkdir -p "$root/_sources" "$root/record" "$root/home" "$root/regenerated"
  cat >"$root/nvfetcher.toml" <<'TOML'
[held]
src.github_tag = "example/held"
src.include_regex = '^v[0-9]+\.[0-9]+\.[0-9]+$'
src.from_pattern = "^v(.+)$"
src.to_pattern = "\\1"
fetch.url = "https://example.invalid/v$ver/held.tar.gz"
TOML
  printf '{"held": {"version": "%s", "src": {"url": "https://example.invalid/v%s/held.tar.gz"}}}\n' \
    "$pin" "$pin" >"$root/_sources/generated.json"
  printf '{ held = { version = "%s"; }; }\n' "$pin" >"$root/_sources/generated.nix"
  cp "$root/_sources/generated.json" "$root/_sources/generated.nix" "$root/regenerated/"
}

# run <name> <expected status> <stub env...> -- <app args...>
run() {
  local name="$1" want="$2" root="$work/$1" status
  shift 2
  local stub_env=()
  while [ "$1" != "--" ]; do
    stub_env+=("$1")
    shift
  done
  shift
  set +e
  env -i \
    HOME="$root/home" \
    PATH=/usr/bin:/bin \
    GITHUB_SOURCES_ROOT="$root" \
    STUB_RECORD="$root/record" \
    "${stub_env[@]}" \
    "$app" "$@" >"$root/stdout" 2>"$root/stderr"
  status=$?
  set -e
  [ "$status" -eq "$want" ] || fail "$name: exit $status, want $want: $(cat "$root/stderr")"
  echo "case $name: exit $status"
}

expect() {
  local name="$1" stream="$2" pattern="$3"
  grep -qE -- "$pattern" "$work/$name/$stream" \
    || fail "$name: $stream lacks /$pattern/: $(cat "$work/$name/$stream")"
}

# --- check -----------------------------------------------------------------

# A failed hold probe must not hide a real update.
fixture outdated-unprobed 5.3.6
run outdated-unprobed 10 STUB_PRIMARY=5.3.7 -- check
expect outdated-unprobed stdout '^held: 5\.3\.6 -> 5\.3\.7$'
expect outdated-unprobed stderr '^warning: held: could not resolve its newest unfiltered release'
expect outdated-unprobed stderr 'stub: resolution failed'

fixture outdated-unprobed-best-effort 5.3.6
run outdated-unprobed-best-effort 10 STUB_PRIMARY=5.3.7 -- check --best-effort
expect outdated-unprobed-best-effort stdout '^held: 5\.3\.6 -> 5\.3\.7$'

# A current pin stays current, with the unknown hold said out loud.
fixture current-unprobed 5.3.7
run current-unprobed 0 STUB_PRIMARY=5.3.7 -- check
expect current-unprobed stderr '^warning: held: could not resolve its newest unfiltered release'
expect current-unprobed stdout '1 hold unprobed'

# A resolved probe names the release the filter excludes, and fetches the
# committed artifact rather than the excluded release.
fixture current-excluded 5.3.7
run current-excluded 0 STUB_PRIMARY=5.3.7 STUB_PROBE=5.4.0-beta.1 -- check
expect current-excluded stdout '^held: newer release 5\.4\.0-beta\.1 excluded by its list filters$'
expect current-excluded stdout '1 with a newer release excluded'
expect current-excluded record/probe.toml '^url = "https://example\.invalid/v5\.3\.7/held\.tar\.gz"$'
if grep -q include_regex "$work/current-excluded/record/probe.toml"; then
  fail "current-excluded: probe config kept its list filter"
fi

# Only the freshness run makes a source unavailable.
fixture primary-failed 5.3.7
run primary-failed 20 STUB_PROBE=5.4.0-beta.1 -- check
expect primary-failed stderr '^warning: skipped held; nvfetcher could not resolve its upstream'
fixture primary-failed-best-effort 5.3.7
run primary-failed-best-effort 0 STUB_PROBE=5.4.0-beta.1 -- check --best-effort

# --- verify ----------------------------------------------------------------

# No GITHUB_TOKEN here, as in CI: the empty credentials array must not kill
# the run (it did under bash 3.2, silently).
fixture verify-consistent 5.3.7
run verify-consistent 0 STUB_GENERATED="$work/verify-consistent/regenerated" -- verify
expect verify-consistent stdout '^Generated release sources match nvfetcher.toml at their pinned versions\.$'

fixture verify-mismatch 5.3.7
printf '{ held = { version = "5.3.7"; hash = "other"; }; }\n' \
  >"$work/verify-mismatch/regenerated/generated.nix"
run verify-mismatch 11 STUB_GENERATED="$work/verify-mismatch/regenerated" -- verify
expect verify-mismatch stderr '^error: _sources/generated\.nix does not match nvfetcher\.toml at the pinned versions$'

# A failed regeneration is reported with nvfetcher's own output.
fixture verify-failed 5.3.7
run verify-failed 20 -- verify
expect verify-failed stderr 'stub: resolution failed'
expect verify-failed stderr '^error: nvfetcher could not regenerate release sources at their pinned versions$'

# --best-effort passes only because the pinned artifact's host is unreachable.
fixture verify-failed-best-effort 5.3.7
run verify-failed-best-effort 0 -- verify --best-effort
expect verify-failed-best-effort stderr '^warning: could not fetch pinned release artifacts while offline; continuing$'

# --- provenance -------------------------------------------------------------

provenance_fixture() {
  local root="$work/$1" artifact_version="${3:-5.3.7}"
  local hash="${2:-sha256-D8fIw1ffosxhFs3xFytXNJCKMWRNaoBxUgI91j1/FRo=}"
  fixture "$1" 5.3.7
  sed "s|/held\.tar\.gz|/held-\$ver.tar.gz|" "$root/nvfetcher.toml" >"$root/provenance.toml"
  mv "$root/provenance.toml" "$root/nvfetcher.toml"
  printf 'fixture artifact\n' >"$root/held-$artifact_version.tar.gz"
  jq --arg url "file://$root/held-$artifact_version.tar.gz" --arg hash "$hash" '
    .held.src += {url: $url, sha256: $hash} |
    .held.passthru = {
      provenanceRepo: "example/held",
      provenanceSignerIdentity: "https://github.com/example/held/.github/workflows/publish.yml@refs/heads/main",
      provenanceSourceRef: "refs/heads/main"
    }' "$root/regenerated/generated.json" >"$root/_sources/generated.json"
}

fixture provenance-undeclared 5.3.7
run provenance-undeclared 0 -- provenance
expect provenance-undeclared stdout '^No pinned artifacts declare release provenance\.$'

provenance_fixture provenance-pass
run provenance-pass 0 STUB_ATTESTATION=pass -- provenance
expect provenance-pass stdout '^held: verified release provenance'
if ! diff -u - "$work/provenance-pass/record/gh-args" <<EOF
attestation
verify
$(sed -n '3p' "$work/provenance-pass/record/gh-args")
--hostname
github.com
--repo
example/held
--cert-identity
https://github.com/example/held/.github/workflows/publish.yml@refs/heads/main
--source-ref
refs/heads/main
--deny-self-hosted-runners
--format
json
EOF
then
  fail "provenance-pass: unexpected gh arguments"
fi

provenance_fixture provenance-wrong-hash 'sha256-other'
run provenance-wrong-hash 11 STUB_ATTESTATION=pass -- provenance --best-effort
expect provenance-wrong-hash stderr 'downloaded artifact does not match the pinned hash'
if [ -e "$work/provenance-wrong-hash/record/gh-args" ]; then
  fail "provenance-wrong-hash: gh ran before the artifact hash matched"
fi

for verdict in mismatch missing signer-prefix signer-ref; do
  provenance_fixture "provenance-$verdict"
  run "provenance-$verdict" 11 STUB_ATTESTATION="$verdict" -- provenance --best-effort
  expect "provenance-$verdict" stderr 'no attestation matches the declared provenance'
done

provenance_fixture provenance-older-artifact '' 5.3.6
run provenance-older-artifact 11 STUB_ATTESTATION=older-artifact -- provenance
expect provenance-older-artifact stderr 'no verified attestation subject matches held-5\.3\.7\.tar\.gz and its pinned digest'

provenance_fixture provenance-split-subject
run provenance-split-subject 11 STUB_ATTESTATION=split-subject -- provenance --best-effort
expect provenance-split-subject stderr 'no verified attestation subject matches held-5\.3\.7\.tar\.gz and its pinned digest'

provenance_fixture provenance-offline
run provenance-offline 20 STUB_ATTESTATION=offline -- provenance
run provenance-offline 0 STUB_ATTESTATION=offline -- provenance --best-effort
expect provenance-offline stderr 'release provenance verification unavailable'

provenance_fixture verify-with-provenance
cp "$work/verify-with-provenance/"{_sources,regenerated}/generated.json
run verify-with-provenance 0 STUB_GENERATED="$work/verify-with-provenance/regenerated" -- verify --best-effort
if [ -e "$work/verify-with-provenance/record/gh-args" ]; then
  fail "verify-with-provenance: verify called gh"
fi

# --- update -----------------------------------------------------------------

# update_case <name> <expected status> <sources...>: update them in a
# repository of its own, and leave the filters nvfetcher ran with, one a run,
# in $filters.
update_case() {
  local name="$1" want="$2"
  shift 2
  fixture "$name" 5.3.6
  git -C "$work/$name" init -q
  run "$name" "$want" STUB_PRIMARY=5.3.7 -- update "$@"
  filters=()
  if [ -e "$work/$name/record/filters" ]; then
    mapfile -t filters <"$work/$name/record/filters"
  fi
}

update_case update-all 0
[ "${#filters[@]}" -eq 1 ] && [ -z "${filters[0]}" ] \
  || fail "update-all: want one run with no filter, got: ${filters[*]@Q}"

# Any number of names is one run, whose filter matches those sources alone.
candidates=(held held-linux xheld held-linux-arm lib.x++ libax++ lib.x lib.xx)
filter_case() {
  local name="$1" matched
  shift
  update_case "$name" 0 "$@"
  if [ "${#filters[@]}" -ne 1 ]; then
    fail "$name: want one nvfetcher run, got ${#filters[@]}"
    return
  fi
  matched="$(printf '%s\n' "${candidates[@]}" | grep -E -- "${filters[0]}" | paste -sd ' ' -)"
  [ "$matched" = "$*" ] || fail "$name: ${filters[0]} matches: $matched"
}
filter_case update-one held
filter_case update-two held held-linux
filter_case update-special held 'lib.x++'

# One bad name refuses them all before nvfetcher runs.
for bad in 'held|.*' ''; do
  update_case update-invalid 2 held "$bad"
  expect update-invalid stderr '^error: invalid source name: '
  [ "${#filters[@]}" -eq 0 ] || fail "update-invalid: nvfetcher ran for '$bad'"
done

# --- no silent exits --------------------------------------------------------

# A failure outside the documented statuses still says something: update
# succeeds, then its `git diff --stat` fails because the root is no repo.
fixture unexpected 5.3.7
run unexpected 129 STUB_PRIMARY=5.3.7 -- update
expect unexpected stderr '^error: github-sources exited unexpectedly \(status 129\)$'

# --- cleanup never changes the status ----------------------------------------

# The stub leaves an unremovable directory in the run's scratch space: the
# documented status still comes through, with a warning about the leftover.
unlock() {
  local dir
  while IFS= read -r dir; do
    chmod 755 "$dir"
  done <"$work/$1/record/locked"
  while IFS= read -r dir; do
    rm -rf "$(dirname "$(dirname "$(dirname "$dir")")")"
  done <"$work/$1/record/locked"
}

fixture locked-outdated 5.3.6
run locked-outdated 10 STUB_LOCK=1 STUB_PRIMARY=5.3.7 -- check
expect locked-outdated stdout '^held: 5\.3\.6 -> 5\.3\.7$'
expect locked-outdated stderr '^warning: could not remove scratch directory '
unlock locked-outdated

fixture locked-mismatch 5.3.7
printf '{ held = { version = "5.3.7"; hash = "other"; }; }\n' \
  >"$work/locked-mismatch/regenerated/generated.nix"
run locked-mismatch 11 STUB_LOCK=1 STUB_GENERATED="$work/locked-mismatch/regenerated" -- verify
expect locked-mismatch stderr '^warning: could not remove scratch directory '
unlock locked-mismatch

fixture locked-failed 5.3.7
run locked-failed 20 STUB_LOCK=1 STUB_PROBE=5.4.0-beta.1 -- check
expect locked-failed stderr '^warning: could not remove scratch directory '
unlock locked-failed

# --- bash too old ------------------------------------------------------------

# Run directly under macOS's /bin/bash 3.2, the script refuses out loud.
if [ -x /bin/bash ] && /bin/bash -c '[ "${BASH_VERSINFO[0]}" -lt 4 ]'; then
  fixture old-bash 5.3.7
  (
    cd "$work/old-bash"
    set +e
    env -i HOME="$work/old-bash/home" PATH=/usr/bin:/bin GITHUB_SOURCES_ROOT="$work/old-bash" \
      /bin/bash "$script" verify >stdout 2>stderr
    echo "$?" >status
  )
  status="$(<"$work/old-bash/status")"
  [ "$status" -eq 2 ] || fail "old-bash: exit $status, want 2"
  echo "case old-bash: exit $status"
  expect old-bash stderr '^error: github-sources needs bash 4\.4 or newer, not 3\.'
elif [ "$(uname -s)" = Darwin ]; then
  fail "old-bash: no bash older than 4.4 at /bin/bash to run the refusal against"
fi

if [ "$failures" -gt 0 ]; then
  echo "$failures failure(s)" >&2
  exit 1
fi
echo "github-sources: all cases pass"
