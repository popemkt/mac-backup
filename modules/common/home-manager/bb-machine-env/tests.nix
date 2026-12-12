{ pkgs }:

# Builds bb-machine-env-sync exactly as ./default.nix does and runs ./tests.sh
# over it against a fake bb that answers `bb status --json` and records
# `bb machine env set`: every declared variable set with the value read from
# stdin (spaces and = in it intact), a server that keeps its data under
# another account's home left alone, no server and no bb at all warning
# without failing, and a failed set not stopping the rest.
let
  inherit (pkgs) lib;
  home = "/bb-machine-env-test-home";
  # Model an npm CLI's env-node shebang without inheriting a host Node.
  # The executor must put this runtime on PATH; JSON parsing still uses -e.
  fakeNode = pkgs.writeShellScriptBin "node" ''
    if [ "$1" = -e ]; then
      exec ${pkgs.nodejs}/bin/node "$@"
    fi
    exec ${pkgs.runtimeShell} "$@"
  '';
  hmLib = lib // {
    hm.dag.entryAfter = after: data: { inherit after data; };
  };

  # What the executor does with a channel's members.
  moduleOf =
    members:
    (lib.evalModules {
      specialArgs.lib = hmLib;
      modules = [
        {
          options = {
            home.homeDirectory = lib.mkOption {
              type = lib.types.str;
              default = home;
            };
            home.packages = lib.mkOption { type = lib.types.listOf lib.types.package; };
            home.activation = lib.mkOption { type = lib.types.attrsOf lib.types.raw; };
            my.packageExecutors.bbMachineEnv = lib.mkOption { type = lib.types.attrsOf lib.types.str; };
          };
          config._module.args = {
            pkgs = pkgs // {
              nodejs = fakeNode;
            };
            osConfig.my.pkgs.bbMachineEnv = members;
          };
        }
        ./default.nix
      ];
    }).config;
  syncOf = members: lib.getExe (lib.head (moduleOf members).home.packages);

  # The channel's contract (modules/options/channel-types.nix): variables of
  # different names merge, and a name declared twice is an error rather than
  # one value silently winning.
  varsOf =
    defs:
    (lib.evalModules {
      modules = [
        {
          options.s = lib.mkOption {
            inherit ((import ../../../options/channel-types.nix lib).environment) type;
          };
        }
      ]
      ++ map (d: { s = d; }) defs;
    }).config.s;
  fails = value: !(builtins.tryEval (builtins.deepSeq value true)).success;
  contract =
    assert
      varsOf [
        { A = "1"; }
        { B = "2"; }
      ] == {
        A = "1";
        B = "2";
      };
    assert fails (varsOf [
      { A = "1"; }
      { A = "2"; }
    ]);
    # The executor publishes what it was given, installs nothing for an empty
    # channel, and refuses a name the sync could not pass on.
    assert (moduleOf { A = "1"; }).my.packageExecutors.bbMachineEnv == { A = "1"; };
    assert (moduleOf { }).home.packages == [ ];
    assert fails (moduleOf { "1bad" = "x"; }).home.activation;
    true;
in
assert contract;
pkgs.runCommand "bb-machine-env-check"
  {
    nativeBuildInputs = [
      pkgs.coreutils
      pkgs.gnugrep
    ];
    placeholderHome = home;
    sync = syncOf {
      CLAUDE_CODE_SUBAGENT_PROMPT_CACHE_TTL = "5m";
      SPACED = "a=b c";
      QUOTED = "say \"hello\"";
      EMPTY = "";
    };
    envBin = "${pkgs.coreutils}/bin/env";
    catBin = "${pkgs.coreutils}/bin/cat";
  }
  ''
    ${pkgs.bash}/bin/bash ${./tests.sh}
    touch "$out"
  ''
