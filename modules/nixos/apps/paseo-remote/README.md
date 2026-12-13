---
type: NixOS Module
title: Paseo remote client (fmf.apps.paseo-remote)
description: Installs a paseo-remote command that runs the Paseo CLI against a remote paseo-server, and optionally the Paseo desktop app.
resource: ./default.nix
tags: [apps, paseo, agents]
status: draft
---

# Paseo remote client (`fmf.apps.paseo-remote`)

Installs `paseo-remote`: the Paseo CLI with the server endpoint and password already set, for a daemon run by
[`fmf.services.ai.paseo-server`](../../services/ai/paseo-server/README.md). It is the Paseo counterpart of
`fmf.apps.opencode-remote`. With `desktop.enable` it also installs the Paseo desktop app (Electron).

```nix
fmf.apps.paseo-remote = {
  enable = true;
  host = "192.168.50.10:6767";   # the server's address and port
  desktop.enable = true;         # graphical hosts only
};
```

The password comes from the existing per-user secrets path: `fmf.services.identity.user-secrets` renders Vault
key `paseo_server_password` of `secret/<mount>/users/<user>` to `passwordFile`. Write it with the same value as
the server's `vault-path` before deploying, or the user-secrets render for that user fails.

## Use

The wrapper sets `PASEO_HOST` and `PASEO_PASSWORD` and passes every argument to `paseo`:

With no arguments it runs `ls`. Do not run plain `paseo` with no arguments on a client: that starts Paseo's
first-time setup and a daemon on the client itself.

```bash
paseo-remote ls -a                                   # agents on the server
paseo-remote run --provider claude --cwd /home/<user>/code/<project> "explain the README"
paseo-remote attach <agent-id>                       # follow an agent's output
paseo-remote send <agent-id> "continue"              # resume it
PASEO_REMOTE_HOST=other:6767 paseo-remote ls         # another server, this time only
```

`--cwd` is a path **on the server**. Run `paseo-remote --help` for every command.

## Desktop app

The app stores hosts in its own settings and cannot be configured from Nix. Once per user:

1. Start **Paseo** (`paseo-desktop`). Upstream's app starts its own daemon on the machine it runs on by
   default, so agents would run locally. The installed launcher prevents that: it keeps the app's profile in
   `~/.config/paseo-remote-desktop` and sets `daemon.manageBuiltInDaemon = false` in its
   `desktop-settings.json` at every start. If a local host still appears from an earlier run, remove it in
   the app, and stop a leftover local daemon with `paseo-remote daemon stop`.
2. **Settings -> Add host -> Direct connection**: the server's address and port, **Use SSL** off, and the
   password (`cat /var/lib/vault/users/$USER/paseo_server_password`).

## Troubleshooting

| Message | Fix |
|---|---|
| `cannot read .../paseo_server_password` | `systemctl status user-secrets-<user>`; the Vault key is missing. |
| `Password required` / `Incorrect password` | The client and server Vault values differ. |
| `Cannot connect to daemon` | `curl -s -o /dev/null -w '%{http_code}\n' http://<host>/api/health` must print `200`; otherwise check the server unit and firewall. |
