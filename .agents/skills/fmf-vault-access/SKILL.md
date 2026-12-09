---
name: fmf-vault-access
description: Give a host or service access to Vault secrets in fmf - vault-agent templates, regenerating svc-* policies with vault-access, AppRoles named for the host, and the operator steps to issue role-id and secret-id. Use when a host or MicroVM needs secrets, when access changes, or for policy narrowing, role retirement, or credential rotation.
---

# Vault access for a host

Sources of truth: [Vault runbook](../../../docs/VAULT-RUNBOOK.md), [Vault AppRoles](../../../docs/VAULT-APPROLES.md), [secrets guide](../../../docs/SECRETS.md), [`vault-access` README](../../../packages/scripts/vault-access/README.md). In this repo `<vault-dir>` is `systems/x86_64-linux/daly/vault/`.

You have no Vault access. Never log in, read secrets, or put a `role-id`, `secret-id` or secret value in Nix, Git or logs; the store is world-readable. Write the repo change, then give the operator redacted commands.

## Add a host or service that needs secrets

1. Enable the module that uses vault-agent, or declare `fmf.services.identity.vault-agent.services.<name>` with templates. The `{{ with secret "..." }}` paths in templates **are** the access specification.
2. Regenerate the policies (no Vault needed):

   ```bash
   nix run -j0 .#vault-access -- --show <host>   # what the host would get; writes nothing
   nix run -j0 .#vault-access                    # writes policies/svc-*.hcl and generated/*.nix
   git diff <vault-dir>
   nix run -j0 .#vault-access -- --check
   ```

   A changed `svc-*` file for a service you did not touch means a module reads more or less: report it. Never edit `svc-*.hcl` or `generated/*.nix` by hand.
3. The role is named for the host and created from the generated map. List it in `approles.nix` only to attach a hand-written policy (lowercase name, for reads the generator cannot see).
4. For a MicroVM, add `boot.after = ["vm-vault"]` when it shares a hypervisor with the Vault VM; the credentials directory is on the hypervisor ([fmf-add-microvm](../fmf-add-microvm/SKILL.md)).
5. Give the operator, in order, [Add a host steps 4 to 6](../../../docs/VAULT-RUNBOOK.md#add-a-host-or-a-service-that-needs-secrets): deploy the Vault host (a Vault MicroVM restart seals Vault), issue `role-id`/`secret-id` into `/persist/system/var/lib/vault/<host>/` (mode 0400, root), deploy the host, then check `detsys-vaultAgent-<service>` and `vault-access --audit --brief`.

## Other jobs

| Job | Runbook section |
| --- | --- |
| Change what a host reads | [Change the template, not the policy](../../../docs/VAULT-RUNBOOK.md#change-what-a-host-can-read); agents must restart to get a new token |
| Remove a broad policy | [Narrow or remove a broad policy](../../../docs/VAULT-RUNBOOK.md#narrow-or-remove-a-broad-policy), one host at a time, evaluated before/after diff of `approles.nix` |
| Replace or retire a role | [Replace or retire a role](../../../docs/VAULT-RUNBOOK.md#replace-or-retire-a-role); make it inert (`token_policies = []`) before deleting |
| Rotate credentials | [Rotate or revoke credentials](../../../docs/VAULT-RUNBOOK.md#rotate-or-revoke-credentials); install the new secret-id before destroying the old |
| Audit drift | [Check health](../../../docs/VAULT-RUNBOOK.md#check-health) and [Converge](../../../docs/VAULT-RUNBOOK.md#converge-live-vault-with-the-repo) |

Never retire the policy agent's own role (`vm-vault` downstream) and never suggest `prune-approles = true` before the audit is clean. Symptoms: [Troubleshooting](../../../docs/VAULT-RUNBOOK.md#troubleshooting).
