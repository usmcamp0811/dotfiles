---
type: NixOS Module
title: Paseo daemon (fmf.services.ai.paseo-server)
description: Runs the Paseo daemon as a systemd service for one user, with a Vault password, no relay, and Claude Code, Codex and OpenCode as agent runtimes.
resource: ./default.nix
tags: [services, paseo, agents]
status: draft
---

# Paseo daemon (`fmf.services.ai.paseo-server`)

[Paseo](https://paseo.sh) is a daemon that starts and supervises coding agents (Claude Code, Codex,
OpenCode and others) and streams them to clients: the CLI, the desktop app and a browser UI. This module
runs the daemon (`paseo-server` from `pkgs.llm-agents.paseo`) for one user, next to or instead of
[`opencode-server`](../opencode-server/README.md). Clients use [`fmf.apps.paseo-remote`](../../../apps/paseo-remote/README.md).

```nix
fmf.services.ai.paseo-server = {
  enable = true;
  address = "0.0.0.0";        # a private or VPN interface; default 127.0.0.1
  openFirewall = true;
  vault-path = "secret/example/paseo-server";   # KV key `password`
  # Optional: share opencode-server's Claude login and provider keys.
  claudeConfigDir = config.fmf.services.ai.opencode-server.claudeAgent.configDir;
  environmentFiles = config.fmf.services.ai.opencode-server.environmentFiles;
};
```

## Why not upstream's `services.paseo` module

Upstream ships `nix/module.nix` in the Paseo repository. It is not used because it would need another pinned
input (llm-agents.nix packages Paseo but not the module), its only way to pass a password is the `environment`
option, which puts the password in the Nix store, and its relay is on by default. This module keeps the same
environment variables and adds the fmf Vault, credential and runtime conventions of `opencode-server`.

## What it sets up

| Item | Value |
|---|---|
| Unit | `paseo-server.service`, as `user`, in `workspaceDir` |
| Listen | `PASEO_LISTEN=<address>:<port>` (default `127.0.0.1:6767`) |
| State | `PASEO_HOME=dataDir` (default `~/.paseo`): `config.json`, agent history, `daemon.log`, Paseo worktrees under `worktrees/` |
| Password | Vault `vault-path` key `password` -> `PASEO_PASSWORD` in the unit's EnvironmentFile. The launcher refuses to start if it is missing, shorter than `minPasswordLength`, or contains anything but `A-Za-z0-9._~+/=-`. |
| Relay | `PASEO_RELAY_ENABLED=false` unless `relay.enable`. No outbound relay connection. |
| Browser UI | `PASEO_WEB_UI_ENABLED` from `webUI.enable` |
| Agent runtimes | `runtimePackages` (default Claude Code, Codex, OpenCode from `pkgs.llm-agents`) first on PATH, then the user's profile. Also installed system-wide for sign-in. |

Paseo passes its environment to every agent. The launcher removes `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`
and `OPENAI_API_KEY`, and an assertion rejects them in `environment` and `environmentFiles`, so Claude Code and
Codex use their subscription logins rather than billable API keys.

`settings` are merged into `$PASEO_HOME/config.json` at every start: declared keys win, keys written by the apps
or `paseo daemon config set` are kept. A `config.json` that is not valid JSON stops the start with a message.
The module declares one setting: Paseo's OpenCode agents get their own `XDG_DATA_HOME`
(`$PASEO_HOME/opencode-data`). That makes Paseo start its own OpenCode helper instead of attaching to another
OpenCode service of the same user, so it never shares that service's sessions database and never installs its
bridge plugin into `~/.config/opencode/plugins`. The OpenCode configuration (`~/.config/opencode`) is still
read. Integrations connected with `/connect` in the other OpenCode are not, since they live in its data directory.

## Sign in the agent runtimes

Subscription logins are interactive by design and are kept in the service user's home, which must be
persistent. Run on the **server host**, as the service user (replace `<service-user>` and `<service-home>`):

```bash
sudo -u '<service-user>' env -i HOME='<service-home>' PATH=/run/current-system/sw/bin \
  /run/current-system/sw/bin/bash --noprofile --norc
umask 077
# Claude Code (Pro/Max/Ultra). Skip if claudeConfigDir points at a login that already works.
CLAUDE_CONFIG_DIR='<claudeConfigDir or ~/.claude>' claude auth login --claudeai
CLAUDE_CONFIG_DIR='<claudeConfigDir or ~/.claude>' claude auth status --text
# Codex (ChatGPT plan). --device-auth prints a URL and a code; open the URL on any machine.
codex login --device-auth
codex login status
exit
```

Expect a Claude subscription login (not Console) and `Logged in using ChatGPT` (not an API key). Codex stores its
login in `~/.codex/auth.json`. Paseo reads both when it starts an agent; a running agent keeps the login it
started with, so start a new agent after signing in again. Then restart nothing: new agents pick it up.

## Operate

```bash
systemctl status paseo-server
journalctl -u paseo-server -b --no-pager -n 100
curl -s -o /dev/null -w '%{http_code}\n' http://<address>:<port>/api/health   # 200 without a password
env -u PASEO_PASSWORD paseo --host <address>:<port> ls     # must fail: "Password required"
paseo-remote provider diagnostic claude                     # from a client: runtime found and signed in
paseo-remote provider diagnostic codex
```

| Symptom | Check |
|---|---|
| Unit fails at once | `journalctl -u paseo-server`: missing or short Vault password, or invalid `config.json`. |
| Clients get `Password required` / `Incorrect password` | Client and server read different Vault values; compare their sources. |
| A provider is missing in the app | `which claude codex opencode` as the service user; then **Settings -> Host -> Providers -> Refresh**. |
| Claude or Codex asks to sign in | Repeat the sign-in above, then start a new agent. |

**Security.** The password is sent on every connection. Without the relay, a direct connection is plain
WebSocket: use a trusted LAN, a VPN, or a TLS reverse proxy. The daemon and every agent run as the same user,
so file permissions do not protect the logins from the agents. Do not share the password or the Claude or ChatGPT
logins with other people.

## Disable or roll back

Set `enable = false` and rebuild. Only `paseo-server.service`, its port and its vault-agent sidecar go away.
`dataDir`, Paseo worktrees and the Codex and Claude logins stay in the home directory; remove them by hand if
wanted (`codex logout`, `claude auth logout`, then the directories). An OpenCode server is not affected.

## Test

```bash
nix build -j0 --no-link .#checks.x86_64-linux.paseo-server
```

The check evaluates this module next to `opencode-server` and both remote clients, and proves that enabling
Paseo does not change the OpenCode units. It then runs the real launcher and `paseo-remote` against a stand-in
`paseo` binary: the password gate, the removal of API-key variables, the `config.json` merge and the client's
endpoint selection. It does not run a real daemon or agent.
