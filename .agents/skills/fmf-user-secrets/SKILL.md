---
name: fmf-user-secrets
description: Add a per-user secret (SSH key, API key, kubeconfig, password) to Vault under secret/campground/users/<user> and render it on a host with fmf.services.identity.user-secrets into /var/lib/vault/users/<user>/. Use when asked to add, change, remove or enable a user secret on a system.
---

# User secrets from Vault on a host

Source of truth: [user-secrets README, Add a secret and enable it on a host](../../../modules/nixos/services/identity/user-secrets/README.md#add-a-secret-and-enable-it-on-a-host). Policies and credentials: [fmf-vault-access](../fmf-vault-access/SKILL.md). In this repo `<vault-dir>` is `systems/x86_64-linux/daly/vault/`.

You have no Vault access. Never write, read or print a secret value, and never put one in Nix, Git or logs. Make the repo change and give the operator redacted commands.

## Steps

1. Pick the field name: letters, digits and `_` only (`.` or `-` breaks the template). One Vault secret per user holds all of that user's fields.
2. Give the operator step 1 of the README **to run before the deploy**: `vault kv metadata get` to check if the secret exists, then `vault kv patch` (never `put` on an existing secret: it deletes the user's other fields). Value from `@<file>` or stdin, never on the command line.
3. In `systems/<arch>/<host>/default.nix`, add the field to `fmf.services.identity.user-secrets.users.<user>.files`. If the module is new on the host, add the block from the README [Configuration](../../../modules/nixos/services/identity/user-secrets/README.md#configuration); `fmf.services.identity.vault-agent` must be enabled with the host's `role-id`/`secret-id`. The user must exist on the host.
4. Regenerate policies:

   ```bash
   nix run -j0 .#vault-access -- --show <host>
   nix run -j0 .#vault-access
   git diff <vault-dir>
   nix run -j0 .#vault-access -- --check
   ```

   A new field for an already-rendered user gives no diff (the policy covers the whole per-user secret). A new user or host gives a new `svc-user-secrets-<user>--*` policy: commit it, and tell the operator to apply it (deploy the Vault host, or `vault-access --fix --apply`) before the host deploy. A host with no AppRole yet: follow [fmf-vault-access](../fmf-vault-access/SKILL.md).
5. Evaluate:

   ```bash
   nix eval --json .#nixosConfigurations.<host>.config.fmf.services.identity.user-secrets.users
   ```

6. Give the operator the deploy order (Vault write, then Vault host if policies changed, then the host) and the README verify commands (`systemctl status`, `ls -l`, `test -s`; never `cat`).

Remove a field: drop it from `files`; the activation cleanup deletes the file. The field stays in Vault until the operator removes it. Symptoms: [Troubleshooting](../../../modules/nixos/services/identity/user-secrets/README.md#troubleshooting).
