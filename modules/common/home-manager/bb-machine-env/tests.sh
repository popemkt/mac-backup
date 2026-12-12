# Run by ./tests.nix: bb-machine-env-sync against a fake bb. $sync is the
# script, $placeholderHome the home it was built for, $catBin an absolute cat path.
set -euo pipefail

work="$PWD/work"
mkdir -p "$work/bin"
log="$work/log"
export XDG_STATE_HOME="$work/state"
export FAKE_LOG="$log"

# `bb status --json` names the data directory (or fails, as with no server);
# `bb machine env set NAME --note ...` reads the value from stdin.
cat >"$work/bin/bb" <<FAKE
#!$envBin node
case "\$1 \$2" in
  "status --json")
    [ -z "\${FAKE_NO_SERVER:-}" ] || exit 1
    if [ -n "\${FAKE_MALFORMED:-}" ]; then
      printf 'not json'
      exit 0
    fi
    printf '{"dataDir":"%s"}' "\$FAKE_DATA_DIR"
    ;;
  "machine env")
    name="\$4"
    case "\${FAKE_FAIL:-}" in "\$name") exit 1 ;; esac
    printf '%s=%s\n' "\$name" "\$($catBin)" >>"\$FAKE_LOG"
    ;;
  *) exit 2 ;;
esac
FAKE
chmod +x "$work/bin/bb"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
run() { # run <args for env> -- prints combined output, never fails the test itself
  : >"$log"
  env "$@" "$sync" 2>&1
}

# 1. Own server: every variable set, values intact.
out="$(run PATH="$work/bin" FAKE_DATA_DIR="$placeholderHome/.bb")" || fail "own server exited non-zero: $out"
grep -qxF 'CLAUDE_CODE_SUBAGENT_PROMPT_CACHE_TTL=5m' "$log" || fail "ttl not set: $(cat "$log")"
grep -qxF 'SPACED=a=b c' "$log" || fail "value with = and a space changed: $(cat "$log")"

grep -qxF 'QUOTED=say "hello"' "$log" || fail "quoted value changed"
grep -qxF 'EMPTY=' "$log" || fail "empty value changed"

# Malformed status JSON: warn, set nothing, exit 0.
out="$(run PATH="$work/bin" FAKE_MALFORMED=1 FAKE_DATA_DIR=x)" || fail "malformed status exited non-zero: $out"
[ ! -s "$log" ] || fail "set variables with malformed status"
case "$out" in *"no bb server answered"*) ;; *) fail "no warning for malformed status: $out" ;; esac

# 2. Another account's server: nothing set, exit 0.
out="$(run PATH="$work/bin" FAKE_DATA_DIR=/home/someone-else/.bb)" || fail "foreign server exited non-zero: $out"
[ ! -s "$log" ] || fail "set variables in another account's server: $(cat "$log")"
case "$out" in *"another account's"*) ;; *) fail "no refusal message: $out" ;; esac

# 3. No server answering: warns, sets nothing, exit 0.
out="$(run PATH="$work/bin" FAKE_NO_SERVER=1 FAKE_DATA_DIR=x)" || fail "no server exited non-zero: $out"
[ ! -s "$log" ] || fail "set variables with no server: $(cat "$log")"
case "$out" in *"no bb server answered"*) ;; *) fail "no warning: $out" ;; esac

# 4. No bb at all: warns, exit 0.
out="$(run PATH=/nonexistent HOME="$work/nohome")" || fail "no bb exited non-zero: $out"
case "$out" in *"bb is unavailable"*) ;; *) fail "no warning without bb: $out" ;; esac

# 5. One set failing does not stop the next, and still exits 0.
out="$(run PATH="$work/bin" FAKE_DATA_DIR="$placeholderHome/.bb" FAKE_FAIL=CLAUDE_CODE_SUBAGENT_PROMPT_CACHE_TTL)" || fail "failed set exited non-zero: $out"
grep -qxF 'SPACED=a=b c' "$log" || fail "later variable skipped after a failure: $(cat "$log")"
case "$out" in *"failed to set bb machine env CLAUDE_CODE_SUBAGENT_PROMPT_CACHE_TTL"*) ;; *) fail "no warning for the failed set: $out" ;; esac

echo "bb-machine-env-sync: all cases passed"
