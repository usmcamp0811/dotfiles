---
type: Reference
title: phone-install (USB installer for Android-bootloader phones)
description: Command that checks a connected phone over fastboot and adb, then installs a NixOS install bundle (boot image and userdata image, LUKS2 or unencrypted) after explicit confirmation.
tags: [phone-install, mobile, fastboot, adb, luks, installer]
status: draft
---

# phone-install

```bash
phone-install <bundle> --check     # all checks, no writes
phone-install <bundle>             # install
```

`<bundle>` is `system.build.installBundle` of a host with `fmf.system.mobile-root` and `fmf.system.android-boot` (`boot.img`, `rootfs.img`, `install.json`). Downstream flakes wrap the command with their host's bundle, so you normally run something like `nix run .#<host>-install-production`. The full procedure is in [Mobile NixOS](../../../docs/MOBILE.md#install-on-an-android-bootloader-phone).

## What it does

1. Finds exactly one phone in fastboot mode. If none is in fastboot mode but one Android device has USB debugging on, it prints the model and lock state from `adb` and offers to run `adb reboot bootloader`.
2. Checks, without writing anything: bootloader fastboot (not fastbootd), `getvar product` is in `install.products`, `getvar unlocked` is `yes`, the active slot is `a` or `b`, every partition in `install.requiredPartitions` exists, and `boot_<slot>` and `userdata` are large enough.
3. Saves `fastboot getvar all` to `~/.local/state/phone-install/<serial>-<time>.txt`, a record of the partitions and versions before the install.
4. Prints the plan and waits until you type `erase <serial>`.
5. Builds the userdata image in `--workdir` (default `$TMPDIR` or `/var/tmp`): for the production profile a LUKS2 container (`cryptsetup luksFormat` asks for the passphrase) with the root image inside; for the bring-up profile a copy of the root image. It writes the login password hash (`openssl passwd -6` asks for the password) to the host's `fmf.user.hashedPasswordFile` inside the image. Uses `sudo` for `cryptsetup` and `mount`.
6. Flashes `boot_<slot>` and `userdata`, erases the partitions in `install.erase` (`<name>_<slot>`), deletes the temporary image and offers to reboot.

It never changes the active slot, never locks the bootloader, and writes no other partition: modem, firmware and calibration partitions (`modem`, `persist`, `modemst1`, `modemst2`, `fsg`, `fsc`, ...) are left as they are.

## Errors

| Message | Meaning |
| --- | --- |
| `no phone found ...` | No device in fastboot mode or with USB debugging. Check the cable (use a data cable) and `fastboot devices`. On Linux the user needs USB access to the device (systemd `uaccess` for the logged-in seat). |
| `the phone is in fastbootd` | Android's userspace fastboot is running. Run the printed `reboot bootloader` command. |
| `fastboot reports product ...` | A different device model is connected. Nothing was written. |
| `the bootloader is locked` | Unlock it with the vendor's procedure. That erases the phone. |
| `partition ... not found` | The partition layout differs from `install.requiredPartitions`. Do not continue until you know why. |
| `does not fit` | The boot image or the root image is too large for its partition. |
| `not enough space in ...` | Use `--workdir` on a file system with more free space. |

If the command stops after the confirmation, nothing or only some partitions were written. Run it again from the start. The temporary image is always deleted.
