---
type: NixOS Module
title: Borg Backup jobs with Vault passphrases and failure alerts (fmf.services.storage.borgbackup)
description: fmf.services.storage.borgbackup runs NixOS borgbackup jobs, reads each job's passphrase from Vault, writes Prometheus textfile metrics, and can post to a Mattermost webhook when a job fails or is missed.
resource: ./default.nix
tags: [services, storage, backups, borg, vault, mattermost, alerts]
---

# Borg Backup

`fmf.services.storage.borgbackup` wraps the NixOS `services.borgbackup.jobs` module. For each job in
`jobs.<name>` it:

- creates the NixOS job `borgbackup-job-<name>` (service and timer, `startAt`);
- runs a vault-agent service `<name>` that renders the passphrase from the key `<name>` of the secret
  at `vault-path` (default `secret/campground/borg`), and copies it to
  `/var/lib/vault/<name>-borg-passphrase`. Point `encryption.passCommand` at that file;
- writes `borg_backup_success` and `borg_backup_last_run` to `<fileExporterDir>/borg-backup-<name>.prom`
  (the default `postHook`) for the Prometheus node exporter;
- with `sshKeyFromVault = true`, also renders the job's SSH private key (see below).

## SSH key from Vault (`sshKeyFromVault`)

A job that logs in to its repository server over SSH should use a key that does only that. Do not
use the host's SSH host key (it proves the host's identity to SSH clients) or a person's key.

With `jobs.<name>.sshKeyFromVault = true`:

- the job's vault-agent service renders the field `<name>_ssh_key` of the secret at `vault-path`. It
  is the same secret as the passphrase, so the job's Vault policy does not change;
- the copy unit `<name>.service` installs it as `/var/lib/vault/<name>-ssh-key`, mode 0600. If the
  rendered file holds no private key (the field is missing), the unit fails and its journal names the
  field to set.

Point the job's `BORG_RSH` at the file. Pin the server's host key instead of
`StrictHostKeyChecking=no`:

```nix
jobs.example_local = {
  sshKeyFromVault = true;
  environment.BORG_RSH = "ssh -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=<file with the server's host key> -i /var/lib/vault/example_local-ssh-key";
  # ...
};
```

Create the key on a workstation with Vault access. Keep the private key on a tmpfs and out of shell
history. `kv patch` adds the field and keeps the other fields. Replace `<vault-path>` and `<name>`:

```sh
umask 077; d=$(mktemp -d -p /dev/shm)
ssh-keygen -q -t ed25519 -N '' -C '<name>' -f "$d/key"
vault kv patch <vault-path> <name>_ssh_key=@"$d/key"
cat "$d/key.pub"        # authorize this public key on the repository server
rm -rf "$d"
```

To replace a key, run the same commands, authorize the new public key, deploy the server, then run
`sudo systemctl restart <name>.service` on the client (or wait for vault-agent to re-render it).

## Alerts

With `alerts.enable = true`, the host posts to a Mattermost (or Slack-compatible) incoming webhook:

| Event | Unit that posts | Message |
| --- | --- | --- |
| A job run fails (non-zero exit, borg warnings included, killed, timed out) | `borgbackup-failed@<name>.service`, started by the job's `OnFailure=` | `Borg backup FAILED on <host>: job <name>` and the last 15 log lines of that run |
| A job has had no successful run for `alerts.missedAfterHours` (default 26) | `borgbackup-missed-check.service`, run every hour by its timer | `Borg backup MISSED on <host>: job <name> has not succeeded for <N> hours` |

"Missed" covers what a failure alert cannot see: the timer did not fire (host off at the scheduled
time; NixOS borg timers are not `Persistent`), the job was removed from the timer list, or a run hangs.
A job that keeps failing also gets one "missed" post once it reaches `missedAfterHours`.

The missed check posts once per gap. It posts again only after the job succeeds and then goes stale
again. Failure posts are not rate-limited: one per failed run.

### How it works

```text
borgbackup-job-<name>  --OnSuccess-->  borgbackup-succeeded@<name>  touch /var/lib/borgbackup-alerts/<name>.last-success
                       --OnFailure-->  borgbackup-failed@<name>     borgbackup-alert-post -> webhook

borgbackup-missed-check.timer (hourly) -> borgbackup-missed-check
    for each job: age of <name>.last-success >= missedAfterHours, and not yet posted for this gap
        -> borgbackup-alert-post -> webhook; touch <name>.missed-alerted
```

- The webhook URL is the key `webhook_url` of the **same** Vault secret as the passphrases
  (`vault-path`). Each job's vault-agent service renders it, and the copy unit `<name>` copies it to
  `/var/lib/vault/<name>-webhook-url`. Because the job already reads that secret, its Vault policy does
  not change. Alerts do not need Vault at run time.
- `/var/lib/borgbackup-alerts` holds the state. On a host with an ephemeral root, persist it.
  If a `<name>.last-success` file is missing (new job, lost state), the check creates it and
  starts the window then, instead of posting at once. A job that never succeeds is reported
  `missedAfterHours` later.
- A host that is down cannot post. Monitor host availability separately.

### Enable alerts

1. Create an incoming webhook in Mattermost for the alerts channel
   (**Integrations > Incoming Webhooks > Add**, pick the channel). Copy the URL.
2. Store it in Vault. `kv patch` adds the key and keeps the passphrase keys. Run on a workstation with
   Vault access; the command asks for the value, so it does not go into shell history:

   ```sh
   printf 'Mattermost webhook URL: '; read -rs url; echo
   vault kv patch <vault-path> webhook_url="$url"; unset url
   ```

3. Enable it on the host:

   ```nix
   fmf.services.storage.borgbackup = {
     enable = true;
     alerts.enable = true;
     # alerts.missedAfterHours = 26;  # raise it for jobs that run less often than daily
     jobs.example_offsite = { ... };
   };
   ```

4. Deploy the host. Then check, on the host:

   ```sh
   ls -l /var/lib/vault/*-webhook-url                      # one non-empty file per job
   systemctl list-timers borgbackup-missed-check --no-pager
   sudo systemctl start borgbackup-failed@<job>.service     # posts a test "FAILED" message
   ```

   The last command posts a real message, with the log of the job's last run. Expected: the message
   is in the channel and the unit ends without error.

### Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| `borgbackup-failed@<job>` or `borgbackup-missed-check` is in `systemctl --failed` | The post failed. `journalctl -u <unit>` shows why and the alert text. |
| Journal: `...-webhook-url is missing or empty (set key webhook_url in Vault ...)` | The key is not in Vault, or the copy unit did not run. Add the key (step 2), then `sudo systemctl restart <job>.service` (the copy unit) and check `/var/lib/vault/<job>-webhook-url`. |
| Journal: `posting the alert ... failed` with a curl error | Network, Mattermost down, or a deleted webhook (HTTP 400/404). Test with the URL from the file. |
| No post although a job did not run | Run `sudo systemctl start borgbackup-missed-check` and read its journal. It names each job it skips and why (`starting the window`, `alert already posted`). |
| Posts every night for the same job | The job fails every night. `journalctl -u borgbackup-job-<job>`. |

To silence alerts, set `alerts.enable = false` and deploy. To reset the missed state of a job, remove
`/var/lib/borgbackup-alerts/<job>.*`.

### Test

`checks/borgbackup-alerts` runs real borg jobs in a NixOS VM with a stand-in webhook and checks every
row of the table above. Run it on the build farm:

```sh
nix build --no-link -L .#checks.x86_64-linux.borgbackup-alerts
```
