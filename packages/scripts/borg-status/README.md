# borg-status

Shows the state of every NixOS `services.borgbackup` job (and so every
`fmf.services.storage.borgbackup` job) on a list of hosts, in one table.

```sh
nix run "gitlab:usmcamp0811/dotfiles/nixos#borg-status" -- <host>...
```

`--name <address>=<name>` shows `<name>` in the `COPY ON` column for repositories at `<address>`.

- It asks all hosts at the same time over SSH, as your own user. The SSH key must work without a prompt.
  The host that it runs on is read directly.
- It is read-only and does not need root. Your user must be able to read the journal on each host
  (group `wheel`, `adm` or `systemd-journal`).
- It reads systemd and the journal, not the repositories, so a running backup does not block it.
- It exits with 1 when a job has a problem. The reasons are below the table.

| Status | Meaning |
| --- | --- |
| `OK` | The last run was good and is less than 26 hours old. |
| `RUNNING` | A backup is in progress. `LAST GOOD BACKUP` is the run before it. |
| `FAILED` | The last finished run failed. The last line of its log is below the table. |
| `STALE` | The last good run is more than 26 hours old. |
| `UNKNOWN` | The journal has no finished run from the last 30 days, or your user cannot read the journal. |
| `NO ANSWER` | SSH failed or the host has no borg jobs. Try `ssh <host>` by hand. |

A run that someone stopped does not count as good or failed, although systemd reports it as a success.

`collect.sh` runs on each host and prints one line per job. `borg-status.sh` prints the table.
