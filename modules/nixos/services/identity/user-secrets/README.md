---
type: NixOS Module
title: User secrets from Vault (fmf.services.identity.user-secrets)
description: Renders per-user secrets from Vault into /var/lib/vault/users/<user>, re-fetches them on every switch, and deletes ones no longer configured.
resource: ./default.nix
tags: [services, user-secrets]
---

# User secrets from Vault

## Overview

`fmf.services.identity.user-secrets` fetches named fields from one Vault KV secret per user and writes
each field to its own file in `/var/lib/vault/users/<user>/` (directory `0700`, files `0400`, owned by
the user). Other modules read from there: the shell sources `passwords`, the SSH client uses
`id_mldsa44_ed25519`, and the llama.cpp, Strata, opencode and Crystal Forge MCP clients read their API
keys and tokens.

This module is the only writer of `/var/lib/vault/users`, and it removes anything there that is not
configured (see [Cleanup](#cleanup)). Do not put files there by hand.

## Configuration

```nix
fmf.services.identity.vault-agent.enable = true;   # supplies the AppRole role-id / secret-id paths

fmf.services.identity.user-secrets = {
  enable = true;
  users.alice.files = [ "id_ed25519" "passwords" "kubeconfig" ];
};
```

Each name in `files` is a field of the Vault secret `<vault-path>/<user>` and becomes the file
`/var/lib/vault/users/<user>/<name>`. With the defaults, `alice`'s fields are read from the KV v2 mount
`secret/campground`, secret `users/alice`. Add a field without overwriting the others:

```bash
vault kv patch -mount=secret/campground users/alice api_key=@./api_key   # patch, never put
```

| Option | Default | Meaning |
| --- | --- | --- |
| `enable` | `false` | Turn the module on. |
| `users.<user>.files` | `{}` | The fields to render for each user. |
| `vault-path` | `secret/campground/users` | Path of the per-user secrets; the user name is appended. |
| `kvVersion` | `v2` | KV engine version (`v1` or `v2`). |
| `vault-address`, `role-id`, `secret-id` | from `fmf.services.identity.vault-agent.settings.vault` | Vault address and AppRole credential files. |

Field names cannot contain a period (`.`): the Vault template fails and the error is hard to trace.

## How it works

For each user there are two units:

1. `detsys-vaultAgent-user-secrets-<user>` runs a Vault Agent (AppRole login) that renders each field
   into its private `/tmp/detsys-vault/<user>-<field>`. That `/tmp` is the agent's own (`PrivateTmp`), so
   the rendered copies disappear when the agent stops.
2. `user-secrets-<user>` (oneshot, joined to the agent's namespace) empties
   `/var/lib/vault/users/<user>`, copies the rendered files in with the right owner and mode, then
   restarts `home-manager-<user>` (if that unit exists) so anything Home Manager copies from there, such
   as keys in `~/.ssh`, is refreshed too.

The activation script `user-secrets-refresh` restarts both units on every `nixos-rebuild switch`, so a
changed value in Vault is picked up on the next switch even when the configuration did not change. When
a field changes in Vault while the agent is running, the agent restarts the copy service by itself.

## Cleanup

The activation script `user-secrets-prune` runs at every switch and every boot. It does not need Vault
or any unit, so it works when Vault is unreachable too. In `/var/lib/vault/users` it removes:

- a user's directory when that user is no longer in `users`, or when the module is turned off (then
  everything there is removed);
- a file that is no longer in its user's `files` list.

Each removal is logged as `user-secrets: removing <path> (...)`; check with
`journalctl -b | grep 'user-secrets:'`. Symlinks are never followed, so nothing outside
`/var/lib/vault/users` is deleted.

What it does not remove:

- copies made outside `/var/lib/vault/users`, for example the `~/.ssh` copies made by the Home Manager
  `sshKeys` activation: delete those by hand;
- the field in Vault: remove it with `vault kv patch` (or a new version without it).

## Troubleshooting

```bash
systemctl status 'user-secrets-*' '*vaultAgent*user-secrets-*'
journalctl -u 'detsys-vaultAgent-user-secrets-*' -b     # Vault login and template errors
ls -l /var/lib/vault/users/<user>/
sudo systemctl restart '*vaultAgent*user-secrets-<user>*' user-secrets-<user>.service   # fetch again now
```

The host's AppRole needs read access to `<vault-path>/<user>` (on KV v2:
`secret/campground/data/users/<user>`); the generated `svc-user-secrets-<user>*` policies grant it.
