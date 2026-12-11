# bb-machine-env-sync: put the machine environment declared in
# my.pkgs.bbMachineEnv into the person's own bb server. ./default.nix
# prepends: home, vars (an array of <NAME>=<value>), absolute paths to every
# tool (cu: coreutils' bin, flock, node), since activation inherits no PATH
# worth trusting, and warn and lock_state (../plugin-sources/sync-lib.sh) and
# find_bb and own_bb_server (../plugin-sources/bb-lib.sh). Every step that
# can fail is guarded: this runs inside Home Manager activation, which must
# never abort over bb. Whatever fails warns, leaves bb's machine environment
# as it is, and the next sync tries again.
#
# `bb machine env set` is an atomic upsert that reads the value from stdin
# and never reveals it again, so a run cannot tell a changed value from an
# unchanged one: it sets every variable each time. A variable dropped from
# the channel stays in bb until `bb machine env unset NAME`.

export PATH="$PATH:$home/.local/bin"

find_bb || {
  warn "bb is unavailable; skipped its machine environment"
  exit 0
}
own_bb_server "its machine environment" || exit 0

state="${XDG_STATE_HOME:-$home/.local/state}/dotfiles/bb-machine-env"
lock_state "$state" "bb machine environment" || exit 0

for var in "${vars[@]}"; do
  name="${var%%=*}"
  if ! printf '%s' "${var#*=}" | "$bb" machine env set "$name" \
    --note "Set by the dotfiles (my.pkgs.bbMachineEnv); change it there" >/dev/null; then
    warn "failed to set bb machine env $name; the next rebuild retries it"
  fi
done
