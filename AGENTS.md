# FMF Agent Guide

Follow higher-priority and environment instructions first. This guide sets repository rules. Skills are short procedures derived from the [OKF docs](docs/index.md); the docs remain the source of truth, so when a procedure changes, update the doc first and then the skill that links to it. Load only the applicable skills. If the client cannot discover them, read the linked `SKILL.md` directly. Skills do not grant permissions. Have a maintainer review skill changes rather than turning an unverified workaround into standing procedure.

| Work | Skill | Derived from |
| --- | --- | --- |
| Add a machine (host) | [fmf-add-system](.agents/skills/fmf-add-system/SKILL.md) | `docs/NEW-SYSTEM.md` |
| Install or reinstall NixOS on disks | [fmf-install-nixos](.agents/skills/fmf-install-nixos/SKILL.md) | `docs/INSTALL-NIXOS.md` |
| Add a MicroVM or hypervisor | [fmf-add-microvm](.agents/skills/fmf-add-microvm/SKILL.md) | `docs/FLEET-TUTORIAL-VMS.md`, `docs/FLEET-RUNBOOK.md` |
| Change addresses, ports, zones, or move/retire/convert a VM | [fmf-fleet-operations](.agents/skills/fmf-fleet-operations/SKILL.md) | `docs/FLEET-RUNBOOK.md` |
| Onboard, install, update or recover a phone | [fmf-mobile-phone](.agents/skills/fmf-mobile-phone/SKILL.md) | `docs/PHONE-FIRST-INSTALL.md`, `docs/MOBILE.md` |
| Add a user to a host | [fmf-add-user](.agents/skills/fmf-add-user/SKILL.md) | `docs/MULTI-USER-HOSTS.md` |
| Add or change a module, suite, or archetype | [fmf-add-module](.agents/skills/fmf-add-module/SKILL.md) | `docs/HOW-FMF-WORKS.md`, `modules/nixos/services/README.md` |
| Give a host Vault secrets, change or rotate access | [fmf-vault-access](.agents/skills/fmf-vault-access/SKILL.md) | `docs/VAULT-RUNBOOK.md` |
| Add a user secret to Vault and enable it on a host | [fmf-user-secrets](.agents/skills/fmf-user-secrets/SKILL.md) | `modules/nixos/services/identity/user-secrets/README.md` |
| Run standalone NetBird, bootstrap access, or verify a relay | [fmf-netbird-standalone](.agents/skills/fmf-netbird-standalone/SKILL.md) | `modules/nixos/services/networking/netbird-standalone/README.md` |
| Change k3s bootstrap, Argo CD, or Kubernetes GitOps | [fmf-gitops](.agents/skills/fmf-gitops/SKILL.md) | `packages/kubernetes-gitops/*.md` |
| Write or verify OKF documentation or its indexes | [fmf-okf-docs](.agents/skills/fmf-okf-docs/SKILL.md) | `docs/OKF.md` |
| Independently review a GitLab merge request or branch | [fmf-review-merge-request](.agents/skills/fmf-review-merge-request/SKILL.md) | `AGENTS.md` |

## Scope and safety

- Work directly on `nixos` by default. Do not create, switch, or delete branches, create worktrees, or open merge requests unless the maintainer explicitly asks. If the checkout is not on `nixos`, ask before switching and preserve existing changes.
- Exploration, diagnosis, and review are read-only unless the user authorizes edits. Confirm the worktree and branch before writing. Preserve existing changes; ask before changing the requested scope, shared defaults, or public compatibility. Commit, push, open a merge request, merge, or deploy only with explicit authorization. A push can trigger downstream updates, GitOps reconciliation, or deployment; check [CI rules](.gitlab-ci.yml) and the target branch first.
- Fix reusable module behavior in FMF. Keep site-specific configuration in the downstream flake unless the task explicitly concerns an FMF-managed host or GitOps deployment. Use example addresses and names in public docs, tests, templates, and option descriptions; do not add site-specific defaults. Follow [Start here](docs/START-HERE.md) before copying host or archetype settings.
- Never put secrets in Git, logs, examples, or the Nix store. Use the existing [secrets and Vault conventions](docs/SECRETS.md). If access to Vault or another host is unavailable, give the operator redacted, host-specific steps instead of trying to bypass access limits. Do not run generated Disko scripts as a check; they can erase disks.

## Verification

- Verify effective config by evaluation, not by reading assignments alone. Ensure new files required by Nix are tracked before evaluating Git-backed flakes. Match the check and system architecture to the change; see [Common tasks](docs/COMMON-TASKS.md).
- When you, the agent, run build-capable Nix commands, use configured builders and caches with `-j0`. Do not put `-j0` in commands for the maintainer or in docs, READMEs and runbooks; humans use their normal Nix settings. Skills may keep `-j0` because agents run them. If the farm is unavailable, report the blocker; do not retry with local build slots. Build and activation are separate operations.
- Use `distill` for large non-interactive output when it is available and the input is safe to summarize. Ask a narrow question. Keep machine-readable output, exact evidence, and preflight results raw. A summary is not proof: check the underlying exit status and report failed, blocked, or unrun checks. If `distill` does not work, report that and inspect bounded raw output.
