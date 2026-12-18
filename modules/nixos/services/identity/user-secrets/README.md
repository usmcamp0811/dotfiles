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
Use only letters, digits and `_`, like the existing fields (`id_ed25519`, `passwords`).

## Add a secret and enable it on a host

Prerequisites: a Vault token that can write `secret/campground/users/<user>` (`vault login`), and a repo
checkout of the flake that defines the host. `<vault-dir>` is the directory that `vault-access` writes to
(fmf: `systems/x86_64-linux/daly/vault/`, Campground: `systems/x86_64-linux/vm-vault/vault/`).

1. **Write the field to Vault first.** Deploy only after the field exists; until then the user's render
   does not produce the file correctly. Check if the user's secret already exists (this shows versions,
   not values):

   ```bash
   vault kv metadata get -mount=secret/campground users/<user>
   ```

   If it exists, use `patch`. `put` replaces the whole secret and deletes every other field of the user.

   ```bash
   # A file (SSH key, kubeconfig):
   vault kv patch -mount=secret/campground users/<user> <field>=@<path-to-file>
   # A typed value, kept out of shell history:
   read -rs value && printf %s "$value" | vault kv patch -mount=secret/campground users/<user> <field>=- ; unset value
   ```

   Use `vault kv put` with the same arguments only when the metadata command reports that no secret
   exists at that path.

2. **Add the field to the host.** In the host's `default.nix`, add `<field>` to
   `fmf.services.identity.user-secrets.users.<user>.files`. If the host does not have the module yet,
   add the block from [Configuration](#configuration). The user must exist on the host (the copy service
   runs `chown <user>`).

3. **Regenerate the Vault policies.** From the repo root (in a downstream flake:
   `nix run --inputs-from . fmf#vault-access`):

   ```bash
   vault-access --show <host>   # the host's policies; writes nothing
   vault-access                 # updates <vault-dir>/policies/svc-*.hcl and generated/*.nix
   git diff <vault-dir>
   ```

   - A new field for a user that the host already renders: no diff. The policy grants the whole
     per-user secret, not single fields. Go to step 5.
   - A user or host that is new to this module: a new or renamed `svc-user-secrets-<user>--*` policy and
     a changed `generated/service-policies.nix`. Commit them with the host change.

4. **Apply the policy change** (only when step 3 made a diff). Deploy the Vault host, or apply now with
   `vault-access --fix --apply`, as in the
   [Vault runbook](../../../../../docs/VAULT-RUNBOOK.md#converge-live-vault-with-the-repo). If the host
   has no AppRole credentials yet, first follow
   [Add a host](../../../../../docs/VAULT-RUNBOOK.md#add-a-host-or-a-service-that-needs-secrets),
   steps 3 to 5.

5. **Deploy the host.** Every switch fetches all fields again, so no manual restart is needed.

6. **Verify** on the host, without printing the value:

   ```bash
   systemctl status 'user-secrets-<user>' '*vaultAgent*user-secrets-<user>*' --no-pager
   sudo ls -l /var/lib/vault/users/<user>/                # <field> is present, mode 0400, owner <user>
   sudo test -s /var/lib/vault/users/<user>/<field> && echo non-empty
   ```

To change a value later, repeat step 1 and switch the host again (or restart the two units, see
[Troubleshooting](#troubleshooting)). To remove a field, delete it from `files` and switch; the
[Cleanup](#cleanup) deletes the file. Rollback: revert the host change and switch; the old generation's
`files` list applies again. The value in Vault is not changed by a rollback.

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
