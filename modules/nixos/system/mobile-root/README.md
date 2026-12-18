---
type: NixOS Module
title: Phone root filesystem (fmf.system.mobile-root)
description: Root filesystem for a phone on one partition, as plain ext4 (bring-up profile) or ext4 in LUKS2 unlocked with the unl0kr touch keyboard (production profile), with installable images.
resource: ./default.nix
tags: [system, mobile, luks, encryption]
---

# Phone root filesystem (`fmf.system.mobile-root`)

A phone has a fixed partition table from its vendor. This module puts the whole NixOS root on one existing partition, by default Android's `userdata`. It does not create partitions.

## Profiles

`encryption` has no default. The host must select a profile:

| Profile | `encryption` | Root | Use |
| --- | --- | --- | --- |
| Production | `"luks"` | ext4 in LUKS2 on `device`, opened as `/dev/mapper/<luks.name>` | Daily use. Stage 1 shows unl0kr, an on-screen keyboard, to enter the passphrase. |
| Bring-up | `"none"` | ext4 directly on `device` | Hardware validation and troubleshooting only. Data is not encrypted. |

`system.build.bringUp` is the `system.build` set of the same configuration with `encryption = "none"`. A production host can build its bring-up images without a second host definition.

## Outputs

- `system.build.rootfsImage`: an ext4 image of the system closure, sized to its contents. It holds no secrets. The installation procedure adds the LUKS2 container and local secret files on the installing computer, outside the Nix store.
- `system.build.installBundle`: `boot.img`, `rootfs.img` and `install.json` for the [`phone-install`](../../../../packages/scripts/phone-install/README.md) command. Needs `fmf.system.android-boot` and a `/dev/disk/by-partlabel/` `device`.
- The image registers its store paths and creates the system profile on first boot (`fmf-register-nix-paths.service`). The file system grows to fill the partition (`autoResize`). In the production profile the LUKS2 data segment already fills the partition.

## Safety check

A pre-switch check stops `nixos-rebuild switch` and `boot` when the running root does not match the profile of the new configuration (for example a production configuration on a bring-up install). That generation could not find its root at the next boot. To change profile, reinstall `userdata`. This erases it.

## Options

| Option | Default | Meaning |
| --- | --- | --- |
| `enable` | `false` | Turn the module on. |
| `device` | `/dev/disk/by-partlabel/userdata` | Partition for the root or its LUKS2 container. |
| `encryption` | (none) | `"luks"` or `"none"`. |
| `luks.name` | `cryptroot` | Device-mapper name of the opened container. |

Set unl0kr options with `boot.initrd.unl0kr.settings`. The host must put its touchscreen, display panel and their bus drivers in `boot.initrd.availableKernelModules`. unl0kr also accepts input from a hardware keyboard, if the initrd can drive one.

The installation procedure is in [Mobile NixOS](../../../../docs/MOBILE.md#install-on-an-android-bootloader-phone).
