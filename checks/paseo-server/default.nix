# fmf.services.ai.paseo-server next to fmf.services.ai.opencode-server, and fmf.apps.paseo-remote next to
# opencode-remote. Evaluation proves the two servers stay independent and that Paseo off leaves OpenCode
# unchanged. The build runs the real launcher and wrapper against a stand-in `paseo` to check the password
# gate, the removal of API-key variables, the config.json merge and the client's endpoint selection.
{
  pkgs,
  lib,
  inputs,
  ...
}: let
  stub = pkgs.writeTextFile {
    name = "paseo-stub";
    destination = "/bin/paseo-server";
    executable = true;
    text = ''
      #!${pkgs.runtimeShell}
      env > "$PASEO_HOME/env.out"
    '';
  };
  cli = pkgs.writeShellScriptBin "paseo" ''
    printf 'host=%s\npassword=%s\nhome=%s\nargs=%s\n' "$PASEO_HOST" "''${PASEO_PASSWORD:+set}" "''${PASEO_HOME-unset}" "$*"
  '';
  noop = name: pkgs.writeShellScriptBin name "exit 0";
  fakeDesktop = pkgs.writeShellScriptBin "paseo-desktop" ''
    printf 'profile=%s\nargs=%s\n' "$PASEO_ELECTRON_USER_DATA_DIR" "$*"
  '';

  base = {
    system.stateVersion = "26.05";
    users.users.agent = {
      isNormalUser = true;
      home = "/srv/agent";
    };
    fmf.services.identity.vault-agent = {
      enable = true;
      settings.vault = {
        address = "https://vault.example.invalid";
        role-id = "/synthetic/role-id";
        secret-id = "/synthetic/secret-id";
      };
    };
    fmf.services.ai.opencode-server = {
      enable = true;
      user = "agent";
      openFirewall = true;
      package = noop "opencode";
      environmentFiles.OTHER_PROVIDER_KEY = "/synthetic/key";
    };
    fmf.apps.opencode-remote = {
      enable = true;
      user = "agent";
      package = noop "opencode";
    };
  };

  paseo = {config, ...}: {
    fmf.services.ai.paseo-server = {
      enable = true;
      user = "agent";
      address = "0.0.0.0";
      openFirewall = true;
      package = stub;
      runtimePackages = [];
      vault-path = "secret/example/paseo-server";
      claudeConfigDir = config.fmf.services.ai.opencode-server.claudeAgent.configDir;
      environmentFiles = config.fmf.services.ai.opencode-server.environmentFiles;
    };
    fmf.apps.paseo-remote = {
      enable = true;
      user = "agent";
      host = "192.168.50.10:6767";
      package = cli;
      # Relative: the build below provides it in its working directory.
      passwordFile = "paseo-password";
    };
  };

  evaluate = modules:
    lib.nixosSystem {
      system = pkgs.stdenv.hostPlatform.system;
      specialArgs = {inherit lib inputs;};
      modules =
        [
          inputs.self.nixosModules."services/vault-agent"
          inputs.self.nixosModules."services/user-secrets"
          inputs.self.nixosModules."services/opencode-server"
          inputs.self.nixosModules."services/paseo-server"
          inputs.self.nixosModules."apps/opencode-remote"
          inputs.self.nixosModules."apps/paseo-remote"
          base
        ]
        ++ modules;
    };

  without = (evaluate []).config;
  withPaseo = evaluate [paseo];
  c = withPaseo.config;
  unit = c.systemd.services.paseo-server;
  env = unit.environment;
  opencode = cfg: cfg.systemd.services.opencode-server;
  # Only this repository's assertions: the bare test system has no root file system or boot loader.
  failed = cfg: map (a: a.message) (lib.filter (a: !a.assertion && lib.hasPrefix "fmf." a.message) cfg.assertions);
  extend = module: (withPaseo.extendModules {modules = [module];}).config;
  wrapper = lib.findFirst (p: (p.name or "") == "paseo-remote") null c.environment.systemPackages;
  withDesktop = extend {
    fmf.apps.paseo-remote.desktop = {
      enable = true;
      package = fakeDesktop;
    };
  };
  desktopApp = lib.findFirst (p: (p.name or "") == "paseo-desktop-remote") null withDesktop.environment.systemPackages;
  template = c.fmf.services.identity.vault-agent.services.paseo-server.secrets.environment.templates.paseo-server.text;
in
  # Two independent units on different ports; the firewall opens both.
  assert lib.assertMsg (failed c == []) "unexpected failed assertions: ${lib.concatStringsSep "; " (failed c)}";
  assert lib.all (p: lib.elem p c.networking.firewall.allowedTCPPorts) [4096 6767];
  assert unit.serviceConfig.User == "agent";
  assert env.PASEO_LISTEN == "0.0.0.0:6767";
  assert env.PASEO_HOME == "/srv/agent/.paseo";
  assert env.PASEO_RELAY_ENABLED == "false";
  assert env.PASEO_WEB_UI_ENABLED == "false";
  # One Claude login: the directory opencode-server uses.
  assert env.CLAUDE_CONFIG_DIR == "/srv/agent/.local/state/opencode-claude";
  # Paseo's own OpenCode helper never touches the other server's sessions database.
  assert c.fmf.services.ai.paseo-server.settings.agents.providers.opencode.env.XDG_DATA_HOME == "/srv/agent/.paseo/opencode-data";
  assert lib.hasInfix "secret/example/paseo-server" template && lib.hasInfix "PASEO_PASSWORD=" template;
  # Enabling Paseo changes nothing in the OpenCode server or its client (AC: additive, can be disabled).
  assert (opencode c).serviceConfig.ExecStart == (opencode without).serviceConfig.ExecStart;
  assert (opencode c).environment == (opencode without).environment;
  assert !(without.systemd.services ? paseo-server);
  # Both clients' passwords come through the same user-secrets service.
  assert lib.sort lib.lessThan c.fmf.services.identity.user-secrets.users.agent.files == ["opencode_server_password" "paseo_server_password"];
  assert wrapper != null;
  assert !(lib.any (p: (p.pname or "") == "paseo-desktop") c.environment.systemPackages);
  # Guards.
  assert lib.any (lib.hasInfix "would replace the subscription logins") (failed (extend {fmf.services.ai.paseo-server.environment.ANTHROPIC_API_KEY = "x";}));
  assert lib.any (lib.hasInfix "would replace the subscription logins") (failed (extend {fmf.services.ai.paseo-server.environmentFiles.OPENAI_API_KEY = "/x";}));
  assert lib.any (lib.hasInfix "must not contain a password") (failed (extend {fmf.apps.paseo-remote.host = lib.mkForce "tcp://h:1?password=x";}));
    pkgs.runCommand "paseo-server-regression" {nativeBuildInputs = [pkgs.jq];} ''
      set -eu
      launcher=${unit.serviceConfig.ExecStart}
      export PASEO_HOME="$PWD/home" CLAUDE_CONFIG_DIR="$PWD/claude"

      # No password: refuse to start, before anything is written.
      if env -u PASEO_PASSWORD "$launcher" 2> err; then echo "started without a password" >&2; exit 1; fi
      grep -q 'refusing to start without authentication' err
      test ! -e home

      # An existing config.json keeps unrelated keys and gets the declared ones.
      mkdir -m 0700 home
      echo '{"agents":{"providers":{"claude":{"label":"mine"}}},"keep":1}' > home/config.json
      PASEO_PASSWORD=0123456789abcdef0123 ANTHROPIC_API_KEY=leak OPENAI_API_KEY=leak "$launcher"
      jq -e '.keep == 1 and .agents.providers.claude.label == "mine"
        and (.agents.providers.opencode.env.XDG_DATA_HOME | endswith("/.paseo/opencode-data"))' home/config.json
      test "$(stat -c %a claude)" = 700
      test "$(stat -c %a home/config.json)" = 600
      if grep -E '^(ANTHROPIC_API_KEY|OPENAI_API_KEY)=' home/env.out; then echo "API key reached the daemon" >&2; exit 1; fi
      case ":$(grep '^PATH=' home/env.out | cut -d= -f2-):" in *::*) echo "empty PATH entry" >&2; exit 1 ;; esac
      grep -q '^PASEO_PASSWORD=0123456789abcdef0123$' home/env.out

      # A broken config.json stops the start with a clear message instead of being replaced.
      echo '{broken' > home/config.json
      if PASEO_PASSWORD=0123456789abcdef0123 "$launcher" 2> err; then echo "accepted invalid config.json" >&2; exit 1; fi
      grep -q 'is not valid JSON' err
      test "$(cat home/config.json)" = '{broken'

      # The client: endpoint and password from configuration, arguments untouched, no local home.
      wrapper=${wrapper}/bin/paseo-remote
      if "$wrapper" ls 2> err; then echo "ran without a password file" >&2; exit 1; fi
      grep -q 'cannot read paseo-password' err
      printf secret > paseo-password
      PASEO_HOME=/elsewhere "$wrapper" ls -a > out
      printf 'host=192.168.50.10:6767\npassword=set\nhome=unset\nargs=ls -a\n' | diff -u - out
      PASEO_REMOTE_HOST=other:1 "$wrapper" ls | grep -qx 'host=other:1'
      # No arguments must never reach `paseo` bare: that would set up and start a local daemon.
      "$wrapper" 2> /dev/null | grep -qx 'args=ls'

      # The desktop app: its own profile, built-in daemon off, other settings kept, arguments passed.
      export XDG_CONFIG_HOME="$PWD/xdg"
      mkdir -p xdg/paseo-remote-desktop
      echo '{"version":1,"settings":{"daemon":{"manageBuiltInDaemon":true},"updates":{"mode":"off"}}}' \
        > xdg/paseo-remote-desktop/desktop-settings.json
      ${desktopApp}/bin/paseo-desktop --x > out
      printf 'profile=%s\nargs=--x\n' "$PWD/xdg/paseo-remote-desktop" | diff -u - out
      jq -e '.settings.daemon.manageBuiltInDaemon == false and .settings.updates.mode == "off"' \
        xdg/paseo-remote-desktop/desktop-settings.json
      rm -r xdg
      ${desktopApp}/bin/paseo-desktop > /dev/null
      jq -e '.settings.daemon.manageBuiltInDaemon == false' xdg/paseo-remote-desktop/desktop-settings.json

      touch "$out"
    ''
