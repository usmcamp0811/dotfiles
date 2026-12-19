---
type: NixOS Module
title: Android boot image (fmf.system.android-boot)
description: Boot NixOS from an Android boot.img on an A/B phone with an unlocked Android bootloader, and rewrite the image on every nixos-rebuild switch or boot.
resource: ./default.nix
tags: [system, boot, mobile, android]
---

# Android boot image (`fmf.system.android-boot`)

Use this module on a phone whose Android bootloader (for example Qualcomm ABL) starts the kernel from a `boot.img` in the `boot_a` or `boot_b` partition. It replaces GRUB and systemd-boot with `boot.loader.external`.

## What it does

- `system.build.androidBootImage` is the boot image for the first `fastboot flash boot`. It holds the gzip-compressed kernel, the NixOS initrd, the device tree `hardware.deviceTree.name` and the command line `init=<toplevel>/init` plus `boot.kernelParams`.
- `nixos-rebuild switch` and `nixos-rebuild boot` run the install hook. The hook builds the same image for the new generation and writes it to `/dev/disk/by-partlabel/boot<slot>`. `<slot>` is `androidboot.slot_suffix` from `/proc/cmdline`, so the hook writes only to the slot that the bootloader started. Some Qualcomm bootloaders (the Fairphone 6) never pass `androidboot.slot_suffix`; with `slotFromPartitionTable = true` the hook then reads the "active" GPT attribute (bit 50) of `boot_a` and `boot_b` instead. It never changes the active slot.
- `fmf-mk-android-bootimg <toplevel> <out>` is installed on the device. It builds an image for any generation, for example a previous one for recovery.

There is one boot image, not a boot menu. To roll back, activate an older generation (`sudo nixos-rebuild switch --rollback`), or start a known good image from a computer with `fastboot boot <image>` (this does not write flash).

## Options

| Option | Meaning |
| --- | --- |
| `enable` | Turn the module on. Also needs `hardware.deviceTree.name`, for example `"qcom/<board>.dtb"`. |
| `headerVersion` | Boot image header version (0 to 2). |
| `pageSize` | `mkbootimg --pagesize`. |
| `offsets.{base,kernel,ramdisk,tags,dtb}` | `mkbootimg` addresses, as strings such as `"0x00008000"`. |
| `extraArgs` | Extra `mkbootimg` arguments, for example `--os_version` and `--os_patch_level`. |
| `partitionLabel` | Boot partition label without the slot suffix. Default `"boot"`. |
| `slotFromPartitionTable` | Qualcomm only. When `/proc/cmdline` has no `androidboot.slot_suffix`, take the slot whose boot partition has GPT attribute bit 50 ("active"). Read-only (`sfdisk --part-attrs`). Default `false`. |
| `install.products` | Accepted `fastboot getvar product` values. The installer refuses other devices. Required. |
| `install.requiredPartitions` | Partitions that must exist before the installer writes anything (layout check). |
| `install.erase` | Slotted OS partitions (`dtbo`, `vbmeta`) that the installer erases in the active slot. |

The `install.*` options go into the install bundle (`system.build.installBundle` of `fmf.system.mobile-root`) for the [`phone-install`](../../../../packages/scripts/phone-install/README.md) command.

Copy the header version, page size, offsets and extra arguments from the device's postmarketOS `deviceinfo` file (`deviceinfo_header_version`, `deviceinfo_flash_pagesize`, `deviceinfo_flash_offset_*`, `deviceinfo_bootimg_custom_args`). Header versions 3 and 4 are not supported.

## Troubleshooting

- `androidboot.slot_suffix is not in /proc/cmdline`: the device is not an A/B device, or it was not started by its Android bootloader. The hook does not support these cases. On a Qualcomm A/B device whose bootloader omits the suffix, set `slotFromPartitionTable = true`. Check the attributes first, read-only: `sudo sfdisk --part-attrs /dev/<disk> <number>` for `boot_a` and `boot_b` (`readlink -f /dev/disk/by-partlabel/boot_b` gives the disk and number). Exactly one must list bit 50.
- `expected exactly one active slot (GPT bit 50)`: the attributes do not identify one active slot. Do not guess: check `fastboot getvar current-slot` and the attributes above.
- `boot image (...) is larger than ...`: the kernel and initrd do not fit in the boot partition. Remove initrd modules or firmware, or use a smaller kernel configuration.
- The device returns to fastboot or shows a bootloader error after a switch: start the previous generation's image with `fastboot boot`, then run `sudo nixos-rebuild switch --rollback` on the device.

The full phone installation procedure is in [Mobile NixOS](../../../../docs/MOBILE.md#install-on-an-android-bootloader-phone).
