# fmf.services.storage.borgbackup.alerts under real systemd and real borg, with a local
# stand-in for the Mattermost incoming webhook. Vault is not used: the test writes the
# local copies of the passphrase and webhook URL that the module's copy units normally write.
#
# What it proves (each step is a `subtest`):
#   - a failing job posts one FAILED message that names the host and job and carries its log
#   - a successful job posts nothing and records its last success
#   - the missed check posts once for a job without a success in missedAfterHours, not again
#     until the job succeeds and goes stale again, and stays quiet for a job that is not stale
#   - a job never seen before starts its window instead of alerting at once
#   - when the webhook URL is missing, the alert unit fails and says why
#   - sshKeyFromVault: the copy unit's script installs the job's SSH key with mode 0600, and fails
#     and names the Vault field when the rendered key is empty
{
  pkgs,
  lib,
  inputs,
  ...
}: let
  webhookUrl = "http://127.0.0.1:8065/hooks/test-token";

  # Answers like Mattermost (200 "ok") and appends the text of each post, as one JSON
  # string per line, to /tmp/posts.
  webhook = pkgs.writeText "fake-mattermost.py" ''
    import http.server
    import json


    class Handler(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            body = self.rfile.read(int(self.headers["Content-Length"]))
            text = json.loads(body)["text"]
            with open("/tmp/posts", "a") as posts:
                posts.write(json.dumps(text) + "\n")
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"ok")

        def log_message(self, *args):
            pass


    http.server.HTTPServer(("127.0.0.1", 8065), Handler).serve_forever()
  '';

  job = paths: {
    inherit paths;
    repo = "/var/lib/borg-test/repo";
    startAt = "*-01-01 00:00:00"; # the test starts the jobs itself
    encryption.passCommand = "cat /var/lib/vault/borg-passphrase";
  };
in
  pkgs.testers.runNixOSTest {
    name = "borgbackup-alerts";
    node.specialArgs = {inherit lib inputs;};
    # the vault-service module (imported by vault-agent) adds an overlay
    node.pkgsReadOnly = false;

    nodes.machine = {pkgs, ...}: {
      imports = [
        inputs.self.nixosModules."services/vault-agent"
        inputs.self.nixosModules."services/prometheus"
        inputs.self.nixosModules."services/borgbackup"
      ];
      # The vault-agent module refers to the Vault package (BUSL licence) even when no agent runs.
      nixpkgs.config.allowUnfree = true;

      fmf.services.identity.vault-agent = {
        enable = true;
        settings.vault = {
          address = "http://vault.example.invalid:8200";
          role-id = "/synthetic/role-id";
          secret-id = "/synthetic/secret-id";
        };
        # No Vault in the test: no agents, and no copy units (they copy what an agent rendered).
        services.good.enable = false;
        services.broken.enable = false;
        services.keyed.enable = false;
      };
      systemd.services.good.wantedBy = lib.mkForce [];
      systemd.services.broken.wantedBy = lib.mkForce [];
      systemd.services.keyed.wantedBy = lib.mkForce [];

      fmf.services.storage.borgbackup = {
        enable = true;
        alerts.enable = true;
        jobs = {
          good = job ["/var/lib/borg-test/source"];
          # borg reports the missing path, and the job fails (failOnWarnings).
          broken = job ["/var/lib/borg-test/does-not-exist"];
          # Only its copy unit is tested; the job itself is never started.
          keyed = job ["/var/lib/borg-test/source"] // {sshKeyFromVault = true;};
        };
      };

      systemd.tmpfiles.rules = [
        "d /var/lib/borg-test/source 0700 root root -"
        "f /var/lib/borg-test/source/data 0600 root root - some data"
        "d /var/lib/borg-test/repo 0700 root root -"
        "d /var/lib/vault 0700 root root -"
        "f /var/lib/vault/borg-passphrase 0600 root root - test-passphrase"
        "f /var/lib/vault/good-webhook-url 0600 root root - ${webhookUrl}"
        "f /var/lib/vault/broken-webhook-url 0600 root root - ${webhookUrl}"
      ];

      systemd.services.fake-mattermost = {
        wantedBy = ["multi-user.target"];
        serviceConfig.ExecStart = "${pkgs.python3}/bin/python3 ${webhook}";
      };
    };

    testScript = {nodes, ...}: let
      # The copy unit joins its vault-agent's /tmp namespace (JoinsNamespaceOf), and that agent
      # cannot run without Vault. Run the unit's script directly instead, against the host /tmp.
      copyKeyed = nodes.machine.systemd.services.keyed.serviceConfig.ExecStart;
    in ''
      import json

      state = "/var/lib/borgbackup-alerts"


      def posts():
          out = machine.succeed("cat /tmp/posts 2>/dev/null || true")
          return [json.loads(line) for line in out.splitlines()]


      machine.wait_for_unit("multi-user.target")
      machine.wait_for_open_port(8065)

      with subtest("the jobs are wired to the alert units"):
          machine.succeed("systemctl show -p OnFailure --value borgbackup-job-good | grep -qx 'borgbackup-failed@good.service'")
          machine.succeed("systemctl show -p OnSuccess --value borgbackup-job-good | grep -qx 'borgbackup-succeeded@good.service'")
          machine.succeed("systemctl is-enabled borgbackup-missed-check.timer")

      with subtest("a successful job posts nothing and records its success"):
          machine.succeed("systemctl start borgbackup-job-good")
          machine.wait_until_succeeds(f"test -e {state}/good.last-success", timeout=120)
          machine.succeed("borg-job-good list | grep -q .")
          assert posts() == [], posts()

      with subtest("a failing job posts one FAILED message with its log"):
          machine.succeed("systemctl start borgbackup-job-broken")
          machine.wait_until_succeeds("test -s /tmp/posts", timeout=120)
          machine.wait_until_succeeds("systemctl show -p ActiveState --value borgbackup-failed@broken | grep -qx inactive")
          [text] = posts()
          assert "FAILED on machine: job broken" in text, text
          assert "does-not-exist" in text, text  # the borg log of the failed run
          machine.fail(f"test -e {state}/broken.last-success")

      with subtest("a job never seen before starts its window; a fresh job is not missed"):
          machine.succeed("systemctl start borgbackup-missed-check")
          machine.succeed("journalctl -u borgbackup-missed-check | grep -q 'broken: no success recorded; starting'")
          assert len(posts()) == 1, posts()

      with subtest("a job without a success in missedAfterHours posts one MISSED message"):
          machine.succeed(f"touch --date '-30 hours' {state}/good.last-success")
          machine.succeed("systemctl start borgbackup-missed-check")
          missed = posts()[1:]
          assert len(missed) == 1, missed
          assert "MISSED on machine: job good has not succeeded for 30 hours" in missed[0], missed

      with subtest("the missed check does not repeat itself"):
          machine.succeed("systemctl start borgbackup-missed-check")
          assert len(posts()) == 2, posts()

      with subtest("after a new success and a new gap, it posts again"):
          machine.succeed(f"rm {state}/good.last-success")
          machine.succeed("systemctl start borgbackup-job-good")
          machine.wait_until_succeeds(f"test -e {state}/good.last-success", timeout=120)
          machine.succeed("systemctl start borgbackup-missed-check")
          assert len(posts()) == 2, posts()
          # Move both times back, keeping their real order: the earlier alert, then the success.
          machine.succeed(f"touch --date '-28 hours' {state}/good.missed-alerted")
          machine.succeed(f"touch --date '-27 hours' {state}/good.last-success")
          machine.succeed("systemctl start borgbackup-missed-check")
          assert len(posts()) == 3, posts()
          assert "job good has not succeeded for 27 hours" in posts()[2], posts()

      with subtest("without a webhook URL the alert unit fails and says why"):
          machine.succeed("rm /var/lib/vault/broken-webhook-url")
          machine.fail("systemctl start borgbackup-failed@broken")
          machine.succeed("journalctl -u borgbackup-failed@broken | grep -q 'webhook-url is missing or empty'")
          assert len(posts()) == 3, posts()

      with subtest("sshKeyFromVault: the copy unit installs the key, or names the missing Vault field"):
          # Stand in for what the job's vault-agent renders.
          machine.succeed("mkdir -p /tmp/detsys-vault")
          machine.succeed("echo test-passphrase > /tmp/detsys-vault/keyed-borg-passphrase")
          machine.succeed("echo ${webhookUrl} > /tmp/detsys-vault/keyed-webhook-url")
          machine.succeed("${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N ''' -f /tmp/detsys-vault/keyed-ssh-key")
          machine.succeed("${copyKeyed}")
          machine.succeed("test \"$(stat -c %a /var/lib/vault/keyed-ssh-key)\" = 600")
          machine.succeed("${pkgs.openssh}/bin/ssh-keygen -y -f /var/lib/vault/keyed-ssh-key")
          # A missing Vault field renders as a blank line.
          machine.succeed("echo > /tmp/detsys-vault/keyed-ssh-key")
          machine.fail("${copyKeyed} 2> /tmp/keyed.err")
          machine.succeed("grep -q 'set the field keyed_ssh_key of the Vault secret' /tmp/keyed.err")
    '';
  }
