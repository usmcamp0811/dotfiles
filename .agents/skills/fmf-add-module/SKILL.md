---
name: fmf-add-module
description: Add or change an fmf NixOS or Home Manager module - fmf.* options with mkOpt/mkBoolOpt, enable gating, the services/<category>/<name> layout, the module README, and evaluating it on a host. Use when asked to add a service, tool, feature, suite, or archetype, or to change a module's options.
---

# Add or change a module

Sources of truth: [The one pattern every module follows](../../../docs/HOW-FMF-WORKS.md#the-one-pattern-every-module-follows), [service module organization](../../../modules/nixos/services/README.md), [option migration guide](../../../modules/nixos/services/MIGRATION.md). Downstream modules: [Write your own modules](../../../docs/DOWNSTREAM-FLAKE.md#6-write-your-own-modules).

## Steps

1. Check that it does not already exist: read [`modules/index.md`](../../../modules/index.md) and the category index. Do not grep the tree to find a module.
2. Pick the location:
   - A NixOS service: `modules/nixos/services/<category>/<name>/default.nix`, option `fmf.services.<category>.<name>`. One category only; no category-level `default.nix`; no extra nesting. It is exported as `nixosModules."services/<name>"`, so `<name>` must be unique across categories.
   - Other NixOS modules: the matching area under `modules/nixos/` (`system`, `hardware`, `tools`, ...). Home Manager: `modules/home/`.
   - A group of modules: a suite (`fmf.suites.*`). A machine role: an archetype (`fmf.archetypes.*`). Do not add a feature to `suites.common`; every archetype pulls it in.
3. Copy the nearest working module in the same category. Shape: `cfg = config.fmf.<path>;`, options declared with `mkBoolOpt false ...` / `mkOpt type default "description"`, and `config = mkIf cfg.enable { ... };`. A module must do nothing until enabled.
4. Defaults and descriptions are public: example network (`192.168.50.0/24`, `example.com`) only, no real hosts, no secrets. Secrets come from vault-agent templates; follow [fmf-vault-access](../fmf-vault-access/SKILL.md) for what reads them.
5. Renaming or moving an option breaks downstream users. Keep the public name or add a rename with a warning, as covered by [the rename check](../../../checks/service-option-renames/default.nix), and update the migration guide.
6. Write `README.md` beside `default.nix` with OKF frontmatter (`type: NixOS Module` or `Home Manager Module`, `title` with the option path, one-sentence `description`, `resource: ./default.nix`) and run the index step in [fmf-okf-docs](../fmf-okf-docs/SKILL.md).
7. If the behavior needs proof beyond evaluation, add a check under `checks/<name>/default.nix`, copying the nearest existing check. Snowfall exposes it as `checks.<system>.<name>`.

## Verify

```bash
git add modules/nixos/<path>
nix eval --json .#nixosConfigurations.<host>.options.fmf.services.<category> --apply builtins.attrNames
nix eval --json .#nixosConfigurations.<host>.config.fmf.services.<category>.<name>.enable   # false unless the host enables it
nix eval --raw .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath
nix build -j0 --no-link .#checks.x86_64-linux.service-module-layout
```

Evaluate one host that enables the module and one that does not, and confirm the second is unchanged. Option errors: [When a command fails](../../../docs/COMMON-TASKS.md#when-a-command-fails).
