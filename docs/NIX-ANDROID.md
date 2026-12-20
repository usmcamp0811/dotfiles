---
type: Guide
title: Manage apps and settings on an Android phone with nix-android
description: Declare the apps and settings of a phone that already runs Android (stock, GrapheneOS, /e/OS), review a plan and apply it over USB adb, without root, bootloader unlock or reflashing.
tags: [android, nix-android, adb, e-os, mobile]
status: draft
---

# Manage apps and settings on an Android phone with nix-android

[nix-android](https://github.com/devindudeman/nix-android) declares the apps and settings of a phone that already runs Android. On your computer it builds a manifest from Nix, compares it with the phone over adb (`plan`), and applies the difference (`switch`). It needs no root, no unlocked bootloader and no app on the phone. It does not install or change the operating system.

FMF has three separate ways to work with phones. They do not depend on each other, and one flake can use all three for the same phone:

| Output | Tool | What it does | Guide |
| --- | --- | --- | --- |
| `androidConfigurations.<name>` | nix-android | Apps and settings on a phone that runs Android | this page |
| `robotnixConfigurations.<name>` | Robotnix | Builds an Android operating system image | [ANDROID.md](ANDROID.md) |
| `nixosConfigurations.<name>` | NixOS | NixOS (Phosh) as the phone's operating system | [MOBILE.md](MOBILE.md), [PHONE-FIRST-INSTALL.md](PHONE-FIRST-INSTALL.md) |

**Status: draft.** The integration, the example and the checks are evaluated and built (see [Test](#test)). Nothing in FMF has been applied to a physical phone. Upstream calls nix-android alpha.

## How it fits together

| Part | File | Role |
| --- | --- | --- |
| Pin | `.tack/pins.toml` (`nix-android`) | Exact upstream revision, with upstream's own locked nixpkgs (`exclude_follow`; see [Known limits](#known-limits)). Downstream flakes get it through FMF; they do not pin it again. |
| Discovery | `lib/nix-android/default.nix` (`mkNixAndroidConfigurations`) | One `androidConfigurations.<name>` per `systems/android/<name>/nix-android.nix`, with `systems/android/<name>/apps.lock.json` as its lock. The output name is the default `device.name`. |
| Modules | `modules/nix-android/` (`nixAndroidModules`) | Reusable device modules, imported into every device. [FUTO Keyboard](../modules/nix-android/futo-keyboard/README.md) and [files on the phone](../modules/nix-android/files/README.md) (`fmf.files`). |
| Command | `packages/scripts/android-rebuild` | Upstream's CLI with FMF's safety rules ([README](../packages/scripts/android-rebuild/README.md)). |
| Example | `systems/android/example-eos-phone/` | A complete device with a lock; template `nix-android-phone`. |
| Test | `checks/nix-android` | Discovery, modules, defaults, lock validation and the command's rules. |

Robotnix reads `systems/android/<name>/robotnix.nix` from the same directory tree. A directory can hold both files; each tool reads only its own. Neither file is called `default.nix`, so Snowfall does not treat the phone as a NixOS host.

**FMF owns** the pin, the discovery, the reusable modules, the command, the example and this guide. **A downstream flake owns** its phones: the `nix-android.nix` files, the app inventories, personal settings and the lock files. Do not put app inventories, account names, serial numbers or other device identifiers into FMF.

A device module uses upstream's options (`device`, `apps`, `android`; full list in upstream [OPTIONS.md](https://github.com/devindudeman/nix-android/blob/321707a4cb38496e7d513390ef325b43ff8df741/docs/OPTIONS.md)) and FMF's modules (`fmf.apps.*`). It is evaluated with `lib.evalModules`, not as NixOS: there is no `pkgs`, `config.fmf.*` from NixOS or `lib.fmf` in it.

## Compatibility

Upstream supports Google Pixel phones with stock Android or GrapheneOS, owner user 0, over adb shell (uid 2000), with the bootloader locked. It tests changes on an Android 15 emulator and has read-only evidence from a Pixel 9 Pro (Android 16) and a Pixel 6 (GrapheneOS, Android 17). Upstream calls other Android builds "best-effort" ([LIMITS.md](https://github.com/devindudeman/nix-android/blob/321707a4cb38496e7d513390ef325b43ff8df741/docs/LIMITS.md)). The computer that runs adb must be `x86_64-linux` or `aarch64-darwin`.

/e/OS is not an upstream target. The facts below come from e Foundation documentation and source; none of them was tested with nix-android:

- /e/OS supports the Fairphone (Gen. 6/6+) (`FP6`) with official builds based on Android 16, and the bootloader can be relocked after installation ([FP6 device page](https://doc.e.foundation/devices/FP6), [bootloader relocking](https://doc.e.foundation/os/learn/bootloader-relocking/)). Murena sells the phone with /e/OS and a locked bootloader.
- /e/OS is derived from LineageOS/AOSP. Nothing documents changes to the `pm`, `cmd`, `settings`, `ime` or `appops` shell commands that nix-android uses.
- App Lounge (`foundation.e.apps`) installs apps from the Google Play catalogue (anonymously or with a Google account), from F-Droid's catalogue and as web apps. It handles `market://details?id=` and `https://play.google.com/store/apps/details?id=` links, and records `com.android.vending` as the installer of the Play apps it installs ([App Lounge source](https://gitlab.e.foundation/e/os/apps), [App Lounge documentation](https://doc.e.foundation/os/apps/app-lounge/)).
- `com.android.vending` on /e/OS is microG's companion ("FakeStore"), not the Play Store. It forwards Play links to another handler, normally App Lounge ([GmsCore source](https://gitlab.e.foundation/e/os/GmsCore)).
- microG passes Play Integrity's basic verdict only; device and strong integrity are not available ([microG on /e/OS](https://doc.e.foundation/os/apps/microg/)). Apps that require device integrity fail, also with a relocked bootloader.

What each function means on /e/OS:

| Function | Upstream evidence | Status on /e/OS |
| --- | --- | --- |
| Read-only `import`, `plan`, `status` | Pixel stock and GrapheneOS | Needs a device test |
| Install apps from F-Droid, other F-Droid repositories, GitHub/Gitea releases, vendor URLs, local APKs (`adb install`) | Emulator and Pixel | Needs a device test; uses only standard `adb install` |
| Check that Play/App Lounge apps are installed (`apps.play`) | Pixel | Needs a device test; App Lounge records `com.android.vending` as installer |
| Open the next missing app's listing (`assist`) | Pixel with the Play Store | **Experimental.** It opens the listing in `com.android.vending`, which is FakeStore on /e/OS; App Lounge should receive it. If not, install from App Lounge by hand. |
| Dark mode, raw settings, Private DNS, default-app roles, runtime permissions, app-ops, input methods, battery-optimization exemptions, package disable/suspend, app links, locales, Data Saver, Do Not Disturb | Emulator (all), Pixel (reads) | Needs a device test; upstream verified writes on the AOSP emulator only |
| `bootstrap` of a wiped phone | Emulator | Needs a device test |
| Work profile, Private Space, other Android users | | Unsupported |
| App data, accounts, Keystore keys, eSIMs | | Unsupported (no adb primitive) |
| Split APKs and app bundles; downgrades | | Unsupported |
| Wi-Fi networks, Quick Settings layout, per-app Data Saver | | Unsupported |

Do not assume that a function tested on GrapheneOS works on /e/OS. Read every plan on the phone before the first `switch`, and keep the first runs small.

## Add a phone to a flake

Prerequisites: an FMF-based flake that gets FMF through Tack (see [DOWNSTREAM-FLAKE.md](DOWNSTREAM-FLAKE.md)) and a controller (`x86_64-linux` or `aarch64-darwin`) with Nix.

1. Add the output to the flake (Campground and FMF do this already):

   ```nix
   androidConfigurations = inputs.fmf.lib.mkNixAndroidConfigurations {src = ./.;};
   ```

   `inputs.fmf` is the FMF flake; in a Tack-based flake it is the `fmf` pin. The command for `nix run .#android-rebuild` is FMF's package: add `packages/android-rebuild/default.nix` with `{pkgs, inputs, ...}: inputs.fmf.packages.${pkgs.stdenv.hostPlatform.system}.android-rebuild`, or install `pkgs.fmf.android-rebuild` on the controller.

2. Copy the example into `systems/android/<NAME>/`. `<NAME>` becomes `androidConfigurations.<NAME>`. If the same phone is also a NixOS host or a Robotnix device, you can use the same name; the outputs are separate.

   ```sh
   mkdir -p systems/android/<NAME>
   cd systems/android/<NAME>
   nix flake init -t gitlab:usmcamp0811/dotfiles/nixos#nix-android-phone
   cd -
   ```

3. Edit `systems/android/<NAME>/nix-android.nix`. Remove the example apps. Then empty the lock and add both files to Git (Nix sees only files that Git tracks):

   ```sh
   printf '%s\n' '{"abi":"arm64-v8a","lockedAt":0,"packages":{}}' > systems/android/<NAME>/apps.lock.json
   git add systems/android/<NAME>
   ```

4. [Lock the app sources](#update-the-app-lock) and build the manifest.

### Choose a source for each app

Every app has exactly one source. Prefer the first that exists (upstream [USING.md, "Choosing a lane"](https://github.com/devindudeman/nix-android/blob/321707a4cb38496e7d513390ef325b43ff8df741/docs/USING.md#choosing-a-lane)):

| Source | Option | Installed | Identity check |
| --- | --- | --- | --- |
| F-Droid | `apps.fdroid.packages` | Unattended | Signed repository index; hash and signer locked |
| Another F-Droid repository (developer's own) | `apps.fdroid.repos.<name>` with `url` and `fingerprint` | Unattended | As above, under the fingerprint you declare |
| GitHub or Gitea releases | `apps.release.<pkg>.github` / `.gitea` | Unattended | Package ID checked; hash and signer locked at first update (trust on first use) |
| Vendor update JSON, versioned URL, or a page that links one APK | `apps.release.<pkg>.updateJson` / `.url` / `.html` | Unattended | As above |
| Local APK file | `apps.local.<pkg>.apk` | Unattended | The file is the pin; package ID checked |
| Google Play catalogue (App Lounge on /e/OS) | `apps.play` | You install and confirm on the phone | Presence of the package ID only |
| Anything else a person installs | `apps.attended` | You install | Presence of the package ID only |

- When a developer publishes the signing certificate of a release app, pin it: `apps.release.<pkg>.signerSha256 = ["<64 hex>"];`. The build then refuses an APK with another signer.
- Android only upgrades an app with an APK from the same signer. If the phone already has the app from another source (often the Play build), `plan` reports `upgrade WILL fail`. Then either uninstall the app on the phone (its data is lost unless you back it up first) or declare it in `apps.play`.
- Do not use APK mirror sites. Use only the developer's own channels.
- On /e/OS, declare proprietary apps in `apps.play`. `switch` and `plan` stop (exit 4) until every one of them is installed. Remove an app from the list if it cannot be installed or does not work.

### Settings

FMF uses upstream's options directly; it does not wrap them. Each setting is optional; `null`, `[]` or `{}` leaves it unmanaged.

| Setting | Option | Notes |
| --- | --- | --- |
| Dark mode | `android.darkMode = true;` | Only while the owner user is in the foreground. |
| Default keyboard | `android.inputMethod = { enabled = [c]; default = c; };` with a component `package/.Service`, or `fmf.apps.futo-keyboard.defaultInputMethod` | Keep the stock keyboard enabled. |
| Voice input of a keyboard | `android.permissions.<ime>.revoke = ["android.permission.RECORD_AUDIO"];`, or `fmf.apps.futo-keyboard.voiceInput = false;` | Removes microphone access for that app only. |
| Default browser, SMS, dialer, launcher | `android.defaultApps.{browser,sms,dialer,home} = "<package>";` | The app must be installed or declared. |
| App permissions, notifications | `android.permissions.<pkg>.grant` / `.revoke` (for example `android.permission.POST_NOTIFICATIONS`) | Runtime permissions the app requests only. |
| App operations | `android.appOps.<pkg>.<OP> = "allow" \| "ignore" \| "deny" \| "default" \| "foreground";` | Package-level only. |
| Battery optimization | `android.batteryOptimization.exempt = [ ... ];` / `.unexempt` | Device-wide per app. Removing an entry does not undo it; use `unexempt`. List only apps that must run in the background (messaging, VPN). |
| Private DNS | `android.privateDns = "off" \| "opportunistic" \| "<hostname>";` | Leave `null` when a VPN app owns DNS. |
| App link handling | `android.appLinks.<pkg> = { allowed = true; selected = ["example.com"]; };` | User selection only. |
| Disable apps | `android.packages.disabled = [ ... ];` | Ensure-only: removing an entry does not enable the app again. Check what a system package does before you disable it. |
| Android settings tables | `android.settings.{global,secure,system}.<key> = <value>;` | Keys depend on the Android version. Check with `adb shell settings get <table> <key>` first. |
| Undeclared apps | `apps.cleanup = "none" \| "report" \| "uninstall";` | `"report"` lists them in every plan, and FMF's `switch` asks which of them to uninstall (none by default). `"uninstall"` deletes all of them and their data at every switch; FMF's command needs `--allow-uninstall` for it. |
| Files (wallpapers, ringtones, documents) | `fmf.files = [{ source = ./file.jpg; target = "/sdcard/Pictures/file.jpg"; }];` | FMF's `android-rebuild` copies missing or changed files during `switch` (listed by `plan`); never deletes. Choose a wallpaper or ringtone on the phone. [Module](../modules/nix-android/files/README.md). |

## Commands

Run the commands from the flake's root on the controller. `android-rebuild` is on `PATH` where the controller installs `pkgs.fmf.android-rebuild`; otherwise use `nix run .#android-rebuild -- <command> ...`. Replace `<NAME>` with the configuration name and `<SERIAL>` with the phone's adb serial.

| Command | Changes the phone | Purpose |
| --- | --- | --- |
| `android-rebuild import --serial <SERIAL>` | No | Print a draft `nix-android.nix` from the phone's current state |
| `android-rebuild update --flake .#<NAME> --lock systems/android/<NAME>/apps.lock.json` | No | Resolve and lock the app sources (network, no phone) |
| `android-rebuild build --flake .#<NAME>` | No | Build the manifest and fetch every APK (no phone) |
| `android-rebuild plan --flake .#<NAME> --serial <SERIAL>` | No | Show what `switch` would change |
| `android-rebuild switch --flake .#<NAME> --serial <SERIAL>` | Yes, after you type `yes` | Apply the plan |
| `android-rebuild status --flake .#<NAME> --serial <SERIAL>` | No | Drift since the last `switch` |
| `android-rebuild generations --flake .#<NAME>` | No | List recorded `switch` runs |
| `android-rebuild assist --flake .#<NAME> --serial <SERIAL> [--watch]` | Opens a store page | Open the next missing `apps.play` app |
| `android-rebuild bootstrap --flake .#<NAME> --serial <SERIAL>` | Yes, after you type `yes` | Rebuild a new or reset phone in phases |

Exit codes: 0 in sync or applied, 1 error, 2 usage error or refused, 3 changes pending, 4 waiting for apps a person must install.

### Connect the phone

Use a USB cable. FMF does not enable wireless debugging.

1. On the phone: Settings → About phone → tap **Build number** seven times. On /e/OS the entry can also be under Settings → About phone → Android version; search the settings for "Build number".
2. Settings → System → Developer options → turn on **USB debugging**.
3. Connect the cable. Unlock the phone. Accept **Allow USB debugging?** for this computer.
4. On the controller:

   ```sh
   adb devices
   ```

   Expected: one line `<SERIAL>	device`. `unauthorized`: accept the prompt on the phone. `no permissions`: you are not logged in at the controller's own screen (systemd gives USB access to the local seat's user, not to an SSH session). Nothing listed: try another cable or select **File transfer** in the phone's USB notification.

5. Use the serial from the first column in every command. With two devices connected, check that it is the right one: `adb -s <SERIAL> shell getprop ro.product.model`.

When you finish, turn off USB debugging on the phone, or revoke the authorization (Developer options → Revoke USB debugging authorizations).

### Import an existing phone

```sh
(umask 077; android-rebuild import --serial <SERIAL> > /tmp/<NAME>-imported.nix)
```

The output is a draft of the phone's apps, permissions and settings. It is personal data: keep it out of Git and copy into `nix-android.nix` only the lines you want to declare. Apps that App Lounge installed from Google Play appear in `apps.play`; other apps appear in `apps.attended` until you give them a source.

### Update the app lock

```sh
android-rebuild update --flake .#<NAME> --lock systems/android/<NAME>/apps.lock.json
android-rebuild build --flake .#<NAME>
git diff systems/android/<NAME>/apps.lock.json
git add systems/android/<NAME>/apps.lock.json
```

`update` reads the declared sources, downloads metadata and each release APK, checks package IDs and signers and rewrites the lock. A source that changed its signer stops the update; accept a rotation only after you confirm it with the developer: `--allow-signer-rotation <PKG>`. `build` downloads every APK by its locked hash and checks package ID, version and signer again. Review signer changes in the lock diff before you commit.

### Review and apply

```sh
android-rebuild plan --flake .#<NAME> --serial <SERIAL>
android-rebuild switch --flake .#<NAME> --serial <SERIAL>
android-rebuild plan --flake .#<NAME> --serial <SERIAL>
```

Read every plan line. `switch` prints the plan, asks, recomputes and applies it in order. It is not a transaction: if a step fails, the steps before it stay applied, and the next `plan` shows the rest. Keep the phone unlocked during `switch`. After it, the second `plan` must print `✓ device matches manifest`. Do not hard-reboot right after `switch`; use the normal power menu, because Android writes some state later.

### Detect drift

```sh
android-rebuild status --flake .#<NAME> --serial <SERIAL>
```

`status` compares the phone with the last applied manifest, recorded under `~/.local/state/nix-android/<NAME>/` on the controller that ran `switch`. Exit 3 means drift. With `apps.cleanup = "report"`, `plan` also lists apps that are installed but not declared. Neither command changes the phone. FMF schedules nothing: run them when you choose.

### Install apps that need a person (App Lounge)

`plan` lists missing `apps.play` apps and exits 4. Install them from App Lounge on the phone (search by name, or open `https://play.google.com/store/apps/details?id=<PACKAGE>` on the phone), or let `assist` open the next one:

```sh
android-rebuild assist --watch --flake .#<NAME> --serial <SERIAL>
```

You sign in, pay and confirm in App Lounge yourself. nix-android never does. Paid apps need a Google account in App Lounge.

### Provision a new or reset phone

1. Install and set up the operating system on the phone (for /e/OS: the e Foundation installer; see the [FP6 page](https://doc.e.foundation/devices/FP6)). nix-android does not do this.
2. [Connect the phone](#connect-the-phone).
3. Run `plan` and read it. Expect exit 4: the `apps.play` apps are missing.
4. Run `bootstrap`:

   ```sh
   android-rebuild bootstrap --flake .#<NAME> --serial <SERIAL>
   ```

   It installs the locked apps, then opens each missing `apps.play` app in order (install it on the phone), then applies the settings. If it stops, fix the reason and run it again; it continues from what is left.

5. Run `plan` until it prints `✓ device matches manifest`.
6. Restore app data separately (see [App data](#app-data-is-not-configuration)).

## Safety

By default nix-android adds and never removes: it does not uninstall undeclared apps, delete app data, clear accounts, downgrade apps, disable anything you did not list, reset the phone, or touch the bootloader, firmware or operating system. It changes nothing that a shell user (uid 2000) cannot change, and it cannot bypass permission prompts, Play Integrity or banking app checks.

FMF's `android-rebuild` adds these rules ([README](../packages/scripts/android-rebuild/README.md)):

- Every device command needs `--serial`; `ANDROID_SERIAL` is ignored. Upstream never picks the first connected device.
- `switch` and `bootstrap` need the configuration name, show the plan and apply it only after you type `yes`.
- `apps.cleanup = "uninstall"` needs `--allow-uninstall` on `switch` or `bootstrap`.
- Files from `fmf.files` are copied only after the same confirmation, only under `/sdcard/`, and never deleted.
- With `apps.cleanup = "report"`, `switch` asks which of the reported undeclared apps to uninstall (numbers, `all` or none, then `yes`), and uninstalls them only after the switch succeeds.

FMF does not enable wireless adb and does not run anything on a schedule.

Never put credentials, tokens, VPN keys, adb keys, bank data, app data or device identifiers (serial, IMEI, phone number) into Git, a Nix file, a lock file or the Nix store. The adb key stays in `~/.android/` on the controller. A local APK (`apps.local`) is copied into the Nix store; do not use one that contains secrets.

## App data is not configuration

A nix-android configuration and its lock restore which apps are installed and some settings. They do not restore app data, accounts, login sessions, messages, two-factor secrets, VPN credentials, Android Keystore keys or eSIMs. adb cannot read or write them. Plan a separate backup for each app that matters:

- Use the app's own export or backup (for example an encrypted backup file you store off the phone), and test the restore on a spare phone or a reset one.
- Platform backup (Seedvault and its forks, such as Murena's "Backup" on /e/OS) covers apps that allow backup; apps can opt out, and hardware-bound keys never move.
- Banking and payment apps, authenticators and VPN apps often bind to the device. Expect to enroll again.
- An eSIM is re-issued by the carrier.

## A NixOS phone and an Android phone on the same hardware

A downstream flake can keep `nixosConfigurations.<name>` (NixOS) and `androidConfigurations.<name>` (Android) for the same phone. Both configurations stay in the repository. The phone runs one operating system at a time, and changing it is a reinstall:

- **Android to NixOS:** unlock the bootloader (this erases the phone), then install NixOS ([PHONE-FIRST-INSTALL.md](PHONE-FIRST-INSTALL.md)). The Android configuration is not used while NixOS runs.
- **NixOS to Android:** install the Android distribution with its own installer (this erases the phone). Relock the bootloader only if the distribution supports it, and only after it starts. Then [provision the phone](#provision-a-new-or-reset-phone) from the Android configuration.

Back up the data of the running system first. Follow the device's own warnings: some phones are permanently damaged by older firmware (anti-rollback) or by relocking the bootloader with an unsigned system.

## Test

Without a phone (on an `x86_64-linux` machine that uses the build farm):

```sh
nix build .#checks.x86_64-linux.nix-android
nix build .#androidConfigurations.example-eos-phone.manifest
```

`checks/nix-android` checks discovery and the separation from Robotnix and NixOS, the FUTO Keyboard module, upstream's additive defaults, that evaluation rejects a stale or tampered lock, and every rule of FMF's `android-rebuild` against a stub. Building the example manifest downloads its APKs by hash and checks their package IDs and signers. A downstream flake checks its own inventory (Campground: `checks/field-phone-android`).

With an emulator (manual, needs KVM on `x86_64-linux` and several GB for the Android SDK; tests the pinned engine and FMF's command, not /e/OS):

```sh
# Terminal 1: start upstream's Android 15 emulator as emulator-5554 (Ctrl-C stops and deletes it)
nix run .#pins.nix-android.packages.x86_64-linux.emulator
# Terminal 2: plan and apply upstream's x86_64 test device
android-rebuild plan   --flake github:devindudeman/nix-android/321707a4cb38496e7d513390ef325b43ff8df741#bench --serial emulator-5554
android-rebuild switch --flake github:devindudeman/nix-android/321707a4cb38496e7d513390ef325b43ff8df741#bench --serial emulator-5554
android-rebuild plan   --flake github:devindudeman/nix-android/321707a4cb38496e7d513390ef325b43ff8df741#bench --serial emulator-5554
```

Expected: the last `plan` prints `✓ device matches manifest`. The example device is `arm64-v8a`, so it does not apply to the `x86_64` emulator.

On a phone: the first test is read-only (`import`, `plan`). See the downstream flake's runbook for the device checklist.

## Troubleshooting

| Message | Cause and fix |
| --- | --- |
| `android-rebuild (FMF): plan needs --serial SERIAL` | Add `--serial <SERIAL>` from `adb devices`. |
| `adb device '<SERIAL>' not found (attached: ...)` | Wrong serial, cable, or the phone is in charge-only mode. |
| `adb device '<SERIAL>' is unauthorized` | Unlock the phone and accept the USB debugging prompt. |
| `no permissions (... udev rules ...)` from `adb devices` | Log in at the controller's own screen; USB access is given to the local seat's user. |
| `'<pkg>' not in apps.lock.json — run android-rebuild update` | A declared app has no lock entry. Run `update` with `--lock`. |
| `lock source is stale` / `repository fingerprint is stale` | You changed an app's source. Run `update`. |
| `apps.lock.json targets 'x', but device.abi is 'y'` | Run `update` after changing `device.abi`. |
| `APK for <pkg> does not match apps.lock.json: signer ... is not a locked signerSha256` | The downloaded APK has another signer than the lock. Do not override it: find out why. |
| `no release asset matched package id <pkg>` | The release has no APK with that package ID for the ABI, or the asset failed verification. Check the release's asset names; some projects publish a different package ID (flavor) on GitHub. |
| `vendor APK URL is not HTTPS for <pkg>: <file>.apk` (`html` source) | The page links the APK with a relative link, which the pinned revision does not follow. Declare the versioned URL with `url` instead. |
| `<pkg> upgrade WILL fail` in `plan` | The installed app has another signer. Uninstall it on the phone (back up its data first) or declare it in `apps.play`. |
| Exit 4, `blocked on ... apps` | Install the listed `apps.play` / `apps.attended` apps on the phone. |
| `<pkg> does not request <permission>` | Remove that grant: the app does not use the permission. |
| `cannot read apps.cleanup of ...` | The configuration does not evaluate; run `android-rebuild build --flake .#<NAME>` to see the error. |

## Roll back

nix-android has no rollback of the phone. Android does not allow downgrades, and app data is not managed. To undo a change: revert the configuration in Git, run `plan`, and apply the reverse change with `switch` where the option is reconciled (permissions, settings, roles, input methods). Ensure-only options (disabled packages, battery exemptions) are undone by hand on the phone or with their inverse option (`unexempt`). An uninstalled app comes back with `switch` but without its data. `generations` lists earlier applied manifests for comparison.

## Known limits

- **Upstream support:** Pixel stock and GrapheneOS only; /e/OS and the Fairphone are not tested by upstream or by FMF.
- **Signer parsing and nixpkgs:** the pin keeps upstream's own nixpkgs. The `apksigner` in FMF's newer nixpkgs prints `V3.0 Signer: certificate SHA-256 digest:` lines, which this revision's parser (`apk_signer_digests` in `engine/read-state.sh`) does not read, so every APK would fail verification. Re-test this before following another nixpkgs.
- **`html` source:** links relative to the page (`app-1.2.apk`) are not resolved; only absolute and root-relative (`/app-1.2.apk`) links work.
- **`assist`:** opens listings in `com.android.vending` only. On /e/OS that relies on FakeStore forwarding to App Lounge.
- **`apps.play` blocks `switch`:** every listed app must be installed before any setting is applied.
- **`android-rebuild update` and `build`** pass `--max-jobs 8` to `nix build`. Set `NIX_ANDROID_MAX_JOBS` to change it (a positive number).

Upstream changes that would remove some of these, suitable for a contribution: accept the `V<n> Signer:` output in `apk_signer_digests`; resolve page-relative links in the `html` source against the page URL; a configurable store package for `assist` (for example `foundation.e.apps`).
