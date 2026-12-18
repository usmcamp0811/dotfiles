---
type: Tutorial
title: Put NixOS on a phone for the first time
description: Step-by-step first install of NixOS on an Android-bootloader phone with fmf.system.android-boot and fmf.system.mobile-root - check that the phone is a candidate, describe it in a downstream flake, add the install bundle and installer, then unlock, build, dry-run, install, log in and back up the modem partitions, with what you should see at each step.
tags: [mobile, phone, tutorial, install, fastboot, luks, phone-install]
status: draft
---

# Put NixOS on a phone for the first time

This tutorial takes a phone that runs Android and ends with it running your own NixOS host configuration:
encrypted root, touch unlock, Phosh, and SSH from your workstation. It is written for someone who has not done
this before. Do every step in order.

- **Part A** (steps 1 to 5) describes the phone in your flake. Do it once per phone host.
- **Part B** (steps 6 to 14) installs it. Do it for the first install, and again only if you reinstall.
- [After the install](#after-the-install) covers updates.

The reference pages are [Mobile NixOS](MOBILE.md) (the archetype, Waydroid, the install bundle),
[`fmf.system.android-boot`](../modules/nixos/system/android-boot/README.md),
[`fmf.system.mobile-root`](../modules/nixos/system/mobile-root/README.md) and
[`phone-install`](../packages/scripts/phone-install/README.md). Campground's `docs/FIELD-PHONE.md` and
`docs/FIELD-PHONE-FIRST-INSTALL.md` are a complete worked example for the Fairphone (Gen. 6).

Placeholders used below: `<host>` is the phone's host name (for example `my-phone`), `<user>` is your login
name on the phone, `<PHONE_IP>` is the phone's address after the install.

## Read this first: three things that can hurt you

1. **The install erases the phone.** Unlocking the bootloader erases it, and the installer erases `userdata`
   again. Copy everything you want to keep off the phone before you start.
2. **Do not change the active slot** (`fastboot set_active`, `qbootctl`) unless the phone's postmarketOS page
   says it is safe. On some phones it bricks the phone. Nothing in this tutorial changes the slot.
3. **Never lock the bootloader while NixOS is on the phone.** A locked bootloader refuses the unsigned NixOS boot
   image and the phone does not start.

## What you need

| Item | Why |
| --- | --- |
| The phone, charged above 50 % | A dead battery in the middle of the install leaves a half-written phone. |
| A **USB-C data cable** | Charge-only cables are common and do not work. |
| A Linux workstation with Nix, `sudo` and an **`aarch64-linux` builder** (a remote builder in `nix.conf`, or `--builders 'ssh-ng://<builder-user>@<builder> aarch64-linux'`) | The phone is `aarch64-linux`. Do not build its kernel on an x86 workstation with emulation; it takes hours. |
| A downstream flake that uses fmf ([Downstream flake](DOWNSTREAM-FLAKE.md)) | The phone is a host in that flake, like any other host. |
| About 10 GB free in `/nix/store`, and free space in `$TMPDIR` (`/var/tmp` if unset) for the root image plus 32 MiB | The encrypted image is made on the workstation before it is written to the phone. Otherwise pass `--workdir <DIR>`. |
| A password manager | You create two secrets: the **disk passphrase** and the **login password**. Lose the disk passphrase and the data is gone. There is no recovery key. |

## Part A: describe the phone in your flake

### Step 1: Check that the phone is a candidate

Find the phone on the [postmarketOS device list](https://wiki.postmarketos.org/wiki/Devices). Continue only if
**all** of these are true:

- It has a **mainline** kernel port (the wiki page and its `deviceinfo` in
  [pmaports](https://gitlab.postmarketos.org/postmarketOS/pmaports) under `device/`).
- The display, touchscreen and storage work on that port. Without a working touchscreen in early boot you cannot
  type the disk passphrase.
- The bootloader is an **A/B** Android bootloader that you can unlock (the vendor publishes a procedure).
- `deviceinfo_header_version` is 0, 1 or 2. Header versions 3 and 4 are not supported.

Keep the device's `deviceinfo` file and kernel `APKBUILD` open. You copy values from them in step 3.

### Step 2: Create the host directory

```sh
mkdir -p systems/aarch64-linux/<host>
```

`systems/aarch64-linux/<host>/default.nix` is what the phone **does**. Start from this:

```nix
{lib, ...}: {
  imports = [./hardware.nix];
  networking.hostName = "<host>";

  # Production profile: ext4 in LUKS2 on `userdata`, unlocked with the unl0kr touch keyboard.
  fmf.system.mobile-root = {
    enable = true;
    encryption = "luks";
  };

  fmf.archetypes.mobile = {
    enable = true;
    desktop = "phosh";
  };
  fmf.desktop.phosh.greeter = "phrog"; # touch login; the phone has no keyboard

  fmf.user = {
    name = "<user>";
    fullName = "<Your Name>";
    email = "<you@example.com>";
    extraGroups = ["wheel"];
    initialPassword = null;
    # The installer writes the hash into the image. It is never in Git or the Nix store.
    hashedPasswordFile = "/var/lib/secrets/<user>-password-hash";
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  users.users.<user>.openssh.authorizedKeys.keys = ["<your SSH public key>"];
  # `nixos-rebuild --target-host` copies closures as <user>; without this the phone refuses them.
  nix.settings.trusted-users = ["root" "<user>"];

  zramSwap.enable = true;
  system.stateVersion = "<current NixOS release, for example 26.11>";
}
```

Add a modem, calls or Waydroid later, from [Mobile NixOS](MOBILE.md#phone-hardware-and-recovery).

### Step 3: Write `hardware.nix` from the postmarketOS port

`systems/aarch64-linux/<host>/hardware.nix` is what the phone **is**. It needs:

| Setting | Where the value comes from |
| --- | --- |
| `boot.kernelPackages` (a kernel built from the port's source and config) | The port's kernel `APKBUILD` (`pkgver`, source URL, `sha512sums`) and its `config-*.aarch64`. Set `CONFIG_DMIID=y`; NixOS' systemd needs it. |
| `hardware.deviceTree.name` | `deviceinfo_dtb`, for example `"qcom/<board>.dtb"`. |
| `fmf.system.android-boot.{headerVersion, pageSize, offsets.*, extraArgs}` | `deviceinfo_header_version`, `deviceinfo_flash_pagesize`, `deviceinfo_flash_offset_*`, `deviceinfo_bootimg_custom_args`. |
| `fmf.system.android-boot.install.products` | `fastboot getvar product` on the phone (step 9 shows how to run fastboot). |
| `fmf.system.android-boot.install.requiredPartitions` | The vendor's factory flash script, or `fastboot getvar all`. List the boot, modem and calibration partitions; the installer refuses to write if one is missing. |
| `fmf.system.android-boot.install.erase` | Slotted partitions the port's install procedure erases (often `dtbo`, sometimes `vbmeta`). |
| `boot.initrd.availableKernelModules` | The port's `modules-initfs`: at least the touchscreen, display panel and their bus drivers. |
| `hardware.firmware` | The port's `firmware-<vendor>-<device>` package. |

Campground's `systems/aarch64-linux/field-phone/hardware.nix` is a complete, commented example of every row.

### Step 4: Add the install bundle and the installer

In `flake.nix`, next to your other flake outputs (for a Snowfall flake: in the attribute set passed to
`lib.mkFlake`), add:

```nix
phoneImages.<host> = let
  build = self.nixosConfigurations.<host>.config.system.build;
in {
  production = build.installBundle;          # LUKS2
  bring-up = build.bringUp.installBundle;    # unencrypted, for hardware troubleshooting only
};
```

Then add one installer package per profile. `packages/<host>-install-production/default.nix`:

```nix
{
  pkgs,
  inputs,
  ...
}:
# Install <host> over USB with the production profile (LUKS2 root).
#   nix run .#<host>-install-production -- --check
#   nix run .#<host>-install-production
pkgs.writeShellApplication {
  name = "<host>-install-production";
  runtimeInputs = [inputs.fmf.packages.${pkgs.stdenv.hostPlatform.system}.phone-install];
  text = ''exec phone-install ${inputs.self.phoneImages.<host>.production} "$@"'';
}
```

Copy it to `packages/<host>-install-bring-up/default.nix` and replace `production` with `bring-up` in all three
places.

### Step 5: Check that it evaluates, then commit

New files must be tracked by Git before Nix sees them.

```sh
git add systems/aarch64-linux/<host> packages/<host>-install-production packages/<host>-install-bring-up flake.nix
nix eval --raw .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath
nix eval --raw .#phoneImages.<host>.production.drvPath
```

**You should see:** two `/nix/store/...drv` paths and no error.

**If it fails** with `Failed assertions` naming a kernel option, add that option to the kernel config. With
`The option ... does not exist`, your fmf pin is too old; update it.

Commit when both commands work. Write a host `README.md` for the phone (OKF `type: Host`); see [OKF](OKF.md).

## Part B: install

### Step 6: Update Android

Install every vendor system update and reboot until the phone says it is up to date. NixOS keeps the modem and
firmware partitions that Android leaves behind, and the port expects recent ones.

### Step 7: Unlock the bootloader

**This erases the phone.** Follow the vendor's procedure exactly. It normally means: turn on Developer options,
turn on **OEM unlocking**, reboot to fastboot, run `fastboot flashing unlock`, confirm on the phone. Some vendors
first ask for an unlock code from their website.

Get `fastboot` and `adb` without installing anything:

```sh
nix shell nixpkgs#android-tools
```

Unlock **only the bootloader** unless the port's page says critical partitions must be unlocked too.

**You should see:** a warning screen that the bootloader is unlocked, then Android's first-start setup. Skip
through it; the data is erased again later.

### Step 8: Build the install bundle

In your flake checkout:

```sh
git status
nix build .#phoneImages.<host>.production -o <host>-production
ls -lL <host>-production
```

**You should see:** `boot.img`, `rootfs.img` and `install.json`.

**If it fails** with `a 'aarch64-linux' with features {} is required`: your workstation has no `aarch64-linux`
builder. Add one; see [What you need](#what-you-need).

### Step 9: Check that the unlock screen will have a keyboard

Replace the module names with your phone's touchscreen and display panel drivers from step 3:

```sh
nix build .#nixosConfigurations.<host>.config.system.build.initialRamdisk -o initrd
nix shell nixpkgs#zstd nixpkgs#cpio -c sh -c 'zstd -dc initrd/initrd | cpio -it' | grep -E '<touch-module>|<panel-module>'
```

**You should see:** a line for each module. **If one is missing, stop**: the phone would boot to a screen you
cannot type on. Hosts that set `boot.initrd.allowMissingModules = true` do not fail the build in this case, so
this check is the only warning you get.

### Step 10: Put the phone in fastboot mode

1. Unplug USB and switch the phone off.
2. Hold the vendor's fastboot key combination (usually **Power + Volume down**) until the fastboot screen shows.
3. Plug in the USB cable.

```sh
nix shell nixpkgs#android-tools -c fastboot devices
```

**You should see:** one line: a serial number and `fastboot`. If you see nothing, try another cable and port, and
make sure you are logged in to the workstation's desktop session (USB access goes to the logged-in user). Do not
use `sudo fastboot` to work around it.

### Step 11: Dry run (writes nothing)

```sh
nix run .#<host>-install-production -- --check
```

**You should see:** `==> Saved 'fastboot getvar all' to ~/.local/state/phone-install/<serial>-<time>.txt`, the
plan ("The installer will now: ..."), and finally `==> --check: all checks passed; nothing was written`.

**Keep the saved record file.** It is the phone's partition layout and bootloader version before NixOS.

**If a check fails,** nothing was written. Look the message up in
[phone-install errors](../packages/scripts/phone-install/README.md#errors). If a partition is reported missing,
**stop** and compare the record with `install.requiredPartitions`. Do not just delete the name from the list.

### Step 12: Install

**This erases the phone's `userdata` partition.**

```sh
nix run .#<host>-install-production
```

Have your password manager open. The installer asks, in this order:

| Prompt | What to type |
| --- | --- |
| `Type 'erase <serial>' to continue:` | `erase`, a space, and the serial it shows, exactly. |
| `[sudo] password for ...` | Your **workstation** password. |
| `Are you sure? (Type 'yes' in capital letters):` | `YES`. This is about the temporary image file on the workstation, not the phone. |
| `Enter passphrase for ...` and `Verify passphrase:` | The new **disk passphrase**, twice. Save it **before** you type it. |
| `Enter passphrase for ...` (a third time) | The same disk passphrase. The installer opens the image it just created. |
| `Password:` and `Verifying - Password:` | The new **login password** for `<user>` (login, lock screen, `sudo`). Save it too. |
| `Reboot the phone now? [Y/n]` | Press Enter. |

**You should see:** `==> Flashing boot_<slot>`, then `==> Flashing userdata` (several minutes), then the erase of
the `install.erase` partitions, then the reboot question. Neither secret goes into Git or the Nix store; the
temporary image is deleted.

**If it stops with an error after the confirmation,** part of the phone may be written. Fix the cause and run the
same command again from the start; that is safe.

### Step 13: Unlock, log in and SSH in

1. Type the **disk passphrase** on the touch keyboard (unl0kr) and press Enter.
2. Log in to the greeter (phrog) as `<user>` with the **login password**.
3. Connect Wi-Fi from the quick settings (swipe down from the top).
4. In **Console** on the phone, run `ip -brief address` and note the Wi-Fi address (`<PHONE_IP>`).
5. From the workstation:

   ```sh
   ssh <user>@<PHONE_IP>
   systemctl status fmf-register-nix-paths --no-pager
   findmnt /
   df -h /
   sudo cryptsetup status cryptroot
   ```

**You should see:** the unit `active (exited)`, `/` on `/dev/mapper/cryptroot`, a size close to the whole
`userdata` partition, and a LUKS2 `cryptroot`.

**If the screen is black or shows no keyboard,** hold Power until the phone is off and go back to
[step 9](#step-9-check-that-the-unlock-screen-will-have-a-keyboard). To start a different boot image without
writing flash: `fastboot boot <host>-production/boot.img`.

### Step 14: Back up the modem and calibration partitions

These partitions hold data unique to this phone (modem calibration, IMEI-related data). Copy them once, now, over
SSH. Use the partition names from your `requiredPartitions` that are **not** boot, dtbo, vbmeta or userdata (on
Qualcomm phones usually `persist`, `modemst1`, `modemst2`, `fsg`):

```sh
sudo install -d -m 0700 /root/partition-backup
for p in <partition> <partition>; do
  sudo dd if=/dev/disk/by-partlabel/$p of=/root/partition-backup/$p.img bs=1M status=none
done
sudo sh -c 'cd /root/partition-backup && sha256sum *.img > SHA256SUMS'
sudo tar -C /root -cf /home/<user>/partitions.tar partition-backup
sudo chown <user>: /home/<user>/partitions.tar
```

On the workstation: `scp <user>@<PHONE_IP>:partitions.tar .`, store it in encrypted storage, then delete it on the
phone with `rm ~/partitions.tar`. Never write these partitions back yourself; ask the vendor if the modem loses its
calibration.

Then test the hardware (display, touch, Wi-Fi, modem, battery, suspend, a reboot with the passphrase) and write
down what works before you rely on the phone.

## After the install

| You want to | Do this |
| --- | --- |
| Change apps, services or settings | From the workstation: `nixos-rebuild switch --flake .#<host> --target-host <user>@<PHONE_IP> --sudo --ask-sudo-password`. Every switch rewrites the boot image of the running slot. |
| Undo the last change | `ssh -t <user>@<PHONE_IP> sudo nixos-rebuild switch --rollback` |
| Change the kernel, initrd or device tree | Build `.#nixosConfigurations.<host>.config.system.build.androidBootImage`, start it once with `fastboot boot <image>` (writes nothing), and switch only if it boots and unlocks. See [Update and roll back](MOBILE.md#update-and-roll-back). |
| Recover a phone that does not start | Build `phoneImages.<host>.production` from the last working commit, `fastboot boot <bundle>/boot.img`, log in, `sudo nixos-rebuild switch --rollback`. |
| Switch between production and bring-up | Not possible with `nixos-rebuild` (a pre-switch check stops it). Reinstall with the other installer; this erases `userdata`. |
