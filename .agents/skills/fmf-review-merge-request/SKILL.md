---
name: fmf-review-merge-request
description: Independently review an FMF dotfiles GitLab merge request, branch, or patch for scope, Nix compatibility, infrastructure safety, verification, and operator impact. Use for read-only review, not implementation.
---

# Review an FMF change

Follow [AGENTS.md](../../../AGENTS.md). Record the exact head and intended base (or the working-tree state for a local review). Read the requested outcome, the full diff, the surrounding source, and the relevant docs. Treat author summaries and CI badges as claims to check against evidence.

Check each applicable area separately:

1. **Scope and ownership.** Match the changes to the request. Flag needless complexity or moving reusable behavior downstream or site-specific values into public defaults.
2. **Configuration and compatibility.** Trace affected options, exports, defaults, and consumers. Check what enabling a module does and what happens with it disabled. Check architecture-specific paths and registration of new inputs or files.
3. **Operational safety.** Check for secrets in output or the store, unsafe disk or data changes, bootstrap and GitOps ordering, changes in privileges, and CI or reconciliation side effects. Check what operators need before activation and whether they can recover. Use [fmf-gitops](../fmf-gitops/SKILL.md) for GitOps changes.
4. **Evidence and docs.** Check that tests and evaluations cover the actual change, not just its syntax, and that CI evidence applies to the reviewed head. Note which runtime behavior remains unverified. Check that docs and examples match the code.

Report findings first, most severe first, with file and line, impact, and a concrete correction. Then list evidence gaps and any checks you ran. Do not edit, post comments, approve, or merge as part of a review unless explicitly asked.
