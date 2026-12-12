# Shared by the scripts that drive a person's own bb through its CLI,
# bb-plugins-sync (../bb-plugins/sync.sh) and bb-machine-env-sync
# (modules/stacks/bb), which put it after sync-lib.sh. They define home and
# node by absolute path. Both run inside Home Manager activation, which must
# never abort over bb, so neither helper exits: each warns and returns
# non-zero, and the caller skips its work.

# find_bb: set $bb to the bb CLI, or return 1 when there is none.
find_bb() {
  bb=""
  local candidate
  for candidate in \
    "$(command -v bb 2>/dev/null || true)" \
    "/Applications/bb.app/Contents/Resources/app.asar.unpacked/node_modules/bb-app/host-daemon/dist/bb" \
    "$home/.local/bin/bb"; do
    if [ -n "$candidate" ] && [ -x "$candidate" ]; then
      bb="$candidate"
      return 0
    fi
  done
  return 1
}

# own_bb_server <what>: return 0 only when a bb server answers and keeps its
# data under this account's home. Outside a thread the bb CLI targets
# 127.0.0.1:38886 unless the person's managed env sets BB_SERVER_URL
# (my.stacks.bb.env), and on a host several people share that may be another
# person's server (its API is unauthenticated). <what> is a noun phrase for
# what a refusal leaves alone ("it leaves <what> alone"), so one person's sync
# never re-registers another's plugins or rewrites another's environment.
# This is also the readiness probe: dataDir is empty when no server answers.
own_bb_server() {
  local status data_dir=""
  if status="$("$bb" status --json 2>/dev/null)"; then
    data_dir="$(printf '%s' "$status" | "$node" -e '
      let s = ""; process.stdin.on("data", d => (s += d)).on("end", () => {
        try { process.stdout.write(String(JSON.parse(s).dataDir ?? "")); } catch {}
      });' 2>/dev/null)" || data_dir=""
  fi
  case "$data_dir" in
    "")
      warn "no bb server answered; skipped $1 until the next rebuild"
      return 1
      ;;
    "$home" | "$home"/*) return 0 ;;
    *)
      echo "the bb server here keeps its data in $data_dir, outside $home: it is another account's, so it leaves $1 alone."
      return 1
      ;;
  esac
}
