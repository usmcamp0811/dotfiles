---
type: Guide
title: Mobile NixOS with Phosh or Plasma Mobile
description: Configure a mobile Wayland endpoint, preserve user data, and optionally run Android applications.
tags: [mobile, phosh, plasma-mobile, waydroid]
---

# Mobile NixOS with Phosh or Plasma Mobile

Use the mobile archetype for a touch-first Wayland session, including on a development board with only a monitor, keyboard and mouse. It does not select a kernel, bootloader, device tree, user, disk layout, VPN, fleet agent, or builder. It does not use `suites.common` or the desktop and laptop suites.

In a host that imports the FMF NixOS modules, add:

```nix
{
  fmf.archetypes.mobile = {
    enable = true;
    desktop = "phosh";
  };
}
```

`desktop` is `"phosh"` (the default) or `"plasma-mobile"` ([Plasma Mobile](#plasma-mobile)). Do not also enable a different desktop or login manager. `fmf.desktop.phosh.enable = true;` selects just the session; `fmf.suites.mobile-apps.enable = true;` selects just the applications. To use the archetype without the application suite, set `fmf.suites.mobile-apps.enable = false;`.

Phosh provides the app grid, lock screen, notifications and quick settings. The pinned NixOS Phosh module supplies Phoc, Stevia (the on-screen keyboard), IBus, feedbackd, portals and Phosh PAM. FMF replaces the upstream automatic tty1 session with greetd and a keyboard-operated tuigreet prompt. On a phone without a keyboard, set `fmf.desktop.phosh.greeter = "phrog";`: greetd then runs phrog, a touch greeter built on Phosh, with the Stevia on-screen keyboard. Set its display scale with `services.displayManager.phrog.phocConfig."output:<connector>".scale`. phrog starts the session from Phosh's session file (`phosh-session`), not from the FMF tuigreet launcher. Set up a local Unix password at runtime for login and locking; do not enable autologin or use a public default password. GNOME session infrastructure and schemas are dependencies, but GNOME Desktop and GDM are not enabled. PAM/logind manage seat access; do not add users to `input` or `video` for normal operation. Phosh uses GNOME Keyring/Secret Service, NetworkManager, BlueZ and PipeWire. The existing FMF audio module is not enabled: its desktop HDMI/HDA and idle-power overrides are inappropriate as mobile defaults.

Use Phosh Mobile Settings for shell preferences and quick settings for rotation. From the session, `wlr-randr` lists connector names and modes. Persist board-specific display settings using `services.desktopManager.phosh.phocConfig.outputs.<connector>.scale` and `.rotate`; for rotation the option accepts strings such as `"90"`. Test before committing fixed values. Touchscreens use the kernel input stack and Phoc; no touch hardware is required.

The suite includes Authenticator, Web (Epiphany), Contacts, Calendar, Maps, Clocks, Calculator, Files (Nautilus), Text Editor, Console (via the FMF terminal module), Secrets (KeePass-compatible), Loupe, Amberol, Podcasts and NewsFlash. These are available in pinned nixpkgs ARM64 metadata; actual narrow-screen layout and graphics performance need a device test. Maps works for manual map browsing; turn-by-turn and live positioning are not promised. GNOME Online Accounts and Evolution Data Server provide optional account and contact/calendar integration. Snapshot is available on ARM64, but install it only on hosts with a tested camera pipeline. Choose a different terminal via `fmf.desktop.addons.term.pkg`; the suite does not replace the shell or Home Manager editor setup.

Phoc runs without XWayland, so the Phosh module sets `NIXOS_OZONE_WL=1`: nixpkgs' Chromium, Brave and Electron wrappers then run natively on Wayland with the Wayland input method. For Brave, `fmf.apps.brave.mobile.enable = true;` also turns on `onScreenKeyboard` (`--wayland-text-input-version=3`, which Phosh's keyboard needs) and `pullToRefresh` (`--pull-to-refresh=2`, touchscreen only). Each can be set separately; `fmf.apps.brave.commandLineArgs` adds other switches. Check the effective switches on the device at `brave://version` ("Command Line").

## Plasma Mobile

`desktop = "plasma-mobile";` enables `fmf.desktop.plasma-mobile` (`modules/nixos/desktop/plasma-mobile/default.nix`). Plasma Mobile is KDE's phone shell on top of Plasma 6. The module enables the stock NixOS Plasma 6 module (KWin, plasma-workspace, the plasma-keyboard on-screen keyboard, KDE portals, KWallet PAM) and adds the `plasma-mobile` session. It uses the same greetd and tuigreet prompt as Phosh, not SDDM. The application suite is unchanged; the GNOME apps run in Plasma Mobile. After you change `desktop` on a running host, run `sudo systemctl restart greetd`: NixOS does not restart greetd on `switch` (`restartIfChanged = false`), and greetd reads its configuration only at startup, so until the restart the prompt starts the previous desktop.

The module patches one path in the package. Plasma Mobile's environment manager points KWin at `/usr/share/applications/org.kde.plasma.keyboard.desktop` for the on-screen keyboard, and NixOS has no `/usr/share`. The patch uses the file in the `plasma-keyboard` store path. Remove the patch when nixpkgs fixes the path: the build then fails at `substituteInPlace --replace-fail`.

Plasma Mobile does not read `services.desktopManager.phosh.phocConfig`. Set the display rotation and scale in the session, for example `kscreen-doctor output.<connector>.rotation.right output.<connector>.scale.3`. Run `kscreen-doctor -o` first to get the connector name. KWin stores the result in `~/.config/kwinoutputconfig.json`, so it survives a new login. It is user state, not Nix configuration.

Plasma Mobile writes its settings to `~/.config/plasma-mobile/` at each login (`plasma-mobile-envmanager`). Do not edit those files; use Settings. If the session does not start, use the recovery steps below and check `journalctl --user -b` for `kwin_wayland` and `plasmashell` errors.

## Authentication and persistence

Authenticator 4.6.2 supports encrypted and plaintext Aegis imports ([GNOME release information](https://apps.gnome.org/Authenticator/)). Test encrypted import first with throwaway TOTP accounts. In Aegis, create a password-encrypted vault export (with a password slot, not biometric-only protection). Copy it to private storage on the device. In Authenticator, open Preferences, Backup/Restore, choose the Aegis restore format, select the file and enter the export password when prompted. Compare codes for test accounts with both clocks synchronized. Log out and reboot to verify the keyring unlocks and the accounts survive. Keep the original vault and recovery method until verification; do not export plaintext just to bypass a failed import. A real migration is a separate operator action.

Nix declares the applications, not their contents. Keep the user's home on encrypted persistent storage, including the keyrings (`$XDG_DATA_HOME/keyrings`, normally `~/.local/share/keyrings`), Authenticator's local database and other app data under XDG data/config directories. Keep a Secrets database and any temporary exports on private encrypted storage; keep encrypted backups separately and test restore. Do not put credentials, exports or recovery codes in any Git checkout, Nix expression, input, store path or binary cache. Use the site's existing secret management for machine credentials; it is not a substitute for the user's local keyring. On ephemeral-root devices also persist Bluetooth pairing state and any mutable NetworkManager profiles you intend to retain.

## Optional Android compatibility

`fmf.services.virtualization.waydroid.enable = true;` selects the stock NixOS Waydroid module independently of the mobile archetype. It enables LXC, adds `psi=1` and trusts `waydroid0` in the host firewall. It installs the nftables build of Waydroid: the default build's network script uses `iptables-legacy`, which fails on nixpkgs kernels (`can't initialize iptables table 'filter': Table does not exist` in `/var/lib/waydroid/waydroid.log`). Review that trust and the bridge's DHCP, DNS, NAT and routing in the context of any VPN. Android runs in a container sharing the Linux kernel; do not treat it like a separate VM.

The stock module requires Binder IPC, BinderFS and memfd, plus a kernel with user namespace support. Verify the **running** kernel and Binder devices before enabling. Use an ARM64 Android system/vendor image pair (vanilla first) and a usable Wayland session. DRM render nodes do not by themselves prove Android gralloc/EGL compatibility; confirm rendering and fall back to a supported software rendering path only after diagnosing GPU issues. On a device without a usable GPU driver, add `ro.hardware.gralloc=default` and `ro.hardware.egl=swiftshader` to `/var/lib/waydroid/waydroid_base.prop` after `waydroid init`, then restart `waydroid-container`. Persist `/var/lib/waydroid` and the user's `~/.local/share/waydroid` on encrypted storage; initialization and Android updates are mutable operations, outside Nix. After deploying an enabled configuration on a compatible device, initialize and start it:

```sh
sudo waydroid init
sudo systemctl start waydroid-container
# As the logged-in Wayland user, not root:
waydroid session start
```

In another session terminal, run `waydroid show-full-ui`. Test an app with non-sensitive data before relying on Android persistence or connectivity.

Installed Android apps (from Play Store or `waydroid app install <file.apk>`) get desktop entries in `~/.local/share/applications/waydroid.<package>.desktop`, so they appear in the Phosh app grid and open in their own windows (`waydroid app launch <package>`); the full Android UI is not needed day to day. The session must be running for these icons to work. Run session commands from a terminal inside the graphical session: over SSH, Waydroid has no Wayland display unless `XDG_RUNTIME_DIR` and `WAYLAND_DISPLAY` are set. `waydroid init -f` rewrites `waydroid_base.prop`, so re-add any properties after re-initializing.

A Google Play (GAPPS) image needs its Google Services Framework Android ID registered at <https://www.google.com/android/uncertified> before Google sign-in works. Read it with `sudo waydroid shell -- sh -c "sqlite3 /data/data/*/*/gservices.db \"select value from main where name = 'android_id';\""`. The ID changes when Android's data directory is replaced.

Check Android's shared storage after the first boot with `sudo waydroid shell -- sm list-volumes`; expect `emulated;0 mounted`. If it is `unmountable`, Google sign-in fails ("Something went wrong") and Play Store downloads report "out of space" although `/data` has space. Two causes have been seen on ARM64 hardware with a mainline kernel:

- Android's FUSE passthrough and FUSE-BPF expect Android kernel patches. Add `persist.sys.fuse.passthrough.enable=false` and `persist.sys.fuse.bpf.enable=false` to `waydroid_base.prop`.
- On CPUs without 32-bit support, Waydroid uses the `waydroid_arm64_only` images, whose vendor manifest declares an OMX codec service (`android.hardware.media.omx@1.0::IOmxStore`) that is not in the image. Android waits for it forever, which blocks the media service and therefore storage; logcat repeats `IOmxStore/default is not registered`. Place a copy of `/vendor/etc/vintf/manifest.xml` without the `android.hardware.media.omx` `<hal>` block at `/var/lib/waydroid/overlay/vendor/etc/vintf/manifest.xml` (requires `mount_overlays = True` in `/var/lib/waydroid/waydroid.cfg`), then restart `waydroid-container`. Campground's `docs/KRULAK-MOBILE.md` has the exact commands.

## Install on an Android-bootloader phone

Two FMF modules install NixOS on a phone whose Android bootloader is unlocked (postmarketOS calls these "mainline" devices):

- [`fmf.system.android-boot`](../modules/nixos/system/android-boot/README.md) builds the Android `boot.img` and rewrites it on each `nixos-rebuild switch` or `boot`.
- [`fmf.system.mobile-root`](../modules/nixos/system/mobile-root/README.md) puts the root filesystem on the `userdata` partition, in the production profile (ext4 in LUKS2, unl0kr touch unlock) or the bring-up profile (plain ext4).

The host supplies the kernel, firmware, device tree, boot image settings and initrd drivers. Campground's `docs/FIELD-PHONE.md` is a complete example for the Fairphone (Gen. 6).

Never put the LUKS2 passphrase, a key file or a password hash in Git or the Nix store. The procedure below adds them on the installing computer, to an image file outside the store.

### Prerequisites

- The phone's bootloader is unlocked, by the vendor's procedure. Unlocking erases the phone.
- A Linux computer with `sudo`, `cryptsetup`, `fastboot` (`android-tools`) and the ability to build `aarch64-linux` (a remote builder or binfmt emulation).
- A USB cable. The phone is in fastboot mode (the key combination is device-specific).
- Free disk space for about three times the size of the system closure.

### Build the images

Run on the installing computer, in the flake checkout. Replace `<host>` with the host name. For the bring-up profile, insert `.bringUp` after `system.build` in both commands.

```sh
nix build .#nixosConfigurations.<host>.config.system.build.androidBootImage -o boot.img
nix build .#nixosConfigurations.<host>.config.system.build.rootfsImage -o rootfs.img
```

Use the boot image and root image from the same commit and profile. The boot image contains the store path of the system that the root image holds.

### Prepare the userdata image (production profile)

The commands create `userdata.img`, a LUKS2 container with the root file system inside it, and write the login password hash. `cryptsetup luksFormat` asks for the new passphrase. `openssl passwd -6` asks for the new login password. Replace `<hashedPasswordFile>` with the host's `fmf.user.hashedPasswordFile`.

```sh
size=$(( $(stat -L -c %s rootfs.img) + 32 * 1024 * 1024 ))
truncate -s "$size" userdata.img
sudo cryptsetup luksFormat --type luks2 --sector-size 4096 userdata.img
sudo cryptsetup open userdata.img fmf-install
sudo dd if=rootfs.img of=/dev/mapper/fmf-install bs=4M conv=fsync status=progress
mnt=$(mktemp -d)
sudo mount /dev/mapper/fmf-install "$mnt"
hash=$(nix shell nixpkgs#openssl -c openssl passwd -6)
sudo install -d -m 0700 "$mnt$(dirname <hashedPasswordFile>)"
printf '%s\n' "$hash" | sudo install -m 0600 /dev/stdin "$mnt<hashedPasswordFile>"
unset hash
sudo umount "$mnt" && rmdir "$mnt"
sudo cryptsetup close fmf-install
```

Expect no errors. `sudo cryptsetup luksDump userdata.img` shows `Version: 2`. Keep the passphrase in your password manager: there is no recovery key. If a command fails, run `sudo umount "$mnt"` and `sudo cryptsetup close fmf-install` as necessary, delete `userdata.img` and start again.

### Prepare the userdata image (bring-up profile)

```sh
cp --sparse=always rootfs.img userdata.img
chmod u+w userdata.img
mnt=$(mktemp -d)
sudo mount -o loop userdata.img "$mnt"
hash=$(nix shell nixpkgs#openssl -c openssl passwd -6)
sudo install -d -m 0700 "$mnt$(dirname <hashedPasswordFile>)"
printf '%s\n' "$hash" | sudo install -m 0600 /dev/stdin "$mnt<hashedPasswordFile>"
unset hash
sudo umount "$mnt" && rmdir "$mnt"
```

### Flash and start

**This erases the `userdata` partition**, including any Android data. Run on the installing computer with the phone in fastboot mode:

```sh
fastboot devices
fastboot flash boot boot.img
fastboot flash userdata userdata.img
fastboot reboot
```

`fastboot devices` must list exactly one device. `fastboot flash boot` writes the boot partition of the active slot. fastboot sends a large image in sparse parts; this is normal. Some devices need more steps (for example erasing `dtbo`); see the host's own guide.

In the production profile, unl0kr asks for the LUKS2 passphrase. Then the greeter starts. Log in with the password from the userdata step. Over SSH, check the first-boot steps:

```sh
systemctl status fmf-register-nix-paths --no-pager
findmnt / && df -h /
```

Expect the unit `active (exited)`, `/` on `/dev/mapper/cryptroot` (production) or the userdata partition (bring-up), and a size close to the partition size.

### Update and roll back

Deploy changes from a computer with the usual `nixos-rebuild --target-host` command, or run `sudo nixos-rebuild switch --flake .#<host>` on the phone. Each switch rewrites the boot image of the running slot. A switch between profiles fails on purpose (see the module README); reinstall instead.

If a new generation does not start, enter fastboot mode and start a known good boot image without writing it: `fastboot boot boot.img`, using an image built from the previous working commit. Then, on the phone, run `sudo nixos-rebuild switch --rollback` to make that generation permanent. Rollback does not revert user data.

## Phone hardware and recovery

For a new phone, first validate the model-specific boot chain, kernel/device tree, firmware, DRM/KMS, touchscreen and encrypted storage. Replace the host's hardware definition, not the archetype. Select features separately: `networking.modemmanager.enable` and NetworkManager profiles for mobile broadband, GNOME Calls and Chatty for telephony/SMS, `services.mmsd` where a carrier needs MMS, geoclue or gpsd for positioning, libcamera and Snapshot for supported cameras, and `hardware.sensor.iio.enable` for accelerometer-driven rotation. UPower and feedbackd can be useful without a battery or vibration motor; power profiles, suspend/resume, audio routing and modem wake must be qualified on the actual phone. Do not copy site-specific auto-unlock, builders or server workloads to a phone by default. The tuigreet prompt needs a keyboard; on a phone use `fmf.desktop.phosh.greeter = "phrog"` and test it on the device.

If the session fails, use Ctrl+Alt+F2 and log in, or use existing SSH access. Inspect `journalctl -b -u greetd` and `journalctl --user -b`. From a recovery console, stop greetd with `sudo systemctl stop greetd` if necessary. For a failed test activation, reboot to the unchanged default generation; after a persistent activation, boot the previous generation or run `sudo nixos-rebuild switch --rollback`. Rollback does not revert mutable user data.

If greetd records `session opened` but returns to the prompt, check `journalctl -b -t phoc` for startup errors before resetting the password. If Phoc cannot find `gnome-session`, check that the running generation includes the FMF launcher that sets `PHOSH_SESSION_BIN` to the GNOME session executable. This does not require enabling the GNOME desktop. If the user journal shows `gnome-session` reporting `Failed to fill session`, check that `/run/current-system/sw/share/gnome-session/sessions/phosh.session` exists.
