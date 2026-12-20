# The vault-agent start watcher (modules/nixos/services/identity/vault-agent/start-watch.sh) under real
# systemd, with real DetSys sidecars and a Vault dev server in the VM.
#
# What it proves (each step is a `subtest`):
#   - a sidecar that renders its secret makes the watcher exit without a warning
#   - a sidecar that cannot reach Vault gets a journal warning naming that cause, and a wall message;
#     the sidecar is left starting (not stopped or restarted by the watcher)
#   - a sidecar whose secret does not exist gets a warning naming that cause
#   - stopping a sidecar stops its watcher
#
# Run: nix build .#checks.x86_64-linux.vault-agent-start-watch
{
  pkgs,
  lib,
  inputs,
  ...
}: let
  vaultAddr = "http://127.0.0.1:8200";
  rootToken = "start-watch-test-root-token"; # a throwaway dev-server token, not a real credential

  # One vault-agent service reading `path` from `address`, logging in with the dev server's root token.
  agentFor = address: path: {
    settings = {
      vault.address = address;
      auto_auth.method = [
        {
          type = "token_file";
          config.token_file_path = "/etc/vault-test-token";
        }
      ];
    };
    secrets.file.files.value.text = ''{{ with secret "${path}" }}{{ .Data.data.value }}{{ end }}'';
  };

  # The service behind the sidecar; it only has to exist.
  demo = {
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.coreutils}/bin/true";
    };
  };
in
  pkgs.testers.runNixOSTest {
    name = "vault-agent-start-watch";
    node.specialArgs = {inherit lib inputs;};
    # the vault-service module (imported by vault-agent) adds an overlay
    node.pkgsReadOnly = false;

    nodes.machine = {pkgs, ...}: {
      imports = [inputs.self.nixosModules."services/vault-agent"];
      nixpkgs.config.allowUnfree = true; # vault
      environment.systemPackages = [pkgs.vault];
      environment.etc."vault-test-token".text = rootToken;

      systemd.services = {
        vault-dev = {
          wantedBy = ["multi-user.target"];
          path = [pkgs.getent]; # vault needs getent to start, as in the DetSys sidecar
          serviceConfig.ExecStart = "${pkgs.vault}/bin/vault server -dev -dev-listen-address=127.0.0.1:8200 -dev-root-token-id=${rootToken}";
        };
        present = demo;
        unreachable = demo;
        missing = demo;
      };

      fmf.services.identity.vault-agent = {
        enable = true;
        start-warning-seconds = 10;
        services = {
          present = agentFor vaultAddr "secret/data/present";
          unreachable = agentFor "http://127.0.0.1:1" "secret/data/present"; # nothing listens on port 1
          missing = agentFor vaultAddr "secret/data/missing";
        };
      };
    };

    testScript = ''
      def warnings(service):
          return machine.succeed(f"journalctl -u vault-agent-start-watch@{service} -p warning --no-pager -o cat")


      def state(unit):
          return machine.succeed(f"systemctl show -P ActiveState {unit}").strip()


      machine.wait_for_unit("vault-dev.service")
      machine.wait_until_succeeds("VAULT_ADDR=${vaultAddr} vault status", timeout=60)
      machine.succeed("VAULT_ADDR=${vaultAddr} VAULT_TOKEN=${rootToken} vault kv put secret/present value=hello")

      with subtest("a sidecar that renders its secret: the watcher exits quietly"):
          machine.succeed("timeout 60 systemctl start present.service")
          assert state("detsys-vaultAgent-present") == "active"
          machine.wait_until_succeeds("test \"$(systemctl show -P ActiveState vault-agent-start-watch@present)\" = inactive", timeout=30)
          assert warnings("present").strip() == "", "unexpected warning for a healthy sidecar"

      with subtest("Vault unreachable: a warning names the cause; the sidecar keeps waiting"):
          machine.succeed("systemctl start --no-block unreachable.service")
          machine.wait_until_succeeds("journalctl -u vault-agent-start-watch@unreachable -p warning -o cat | grep -q 'Likely cause'", timeout=60)
          out = warnings("unreachable")
          print(out)
          assert "Vault is not reachable" in out, out
          assert "journalctl -u detsys-vaultAgent-unreachable.service" in out, out
          assert state("detsys-vaultAgent-unreachable") == "activating"
          assert machine.succeed("systemctl show -P NRestarts detsys-vaultAgent-unreachable").strip() == "0"
          machine.succeed("test -e /run/vault-agent-start-watch/unreachable.walled")  # wall was sent

      with subtest("a secret that does not exist: a warning names the cause"):
          machine.succeed("systemctl start --no-block missing.service")
          machine.wait_until_succeeds("journalctl -u vault-agent-start-watch@missing -p warning -o cat | grep -q 'Likely cause'", timeout=60)
          out = warnings("missing")
          print(out)
          assert "does not exist in Vault" in out, out

      with subtest("stopping a sidecar stops its watcher"):
          machine.succeed("systemctl restart --no-block detsys-vaultAgent-unreachable.service")  # pulls in a new watcher
          machine.wait_until_succeeds("systemctl is-active vault-agent-start-watch@unreachable", timeout=30)
          machine.succeed("systemctl stop detsys-vaultAgent-unreachable.service")
          machine.wait_until_succeeds("test \"$(systemctl show -P ActiveState vault-agent-start-watch@unreachable)\" = inactive", timeout=30)
    '';
  }
