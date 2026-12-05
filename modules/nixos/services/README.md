---
type: Guide
title: NixOS service module organization
description: Find NixOS service implementations and option paths by category, and migrate from flat option names.
---

# NixOS service module organization

Browse the categories in the [service index](index.md). Each service has one primary
location. Service options follow `fmf.services.<category>.<directory>`: for example,
`ai/strata` declares `fmf.services.ai.strata` and is still exported as
`nixosModules."services/strata"`. A category is not an enable switch.
See the [migration guide](MIGRATION.md) for the old names, compatibility warnings,
and complete source inventory.

Each category inventory lists every module directory. Entries link to a module
guide when one exists; a plain name identifies a directory without a guide.

1. Place new modules in their primary functional category.
2. Match service option paths to the category and directory; keep existing public module names stable.
3. Use [suites](../suites/) to compose services and archetypes to define a machine's primary purpose. Do not add category-level `default.nix` files.
4. Do not duplicate modules across categories.
5. Keep module-specific assets, helpers, and guides in the module directory.
6. Do not add another level of nesting without a demonstrated organizational benefit.

Downstream flakes should use the public `nixosModules` exports rather than
import implementation paths from this repository. Source and option paths moved;
existing public module names did not.
