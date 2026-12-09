---
name: fmf-okf-docs
description: Write, update, or verify FMF Open Knowledge Format docs in docs, modules, or systems. Use for OKF frontmatter, generated indexes, trust metadata, and rendered site checks.
---

# Maintain FMF knowledge

1. Follow [AGENTS.md](../../../AGENTS.md) and the repository's [OKF guide](../../../docs/OKF.md). Start at the affected bundle's index. Put durable facts next to the owning guide, module, or host. Keep `AGENTS.md` and `.agents/skills/` outside the OKF bundles; link to the fact instead of copying it into a skill.
2. Confirm the fact against source or appropriate evidence. Preserve the frontmatter conventions and only add trust fields backed by real evidence. Update the bundle log when the change is something a reader needs to know.
3. From the repository root, regenerate the affected bundle's indexes when adding or moving a page or changing its indexed metadata. Substitute `docs`, `modules`, or `systems` for `BUNDLE` in `nix run -j0 .#okf -- index --write BUNDLE`. Inspect the generated diff; do not edit indexes by hand.
4. Run `nix run -j0 .#okf -- check docs modules systems` for bundle validation. For changes involving rendering, site navigation, or links in published content, run `nix build -j0 --no-link .#checks.x86_64-linux.okf` with the configured farm. Distinguish warnings from errors and pre-existing warnings from new ones. Do not claim that a local link review verifies the rendered site.
