---
type: NixOS Module
title: OpenCode headless server (fmf.services.ai.opencode-server)
description: Runs `opencode serve` as a systemd service behind HTTP basic auth, with the password from Vault, and a watchdog that restarts it when it hangs.
resource: ./default.nix
tags: [services, opencode, agents]
status: draft
---

# OpenCode headless server (`fmf.services.ai.opencode-server`)

Runs OpenCode 2's `opencode serve` for one user, protected by HTTP basic auth (user `opencode`). The
password is read from Vault by a vault-agent sidecar and handed to the process as `OPENCODE_PASSWORD`; the
launcher refuses to start with a missing, short, or awkward password, because without one OpenCode invents a
random password that clients cannot know. Clients connect with `fmf.apps.opencode-remote`
(`opencode --server`).

OpenCode 2 serves its web app without authentication at every path outside `/api`, `/auth` and
`/openapi.json`, so a request to an unknown path answers `200`. Check authentication on an API route:
`curl -s -o /dev/null -w '%{http_code}\n' http://<host>:<port>/api/info` must print `401`.

```nix
fmf.services.ai.opencode-server = {
  enable = true;
  openFirewall = true;
  # watchdog.enable = true;   # the default
};
```

## Claude subscription

Set `claudeAgent.enable = true` for a server used only by the Claude subscription owner. This installs
Claude Code from `pkgs.llm-agents.claude-code` and tells OpenCode where to find it through
`OPENCODE_CLAUDE_PATH`. OpenCode 2.5.1 includes the Claude Agent SDK; no OpenCode Anthropic OAuth plugin or
separate SDK package is needed. Claude Code 2.1.248 or later is required. The model list comes from the
connected Claude login, not from a static Nix list. This works when the client attaches to a server that
can run Claude Code locally, not when an OpenCode remote workspace runs the project elsewhere.

The server creates `$HOME/.local/state/opencode-claude` with mode `0700` and uses it as
`CLAUDE_CONFIG_DIR`. Persist the service user's home and exclude this directory from untrusted backups.
Claude Code performs login and refresh and stores its Linux credential file with mode `0600`. Do not copy
OAuth tokens into Vault, a project, or OpenCode configuration. Tools and the server run as the same user:
file permissions do not protect this login from code running as that user. Use only trusted projects,
plugins, clients, and transport. Do not share the server password or a subscriber's login with other users.
See the [Anthropic usage and authentication rules](https://code.claude.com/docs/en/legal-and-compliance#usage-policy).

After activation, open a terminal on the **server host**. Replace `<service-user>` and `<service-home>`
with the configured user and their absolute home path:

```bash
sudo -u '<service-user>' env -i HOME='<service-home>' PATH=/run/current-system/sw/bin \
  /run/current-system/sw/bin/bash --noprofile --norc
umask 077
cd "$HOME"
export CLAUDE_CONFIG_DIR="$HOME/.local/state/opencode-claude"
/run/current-system/sw/bin/claude auth login --claudeai
/run/current-system/sw/bin/claude auth status --text
exit
```

Use Anthropic's browser flow and confirm a Claude subscription, not Console or cloud login. Do not
record the terminal or share its login URL or codes. From an attached client, open `/connect`, choose
**Claude Agent**, then choose a model under **Claude Agent** in `/models`. This registers the integration
on the server; it does not sign the client in. Repeat the login and `/connect` after an expired or revoked
login. If the provider fails, check the Claude Code version, directory ownership and mode, and
`journalctl -u opencode-server`; do not share raw logs or authentication status without redaction.

The Claude launcher checks for a stored `claude.ai` login before starting inference, refuses environment
and provider overrides for other credentials and endpoints, and drops the server password and other
configured provider variables from the Claude child. It does not change OpenCode's other providers.
Subscription usage limits and any account-level paid extra usage settings still apply.

Run the credential-handling regression check with:

```bash
nix build -j0 --no-link .#checks.x86_64-linux.opencode-claude-agent
```

## Watchdog

`Restart=on-failure` restarts a server that exits. It cannot see one that is still running but no longer
answering (a hung event loop, a wedged runtime), which looks fine to systemd and dead to every client. The
watchdog covers that case with systemd's own watchdog (`Type=notify`, `WatchdogSec`):

1. A small supervisor (`supervise.sh`) runs the server and tells systemd it is **ready** only once an
   authenticated `GET /api/info` answers 2xx, so a unit is not `active` before it serves anything.
2. While serving, it probes every `interval` seconds. A healthy answer is a proof of life sent to systemd.
   No answer means no proof of life.
3. After `failures` probes' worth of silence systemd restarts the unit (which also kills the frozen
   process), and `Restart=on-failure` brings it back.

The probe uses the server's own credentials, passed to `curl` on its standard input, never on a command line.
A probe is a status code only; nothing from the response is read or logged.

| Option | Default | Meaning |
|---|---|---|
| `watchdog.enable` | `true` | Turn the whole thing off to get the plain `exec` behaviour back. |
| `watchdog.path` | `/api/info` | Path probed. Any 2xx counts. OpenCode 2 answers `503` while starting. OpenCode 1 used `/global/health`. |
| `watchdog.interval` | `30` | Seconds between probes. |
| `watchdog.timeout` | `15` | Seconds a probe may take. Generous on purpose. |
| `watchdog.failures` | `4` | Probes that may fail in a row. With the defaults a hang is acted on after about three minutes (`(interval + timeout) * failures`). |
| `watchdog.startupGrace` | `120` | Seconds the server may take to start answering; after that the start fails. |

**It restarts the server, and with it every running session.** The numbers are deliberately slow so that a
machine that is merely busy (a long build in the same VM) does not look like a dead server. Lower
`failures` only if hangs are more common than slow stretches.

A stop does not wait for a hung server to honour SIGTERM: `TimeoutStopSec` is 20 seconds instead of the
default 90.

Checked by `checks/opencode-server-watchdog`, a NixOS VM test that builds its unit from the same helper
(`watchdog.nix`) and runs a stand-in that answers like `opencode serve`: a healthy server is left alone for
several watchdog periods, a frozen one (`SIGSTOP`) is restarted by the watchdog, a killed one is restarted,
a stop is prompt and leaves nothing behind, and a server that never answers fails its start with a clear
message.
