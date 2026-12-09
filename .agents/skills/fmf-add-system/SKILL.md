---
name: fmf-add-system
description: Add a new NixOS host (system) to fmf or a downstream flake - systems/<arch>/<host>/ with default.nix and hardware.nix, the main user's home, an optional fleet host.nix record, and evaluation before deploy. Use when asked to add a machine, laptop, server, or desktop. For a MicroVM use fmf-add-microvm; for installing onto blank disks use fmf-install-nixos.
---

# Add a system

Source of truth: [Add a system to your flake](../../../docs/NEW-SYSTEM.md). Background: [How fmf is put together](../../../docs/HOW-FMF-WORKS.md#how-a-host-is-assembled). Read the tutorial for the full file templates; this skill lists the steps and the mistakes to avoid.

## Ask first

- Host name, architecture (`x86_64-linux`, `aarch64-linux`, ...), main user, and whether the machine already runs NixOS or will be installed with disko.
- Does it belong in fmf (a host fmf deploys) or in a downstream flake? Real addresses, names and keys belong downstream. See [Start here](../../../docs/START-HERE.md#before-you-copy-anything).

## Steps

1. Make `systems/<arch>/<host>/` and `homes/<arch>/<user>@<host>/`. The directory name becomes `nixosConfigurations.<host>` and the hostname; do not set `networking.hostName`. A name starting with `vm-` is treated as a MicroVM.
2. `hardware.nix` is generated **on the target**, never written by hand. Existing disks: `nixos-generate-config --show-hardware-config`. Disko install: add `--no-filesystems` and follow [fmf-install-nixos](../fmf-install-nixos/SKILL.md). Never use both a filesystem-bearing `hardware.nix` and `disko.nix`. If you cannot run it on the target, give the operator the command and stop there.
3. Write `default.nix` from the [tutorial's system file](../../../docs/NEW-SYSTEM.md#3-the-system): `fmf.system.boot`, `fmf.user`, `fmf.services.networking.openssh` with `authorizedKeys = lib.mkForce [...]`, `PasswordAuthentication = false`, and `system.stateVersion` set to the release first installed (never raised to upgrade).
4. Do **not** pick an archetype by default. `barebones`, `server`, `workstation` and `laptop` all enable `fmf.suites.common` (Crystal Forge agent, build-farm client, private caches, the owner's SSH keys). Use one only for the owner's own fleet hosts that already follow that pattern; otherwise enable individual modules. Find modules in [`modules/index.md`](../../../modules/index.md), not by grepping.
5. In a downstream flake that imports Crystal Forge modules, keep `crystal-forge.stig-presets.off.enable = true;` (the presets fail evaluation; see the tutorial's table).
6. Write the home from [the tutorial](../../../docs/NEW-SYSTEM.md#4-the-users-home). Homes set per-user options only; services and UIDs go in the host. More users: [fmf-add-user](../fmf-add-user/SKILL.md).
7. If the flake uses fleet records (fmf does: see `network/` and existing `systems/*/host.nix`), add `host.nix` with `kind = "physical"` as in [Add a physical host](../../../docs/FLEET-RUNBOOK.md#add-a-physical-host), then follow the fleet loop in [fmf-add-microvm](../fmf-add-microvm/SKILL.md#fleet-loop).
8. Add a `README.md` beside `default.nix` with OKF frontmatter (`type: Host`, `resource: ./default.nix`) and run the index step in [fmf-okf-docs](../fmf-okf-docs/SKILL.md).

## Verify

```bash
git add systems/<arch>/<host> "homes/<arch>/<user>@<host>"
nix eval --raw .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath
nix eval --json .#nixosConfigurations.<host>.config.users.users.root.openssh.authorizedKeys.keys   # only the intended keys
nix eval --json .#nixosConfigurations.<host>.config.home-manager.users --apply builtins.attrNames
nix build -j0 --no-link .#nixosConfigurations.<host>.config.system.build.toplevel
```

A successful build does not prove the machine boots. If extra keys appear, the `lib.mkForce` is missing. Failure meanings: [Common tasks](../../../docs/COMMON-TASKS.md#when-a-command-fails).

## Deploy (operator, only when asked)

Pick the row from [Put it on the machine](../../../docs/NEW-SYSTEM.md#6-put-it-on-the-machine). The first switch to a new flake changes users, SSH and the boot menu: keep a console. Rollback: `sudo nixos-rebuild switch --rollback` or the previous boot entry.
