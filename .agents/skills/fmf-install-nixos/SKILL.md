---
name: fmf-install-nixos
description: Prepare and guide a NixOS install of an fmf host onto blank disks - disko.nix, hardware.nix without filesystems, installer USB or nixos-anywhere, and first-boot checks. Use when asked to install, reinstall, or reformat a machine. The agent prepares and evaluates files; a person runs the destructive steps.
---

# Install NixOS on a machine

Source of truth: [Install NixOS on a new machine](../../../docs/INSTALL-NIXOS.md) (status: draft, not yet run end to end). Manual partitioning: [Reformat and install NixOS](../../../docs/Install.md). Live USB: [The fmf live ISO](../../../docs/LIVE-ISO.md). Real example with encryption and a wiped root: [`blue-ridge`](../../../systems/x86_64-linux/blue-ridge/INSTALL.md).

**disko erases every disk it is pointed at.** Never run a disko script, `nixos-install` or `nixos-anywhere` yourself. Prepare the files, evaluate them, and give the operator the commands.

## Steps

1. The host must exist first: [fmf-add-system](../fmf-add-system/SKILL.md).
2. Ask for the target disk (`lsblk` output from the machine), UEFI confirmation (`fmf.system.boot` is systemd-boot), the layout wanted (ext4, Btrfs, ZFS, LUKS), and whether there is a backup.
3. Write `systems/<arch>/<host>/disko.nix` from the [example layout](../../../docs/INSTALL-NIXOS.md#the-disk-layout-diskonix) or `blue-ridge/disko.nix`, with the confirmed `device`. Import `inputs.disko.nixosModules.disko` and `./disko.nix` in the host; fmf does not import disko on every host.
4. `hardware.nix` must be generated with `--no-filesystems`. Remove any placeholder `hardware.nix` that lists filesystems.
5. `git add` the files, then evaluate:

   ```bash
   nix eval --raw .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath
   nix eval --json .#nixosConfigurations.<host>.config.disko.devices.disk --apply builtins.attrNames
   nix eval --json '.#nixosConfigurations.<host>.config.fileSystems' --apply builtins.attrNames
   ```

   A `fileSystems."/".fsType has conflicting definition values` error means `hardware.nix` still has filesystems.

## Give the operator

Choose the method from the [method table](../../../docs/INSTALL-NIXOS.md#choose-a-method) and copy the commands from that section, with the host name filled in:

- **Installer USB:** [Method A](../../../docs/INSTALL-NIXOS.md#method-a-from-the-installer-usb). Always the `--dry-run` disko command first, then the real one, then `nixos-install --flake .#<host> --no-root-passwd`.
- **Remote:** [Method B](../../../docs/INSTALL-NIXOS.md#method-b-remotely-with-nixos-anywhere). Recommend `--vm-test` first. `--generate-hardware-config` writes `hardware.nix`; commit it afterwards.
- **First boot:** [First boot](../../../docs/INSTALL-NIXOS.md#first-boot). Change the default `password`, check `ss -tlnp` and `/etc/ssh/authorized_keys.d`.

Failure table: [When something goes wrong](../../../docs/INSTALL-NIXOS.md#when-something-goes-wrong). If the host reads Vault secrets, continue with [fmf-vault-access](../fmf-vault-access/SKILL.md).
