# The Bun that kb's compiled archive for x86_64-linux runs on, for kb alone:
# the version its lib/kb/bun-version names, and no other runs it. nixpkgs'
# recipe with that release, as kb's own nix/bun.nix has it.
#
# A kb release that needs another version fails to build here. update-kb.yml
# moves the Macs' pin in the same pull request, so then every machine keeps the
# kb it has, the Macs too. To let it through, in one commit: take the version
# and the hash from nix/bun.nix in popemkt/kb at that release, and run
# `nix run .#github-sources -- update kb kb-linux`. When nixpkgs' bun is this
# version, delete this file and take that one.
{ bun, fetchurl }:

bun.overrideAttrs (
  finalAttrs: _: {
    version = "1.5.0";
    src = fetchurl {
      url = "https://github.com/oven-sh/bun/releases/download/bun-v${finalAttrs.version}/bun-linux-x64-baseline.zip";
      hash = "sha256-leV+7L4V1FcLA1O60Onu4zZWyKTlM67oZ3ga2+LacB0=";
    };
  }
)
