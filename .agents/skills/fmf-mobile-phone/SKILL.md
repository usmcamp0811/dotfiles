---
name: fmf-mobile-phone
description: Onboard a new Android-bootloader phone as a NixOS host (fmf.system.android-boot, fmf.system.mobile-root, phoneImages and phone-install wrappers), guide its first USB install, and update it afterwards (routine nixos-rebuild, kernel/initrd changes tested with fastboot boot, rollback and recovery). Use when asked to add, set up, install, reinstall, update or recover a phone.
---

# Mobile phone hosts

Sources of truth: [Put NixOS on a phone for the first time](../../../docs/PHONE-FIRST-INSTALL.md) (tutorial, every step), [Mobile NixOS](../../../docs/MOBILE.md#install-on-an-android-bootloader-phone), [android-boot](../../../modules/nixos/system/android-boot/README.md), [mobile-root](../../../modules/nixos/system/mobile-root/README.md), [phone-install](../../../packages/scripts/phone-install/README.md). Worked example: Campground `systems/aarch64-linux/field-phone/` and `docs/FIELD-PHONE.md`.

The phone is `aarch64-linux`: build only on the configured builders with `-j0`. You cannot reach the phone or its USB port. Never run `phone-install`, `fastboot` or `adb` yourself, and never run a generated install or Disko script; give the operator the commands.

## Never

- Change the active slot (`fastboot set_active`, `qbootctl`), or tell the operator to.
- Lock the bootloader while NixOS is installed.
- Write modem or calibration partitions (`modem*`, `persist`, `modemst*`, `fsg`, `fsc`), or drop a name from `install.requiredPartitions` to get past a failed check.
- Put a passphrase, password hash or key file in Git, Nix or logs. The installer adds them outside the store.

## Ask first

Host name and flake, phone model and its postmarketOS port, profile (production LUKS2, or bring-up only for hardware troubleshooting), login user and SSH key, and whether this is a new host, a first install, or an update of an installed phone.

## Onboard a new phone (repo work)

Follow tutorial Part A (steps 1 to 5):

1. Confirm a mainline postmarketOS port, an unlockable A/B bootloader and `deviceinfo_header_version` 0 to 2. If not, stop and report.
2. `systems/aarch64-linux/<host>/default.nix`: `mobile-root` (`encryption` is required), `archetypes.mobile`, `phosh.greeter = "phrog"`, `fmf.user` with `hashedPasswordFile` and explicit `fullName`/`email`, SSH keys-only, `nix.settings.trusted-users`.
3. `hardware.nix`: kernel from the port (`CONFIG_DMIID=y`; `CONFIG_ANDROID_BINDERFS=y` for Waydroid), `hardware.deviceTree.name`, `android-boot` values from `deviceinfo`, `install.{products,requiredPartitions,erase}`, initrd touch/panel/bus modules, firmware. Mark values you could not confirm on the device as unconfirmed in the host README.
4. `phoneImages.<host>.{production,bring-up}` in `flake.nix` and `packages/<host>-install-{production,bring-up}/` wrappers.
5. Verify by evaluation (track new files first):

   ```bash
   nix eval --raw .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath
   nix eval --raw .#phoneImages.<host>.production.drvPath
   nix build -j0 --no-link .#phoneImages.<host>.production
   ```

   Then the initrd module check from tutorial step 9. Report it if any touch or panel module is missing; that phone cannot be unlocked.
6. Add a host `README.md` (OKF `type: Host`) and index it with [fmf-okf-docs](../fmf-okf-docs/SKILL.md).

## First install (operator steps)

Give the operator tutorial Part B (steps 6 to 14) with the host's names filled in: update Android, unlock the bootloader (erases the phone), `nix build .#phoneImages.<host>.production`, initrd check, fastboot mode, `nix run .#<host>-install-production -- --check`, then the install itself (erases `userdata`; the prompt order is in step 12), unlock and log in, the SSH checks, and the partition backup. Ask for `--check` output before the real install. On a failed check, look the message up in the phone-install errors table; do not edit `requiredPartitions` to pass.

## Update an installed phone

- **Configuration only** (apps, services, users): evaluate and build the toplevel with `-j0`, then give: `nixos-rebuild switch --flake .#<host> --target-host <user>@<PHONE_IP> --sudo --ask-sudo-password`. Expect `Installed boot image for ... boot_a` (or `boot_b`). Rollback: `ssh -t <user>@<PHONE_IP> sudo nixos-rebuild switch --rollback`.
- **Kernel, initrd, device tree or firmware**: never switch directly. Build `.#nixosConfigurations.<host>.config.system.build.androidBootImage`, have the operator `nix copy` the toplevel to the phone and `fastboot boot` the image once, and switch only after it boots, unlocks and passes the hardware checks.
- **Profile change** (production and bring-up): `nixos-rebuild` refuses (`fmfMobileRootLayout`). It needs a reinstall, which erases `userdata`; confirm with the operator first.
- **Does not start**: build `phoneImages.<host>.production` from the last working commit, operator runs `fastboot boot <bundle>/boot.img`, logs in, `sudo nixos-rebuild switch --rollback`.

Report what was evaluated or built, and which steps the operator still has to run on the device.
