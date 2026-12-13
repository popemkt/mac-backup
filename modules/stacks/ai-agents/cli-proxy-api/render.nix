{
  pkgs,
  lib,
  home,
  port,
  # When set, the gateway accepts only requests carrying the key kept in this
  # file (generated on first activation): a host other people log in to must
  # not lend them this person's provider logins.
  clientKeyFile ? null,
}:

# CLIProxyAPI's config for one person: the intended provider shape, with that
# person's upstream API keys merged in at activation from their secrets file,
# so keys never enter the Nix store or Git. Both platform sides
# (./darwin.nix, ./nixos.nix) add `homeModule` to the owner's Home Manager,
# whose activation renders it, and start the gateway with
# `-config <configPath>`.
let
  configPath = "${home}/.config/cli-proxy-api/config.yaml";
  stateRoot = "${home}/.local/state/cli-proxy-api";
  secretFile = "${stateRoot}/secrets.env";
  authDir = "${home}/.local/share/cli-proxy-api";
  # Legacy ad-hoc key file the user created while wiring DeepSeek.
  legacyDotenv = "${home}/.dotfiles/.env";

  # Intentional provider shape only. Upstream API keys are injected at
  # activation from ${secretFile} so they never enter the Nix store or Git.
  baseConfig = {
    host = "127.0.0.1";
    inherit port;

    tls.enable = false;

    remote-management = {
      allow-remote = false;
      secret-key = "";
      disable-control-panel = true;
    };

    auth-dir = authDir;
    # No client key unless `clientKeyFile` is set: a Mac is a single-user
    # workstation, so its loopback-only gateway trusts every local client.
    api-keys = [ ];

    debug = false;
    logging-to-file = false;
    usage-statistics-enabled = false;

    # Antigravity exposes the 3.8 Flash route as "high"; the low alias uses
    # the same upstream model with its thinking level fixed to low below.
    oauth-model-alias.antigravity = [
      {
        name = "gemini-3.8-flash-high";
        alias = "gemini-3.8-flash-low";
        fork = true;
      }
    ];
    payload.override = [
      {
        models = [
          {
            name = "gemini-3.8-flash-low";
            protocol = "antigravity";
          }
        ];
        params."generationConfig.thinkingConfig.thinkingLevel" = "low";
      }
    ];

    openai-compatibility = [
      {
        name = "deepseek";
        base-url = "https://api.deepseek.com";
        models = [
          {
            name = "deepseek-v4-flash";
            alias = "deepseek-v4-flash";
          }
          {
            name = "deepseek-v4-pro";
            alias = "deepseek-v4-pro";
          }
        ];
      }
      {
        name = "opencode-go";
        base-url = "https://opencode.ai/zen/go/v1";
        models = [ ];
      }
    ];
  };

  baseConfigFile = (pkgs.formats.yaml { }).generate "cli-proxy-api.base.yaml" baseConfig;

  renderConfig = pkgs.writeShellScript "render-cli-proxy-api-config" ''
    set -euo pipefail

    ${pkgs.coreutils}/bin/install -d -m 0700 \
      ${lib.escapeShellArg stateRoot} \
      ${lib.escapeShellArg authDir} \
      ${lib.escapeShellArg "${home}/.config/cli-proxy-api"}

    secret_file=${lib.escapeShellArg secretFile}
    legacy_dotenv=${lib.escapeShellArg legacyDotenv}
    config_path=${lib.escapeShellArg configPath}
    base_config=${lib.escapeShellArg baseConfigFile}

    if [[ ! -e "$secret_file" ]]; then
      secret_tmp="$secret_file.tmp.$$"
      {
        printf '# CLIProxyAPI upstream provider secrets. Mode 0600; do not commit.\n'
        printf '# DEEPSEEK_API_KEY=\n'
        printf '# OPENCODE_GO_API_KEY=\n'
      } > "$secret_tmp"
      ${pkgs.coreutils}/bin/chmod 0600 "$secret_tmp"
      ${pkgs.coreutils}/bin/mv "$secret_tmp" "$secret_file"
    fi
    ${pkgs.coreutils}/bin/chmod 0600 "$secret_file"

    # One-time migration from the ad-hoc repo .env KEY= the user added.
    if ! ${pkgs.gnugrep}/bin/grep -q '^DEEPSEEK_API_KEY=' "$secret_file" \
      && [[ -r "$legacy_dotenv" ]] \
      && ${pkgs.gnugrep}/bin/grep -q '^KEY=' "$legacy_dotenv"; then
      key="$(${pkgs.gnused}/bin/sed -n 's/^KEY=//p' "$legacy_dotenv" | ${pkgs.coreutils}/bin/head -n 1)"
      if [[ -n "$key" ]]; then
        printf 'DEEPSEEK_API_KEY=%s\n' "$key" >> "$secret_file"
        ${pkgs.coreutils}/bin/chmod 0600 "$secret_file"
      fi
    fi

    # One-time migration from the ad-hoc repo .env KEY= for OpenCode Go.
    if ! ${pkgs.gnugrep}/bin/grep -q '^OPENCODE_GO_API_KEY=' "$secret_file" \
      && [[ -r "$legacy_dotenv" ]] \
      && ${pkgs.gnugrep}/bin/grep -q '^KEY=' "$legacy_dotenv"; then
      key="$(${pkgs.gnused}/bin/sed -n 's/^KEY=//p' "$legacy_dotenv" | ${pkgs.coreutils}/bin/head -n 1)"
      if [[ -n "$key" ]]; then
        printf 'OPENCODE_GO_API_KEY=%s\n' "$key" >> "$secret_file"
        ${pkgs.coreutils}/bin/chmod 0600 "$secret_file"
      fi
    fi

    set -a
    # shellcheck disable=SC1090
    source "$secret_file"
    set +a

    config_tmp="$config_path.tmp.$$"
    ${pkgs.coreutils}/bin/cp "$base_config" "$config_tmp"
    ${pkgs.coreutils}/bin/chmod 0600 "$config_tmp"

    if [[ -n "''${DEEPSEEK_API_KEY:-}" ]]; then
      DEEPSEEK_API_KEY="$DEEPSEEK_API_KEY" ${pkgs.yq-go}/bin/yq -i '
        (.["openai-compatibility"][] | select(.name == "deepseek"))
          |= . + {"api-key-entries": [{"api-key": strenv(DEEPSEEK_API_KEY)}]}
      ' "$config_tmp"
    else
      printf 'warning: %s has no DEEPSEEK_API_KEY; DeepSeek upstream will be unauthenticated\n' \
        "$secret_file" >&2
    fi

    if [[ -n "''${OPENCODE_GO_API_KEY:-}" ]]; then
      OPENCODE_GO_API_KEY="$OPENCODE_GO_API_KEY" ${pkgs.yq-go}/bin/yq -i '
        (.["openai-compatibility"][] | select(.name == "opencode-go"))
          |= . + {"api-key-entries": [{"api-key": strenv(OPENCODE_GO_API_KEY)}]}
      ' "$config_tmp"

      # Dynamically fetch live model catalog from OpenCode Go so model names do not drift.
      models_json="$(${pkgs.curl}/bin/curl -s --max-time 5 \
        -H "Authorization: Bearer $OPENCODE_GO_API_KEY" \
        https://opencode.ai/zen/go/v1/models || true)"

      models_json_str="$(printf '%s' "$models_json" | ${pkgs.jq}/bin/jq -c '
        if (.data | type == "array" and length > 0) then
          [.data[].id] | map([
            {"name": ., "alias": "opencodego/\(.)"},
            {"name": ., "alias": "opencode-go/\(.)"},
            {"name": ., "alias": .}
          ]) | flatten
        else
          []
        end
      ' 2>/dev/null || printf '[]')"

      if [[ "$models_json_str" != "[]" && "$models_json_str" != "" ]]; then
        OPENCODE_MODELS="$models_json_str" ${pkgs.yq-go}/bin/yq -i '
          (.["openai-compatibility"][] | select(.name == "opencode-go").models) = (strenv(OPENCODE_MODELS) | fromjson)
        ' "$config_tmp"
      fi
    else
      printf 'warning: %s has no OPENCODE_GO_API_KEY; OpenCode Go will be unauthenticated\n' \
        "$secret_file" >&2
    fi

    ${lib.optionalString (clientKeyFile != null) ''
      client_key_file=${lib.escapeShellArg clientKeyFile}
      ${pkgs.coreutils}/bin/mkdir -p -m 0700 "$(${pkgs.coreutils}/bin/dirname "$client_key_file")"
      if [[ ! -s "$client_key_file" ]]; then
        key_tmp="$client_key_file.tmp.$$"
        (umask 077; ${pkgs.openssl}/bin/openssl rand -hex 32 > "$key_tmp")
        ${pkgs.coreutils}/bin/mv "$key_tmp" "$client_key_file"
      fi
      ${pkgs.coreutils}/bin/chmod 0600 "$client_key_file"
      CLIENT_KEY="$(<"$client_key_file")" ${pkgs.yq-go}/bin/yq -i \
        '.["api-keys"] = [strenv(CLIENT_KEY)]' "$config_tmp"
    ''}
    ${pkgs.coreutils}/bin/mv "$config_tmp" "$config_path"
    ${pkgs.coreutils}/bin/chmod 0600 "$config_path"
  '';
in
{
  inherit
    authDir
    configPath
    secretFile
    ;

  # The owner's Home Manager side, the same on every platform.
  homeModule =
    { lib, ... }:
    {
      home.packages = [ pkgs.cli-proxy-api ];
      home.activation.renderCliProxyApiConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        $DRY_RUN_CMD ${renderConfig}
      '';
    };
}
