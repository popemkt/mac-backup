{
  config,
  osConfig,
  lib,
  pkgs,
  ...
}:

# Executor: bb's machine environment, merged from the intent layer
# (modules/stacks/*) through my.pkgs.bbMachineEnv (name = value,
# modules/options/channel-types.nix). Stacks decide which variables bb hands
# to the agents it starts and why; this module only puts them there.
#
# bb keeps two environments. The managed env (~/.bb/env.json,
# my.stacks.bb.env) is the environment of bb's own server and host daemon and
# never reaches an agent. The machine environment is what bb adds to every
# agent process (and terminal) it starts, held encrypted in the bb server's
# database and edited with `bb machine env`: that is the layer this fills.
#
# Home Manager activation runs bb-machine-env-sync (./sync.sh), and so does
# scripts/rebuild after every switch (scripts/lib/post-switch.sh), so a sync
# activation skipped (no bb server answering) catches up without a new
# generation. It sets only a server this account owns, like bb-plugins-sync
# (../plugin-sources/bb-lib.sh), and is best effort: whatever fails warns,
# exits 0, keeps what bb holds, and the next rebuild tries again.
let
  home = config.home.homeDirectory;
  inherit (osConfig.my.pkgs) bbMachineEnv;

  # The sync splits <name>=<value> on the first =, and bb names a variable
  # like the shell does.
  badNames = lib.filter (name: builtins.match "[A-Za-z_][A-Za-z0-9_]*" name == null) (
    lib.attrNames bbMachineEnv
  );

  bbMachineEnvSync = pkgs.writeShellApplication {
    name = "bb-machine-env-sync";
    text = ''
      home=${lib.escapeShellArg home}
      vars=(${
        lib.concatStringsSep " " (
          lib.mapAttrsToList (name: value: lib.escapeShellArg "${name}=${value}") bbMachineEnv
        )
      })
      cu=${pkgs.coreutils}/bin
      flock=${pkgs.flock}/bin/flock
      node=${pkgs.nodejs}/bin/node
      # The npm-installed bb CLI uses /usr/bin/env node during activation.
      export PATH="${pkgs.nodejs}/bin:$PATH"

    ''
    + builtins.readFile ../plugin-sources/sync-lib.sh
    + builtins.readFile ../plugin-sources/bb-lib.sh
    + builtins.readFile ./sync.sh;
  };
in
{
  config = lib.mkMerge [
    { my.packageExecutors = { inherit bbMachineEnv; }; }
    (lib.mkIf (bbMachineEnv != { }) {
      home.packages = [ bbMachineEnvSync ];

      home.activation.installBbMachineEnv = lib.hm.dag.entryAfter [ "installNpmGlobals" ] (
        lib.throwIf (badNames != [ ])
          "my.pkgs.bbMachineEnv: names must be letters, digits or _ and not start with a digit (got ${lib.concatStringsSep ", " badNames})"
          ''
            ${lib.getExe bbMachineEnvSync}
          ''
      );
    })
  ];
}
