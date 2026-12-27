{
  lib,
  sources,
  stdenvNoCC,
  callPackage,
  bun,
  makeBinaryWrapper,
}:

# kb's release has its CLI in two forms (popemkt/kb), each an archive with the
# UI's `dist` beside it under `lib/kb`: JavaScript for any platform (`cli.js`),
# and compiled for one platform (`kb.aot`), which only the Bun named in its
# `lib/kb/bun-version` runs. This wraps whichever the archive holds with a
# pinned bun instead of running the tarball's own `bin/kb` launcher, so the
# runtime is a store path rather than whatever `bun` is on PATH. The wrapper
# sets KB_PKG_ROOT, so kb resolves `$out/lib/kb/packages/app/ui/dist` the same
# as a checkout does.
#
# Bun auto-loads `.env` and `bunfig.toml` from the working directory, so kb
# started inside a hostile clone would take that clone's environment (e.g. a
# forged KB_DATA trust ledger) and run its bunfig `preload` before kb's own
# code. kb's launch contract is the Bun flags in the release's
# `lib/kb/launch-flags`; the wrapper passes exactly those, before the CLI, and
# clears BUN_OPTIONS; kb exits 78 when started with any other flags.
let
  # The archive a platform takes, and the bun it runs on.
  inherit
    (
      if stdenvNoCC.hostPlatform.isLinux then
        {
          source = sources.kb-linux;
          runtime = callPackage ./bun.nix { };
        }
      else
        {
          source = sources.kb;
          runtime = bun;
        }
    )
    source
    runtime
    ;
in
stdenvNoCC.mkDerivation {
  pname = "kb";
  inherit (source) version src;

  nativeBuildInputs = [ makeBinaryWrapper ];

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    entry=cli.js
    if [ -f lib/kb/bun-version ]; then
      entry=kb.aot
      needs=$(cat lib/kb/bun-version)
      if [ "$needs" != ${runtime.version} ]; then
        echo "kb ${source.version} is compiled for Bun $needs, and pkgs/kb has ${runtime.version} for it: move pkgs/kb/bun.nix" >&2
        exit 1
      fi
    fi
    mkdir -p "$out/lib" "$out/bin"
    cp -a lib/kb "$out/lib/kb"
    # The release's share/ (share/kb/skills: the agent skill that
    # my.pkgs.agentSkills links into every agent).
    cp -a share "$out/share"
    launchFlags=$(tr '\n' ' ' < lib/kb/launch-flags)
    makeBinaryWrapper ${lib.getExe runtime} "$out/bin/kb" \
      --set KB_PKG_ROOT "$out/lib/kb" \
      --unset BUN_OPTIONS \
      --add-flags "$launchFlags $out/lib/kb/$entry"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/kb" --version
    test -f "$out/share/kb/skills/kb/SKILL.md"
    # The launch flags must stop a working directory's .env and bunfig.toml.
    probe=$(mktemp -d)
    printf 'KB_DATA=/forged\n' > "$probe/.env"
    printf 'preload = ["./preload.js"]\n' > "$probe/bunfig.toml"
    echo 'throw new Error("bunfig preload ran")' > "$probe/preload.js"
    (cd "$probe" && "$out/bin/kb" --version)
    rm -rf "$probe"
    runHook postInstallCheck
  '';

  meta = {
    description = "Repo-native outliner datastore (CLI + browser UI)";
    inherit (source) homepage;
    mainProgram = "kb";
    platforms = lib.platforms.darwin ++ lib.platforms.linux;
  };
}
