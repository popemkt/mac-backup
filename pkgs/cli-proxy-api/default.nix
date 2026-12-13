{
  lib,
  sources,
  stdenvNoCC,
}:

let
  # One prebuilt release binary per platform, each its own nvfetcher source.
  source =
    if stdenvNoCC.hostPlatform.isLinux then sources.cli-proxy-api-linux else sources.cli-proxy-api;
in
stdenvNoCC.mkDerivation {
  inherit (source) pname version src;

  sourceRoot = ".";
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/bin"
    install -m755 cli-proxy-api "$out/bin/cli-proxy-api"

    runHook postInstall
  '';

  meta = {
    description = "OpenAI, Gemini, Claude, Codex, and Grok compatible API proxy";
    inherit (source) homepage;
    license = lib.licenses.mit;
    mainProgram = "cli-proxy-api";
    platforms = [
      "aarch64-darwin"
      "x86_64-linux"
    ];
  };
}
