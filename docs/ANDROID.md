---
type: Guide
title: Declarative Android with Robotnix
description: Define Android devices and APK preloads, evaluate images, and separate ROM builds from release signing and provisioning.
tags: [android, robotnix, build-farm]
---

# Declarative Android with Robotnix

**Experimental. Do not use the example or this pin for a daily driver.**
Robotnix declares itself unmaintained and alpha quality. FMF's
[Tack pin](../.tack/pins.toml) is the upstream 2026-12-10 revision
`08685332dceb41bef8bc9210ce397dc73516567a`, not a December Android security
release. It retains Robotnix's own locked nixpkgs and SDK inputs. The last
source refreshes in this tree are April 2026 for LineageOS and May 2026 for
GrapheneOS; individual device locks may be older.
To change the pin, review the candidate source locks and update the exact
revision in `.tack/pins.toml`, then run `tack update robotnix` from FMF.
Do not drop the follow exclusion: changing its toolchain changes both
compatibility and cache identity.

Robotnix devices are the flake output `robotnixConfigurations.<name>`
(built by `lib.fmf.mkRobotnixConfigurations`, modules in
`robotnixModules`). Before 2026-12-19 these names were
`androidConfigurations`, `mkAndroidConfigurations` and `androidModules`;
`androidConfigurations` now holds nix-android devices. To manage apps and
settings on a phone that already runs Android, without building an image,
see [Manage apps and settings with nix-android](NIX-ANDROID.md).

## Discover devices and compose modules

Add `systems/android/<name>/robotnix.nix` at the flake root. `<name>` is
the flake output name, not necessarily the hardware codename. Do not name
the entry point `default.nix`: Snowfall would treat it as a NixOS host.
The build host is `x86_64-linux` even for ARM phones.
See the [Pixel 6 Pro example](../systems/android/example-pixel-6-pro/robotnix.nix).
It selects GrapheneOS's stable channel for the `raven` hardware codename.
It has no production keys, updater, or MicroG. The phone archetype selects
`user` and enables the mobile suite.
You can instead select the suite or the F-Droid module independently.
To copy the same module into an FMF-based flake after FMF publishes the
template, run this from that flake's root:

```sh
mkdir -p systems/android/my-phone
(cd systems/android/my-phone && nix flake init -t gitlab:usmcamp0811/dotfiles/nixos#android-phone)
```

Change the device and flavor for your hardware; this is a device module,
not a standalone flake.

FMF's [`mkRobotnixConfigurations`](../lib/android/default.nix) finds
`robotnix.nix` in the immediate directories under `systems/android/` and
calls `robotnix.lib.robotnixSystem`
with one configuration module whose `imports` list contains the device,
FMF modules, and optional shared downstream modules. Robotnix supplies
`pkgs`, `lib`, `apks` and `robotnixlib` inside modules; it does not use
NixOS special arguments or FMF's NixOS overlays or `pkgs`. Use
`robotnixModules` to inspect FMF's shared module paths. To extend FMF, add
a gated module under `modules/android/` and register it in the helper.
Group features under `fmf.suites.*` and roles under `fmf.archetypes.*`.
Keep device facts and flavor selection in the device entry point.
Use Robotnix options directly for OS properties, `resources`, `framework`
overlays, and flavor-specific knobs rather than duplicating them in FMF.

A downstream flake that already gets `fmf` through Tack adds this **flake
output**, not another pin. `src` is the downstream flake root. `modules`
is optional; per-device extra modules can instead be `imports` in the
device's `robotnix.nix`.

```nix
robotnixConfigurations = fmf.lib.mkRobotnixConfigurations {
  src = ./.;
};
```

Set `flavor = "lineageos"` with an explicit `flavorVersion` and check
device and vendor dependencies in that branch's lock. For
`flavor = "grapheneos"`, explicitly select `grapheneos.channel`, check the
resolved release and vendor blob metadata, and leave `grapheneos.officialBuild`
and `apps.updater.enable` off until a custom update channel is ready. Set
`stateVersion = "3"` for new installations at this pin and keep it stable
across upgrades. A device in upstream metadata is not proof of a working
build. Missing sources, kernel/webview issues, unsupported branches and
outdated vendor blobs can still block a device.

## Declaring applications

Use `fmf.android.apps.<BuildModuleName> = apk;` with an already-signed,
standalone APK. Build module names accept ASCII letters, digits, and
underscores. For downloads, select a versioned APK URL and independently
check its digest and signing certificate. For example, the
[F-Droid module](../modules/android/fdroid/default.nix) pins the upstream
  version code, repository/archive URLs, and content hash with `pkgs.fetchurl`.
A separately pinned source build that produces a signed APK file also
fits this interface. A local source-build signature is not the upstream
developer signature; keep release signing out of Nix. Do not use a bundle
or split APK set as if it were a single APK.

FMF maps these entries to Robotnix `apps.prebuilt` with `PRESIGNED` and
non-privileged installation. It selects AOSP's validation-only path so
the build checks alignment rather than rewriting the APK. If validation
fails, use a compatible APK from its original signer; do not align or
re-sign it to force inclusion. Verify the signer of the APK extracted from
the finished image (`apksigner verify --print-certs`) and test an in-place
upgrade before promising signature preservation for a particular build.
Signature mismatch prevents in-place updates or can require clearing app
data. Only use Robotnix's low-level `apps.prebuilt` directly for a reviewed
privileged or custom-signed preload; privileged permissions also need an
explicit allowlist. Do not use the same build module name in both layers.

* FMF includes **F-Droid**. The stock Robotnix `apps.fdroid` module also
  installs its privileged extension. FMF deliberately does not enable it.
  Robotnix supports extra repository URLs and signing public keys via
  `apps.fdroid.additionalRepos`, but that path is coupled to its privileged
  module and only seeds a clean client. For FMF, add repositories with
  user consent and verify their public keys.
* **Aegis, WireGuard, Jellyfin, NewPipe and Termux** are candidates where
  a pinned single APK of the correct architecture is available. Choose
  one signer/channel for Termux and its add-ons. A **Bitwarden** client
  and a **Signal** standalone download are candidates; verify the source
  and signer rather than copying a Play bundle or scraping a moving URL.
* **Brave and Proton Mail** are not packaged here; a tested single APK
  source and provenance, or a compatible store install, is needed.
  No APK beyond F-Droid has been pinned or tested by FMF.

An APK declaration controls **installation** only. It does not set
runtime permissions, application preferences, accounts, VPN keys,
notification channels, or application data. A preload remains part of
the system partition until a new image removes it. Independently manage
updates, account enrollment and backups.

## Evaluate and build

From the FMF checkout on a Nix host configured to use the build farm,
make sure new source files are included in Git-backed flake evaluation
(use `git add -N` for local validation), then run:

```sh
nix eval --json .#robotnixConfigurations --apply builtins.attrNames
nix eval --raw .#checks.x86_64-linux.robotnix-example.drvPath
nix eval --raw .#robotnixConfigurations.example-pixel-6-pro.unsignedTargetFiles.drvPath
nix build --dry-run .#robotnixConfigurations.example-pixel-6-pro.unsignedTargetFiles
```

The check instantiates the example, including preload policy and build
output types. Neither evaluation nor a dry run builds or boots Android.
After an operator has reserved a compatible builder, build only the
needed output:

```sh
nix build .#robotnixConfigurations.example-pixel-6-pro.unsignedTargetFiles -o android-targets
nix build .#robotnixConfigurations.example-pixel-6-pro.img -o android-test-img
nix build .#robotnixConfigurations.example-pixel-6-pro.ota -o android-test-ota
```

`unsignedTargetFiles` is a directory containing the pre-release
target-files ZIP and `otatools.zip`. "Unsigned" means **not release
signed**; Android uses public test keys internally. The upstream
`unsignedTargetFiles` and `signedTargetFiles` exports are undefined at
this pin; FMF uses `config.build.android` for the directory. `img` is the
image ZIP; `factoryImg` packages a factory image where the source has
the required device packaging; `bootImg` extracts `IMAGES/boot.img`
when present. The Nix `ota` target is a development artifact, not a
production update. `releaseScript` is the offline signing entry point.
All targets are lazy and a derivation may still fail while building.
Do not flash a test-key image or use it to relock a bootloader.

Robotnix requires Linux user namespaces and requests `big-parallel` on
an `x86_64-linux` builder. Upstream's older guidance starts at 250 GB of
free disk and 16 GB RAM; budget more for modern sources and outputs.
Check disk and inode headroom for both the store and a disk-backed build
directory, egress to pinned sources, RAM and job parallelism. The cache
can reuse exact fixed-output sources and successful derivations, not
partial AOSP object trees. Nix generally rebuilds the monolithic Android
derivation after inputs change; a warm source cache helps, not the same
as incremental compilation. Upstream's optional ccache expects a
writable `/var/cache/ccache` sandbox exception, so it remains off.
Review redistribution rights for proprietary blobs and APKs before
exporting a closure to a shared or public cache.
Evaluate its benefit and isolate its writers before introducing it.
Pinning alone does not prove bitwise reproducibility: compare clean builds
on independent builders before claiming it. Do not add Android builds to
general-purpose CI; measure wall time, peak disk/RAM and cache traffic
first. For a missing builder or source, check the farm's features or
pinned source availability.

## Release separately

The [Robotnix signing guide](https://docs.robotnix.org/signing.html)
describes the separate AVB, APK/APEX and OTA keys. Build `releaseScript`
on the farm client, not on the signer:

```sh
nix build .#robotnixConfigurations.example-pixel-6-pro.releaseScript -o android-release-script
```

This builds the example's signing entry point and its dependencies; it
does not run signing. Do not sign example artifacts for release. Transfer
the verified closure of the actual release script to a restricted
signing machine. Only unsigned inputs and public material belong in Nix and its
caches. On the signing machine, an authorized operator runs the script
outside Nix in a private output directory, pointing it at a restricted
key directory (or, after validation, a PKCS#11 setup). The script stages
file-backed keys in `/dev/shm`; require protected memory-backed storage
and review that behavior before use. No key material or PIN may enter Git,
the store, ordinary CI logs, caches, or unrestricted artifacts. The result
is signed target files and separate image/OTA artifacts; independently
verify AVB, OTA certificates, and APK signers before promoting. Incremental
OTAs need the exact previous signed target files and build ID. Keep full
OTAs for supported recovery paths. At this pin `releaseScript` also
attempts factory packaging, which requires bootloader/baseband metadata
and the factory generator. A partial run is not a successful release,
even if an OTA file exists.

Never point a custom build at upstream OTA services. Keep updates off
until the custom backend and correctly signed releases have been tested.
Do not assume the updater's generated metadata itself is authenticated
by a signature; enforce payload signatures and design metadata trust and
rollback protection separately.

Custom signing changes the device trust chain. Bootloader relocking is
device-specific and can lock out recovery. Preserve SELinux enforcing
mode, the app sandbox, encryption and hardware-backed keystores; verify
these, AVB and rollback indexes on spare hardware before any release.
Hardware attestation may identify the custom boot key. Play Integrity,
banking and NFC payments may reject a custom image even when AVB works.
Key changes can make existing backups or updates unusable. Do not rely
on Nix rollbacks for phone recovery: have a tested factory recovery path
and a separate data backup, and expect a wipe where keys or OS change.
An Android framework patch date says nothing about the freshness of
proprietary modem, bootloader, GPU or other firmware.

## Provision after boot

Keep provisioning independent of the ROM. Start with an inventory and
read/compare/apply/verify steps keyed by device and Android user, with
explicit consent and a log that contains no secrets. FMF's ADB workflow
for this is nix-android ([NIX-ANDROID.md](NIX-ANDROID.md)): it works the
same on a Robotnix build and on a stock ROM. No provisioning agent runs on
the phone.

| Mechanism | Scope and limits |
| --- | --- |
| Authorized ADB without root | Can install user APKs, inspect state and in some releases set shell-writable settings such as Private DNS. Some runtime permission grants are shell-accessible for debuggable/testing workflows; protected permissions, default roles, notifications, accessibility and secure settings are not reliably portable. Keep USB debugging off outside authorized servicing. |
| User UI or application import | Use consent for default apps, Wi-Fi, VPN, notifications, launcher changes, battery exemptions and accessibility. WireGuard tunnels, Aegis vaults and other app preferences need supported imports and protected inputs; private app data is not a portable configuration interface. |
| Managed app configurations and DPC | Use Android Enterprise managed configurations only if the app declares them. A work profile manages its own users/apps. Always-on VPN and some permission and network policies can be managed by a provisioned profile/device owner where supported; device owner enrollment can require a freshly reset device. |
| Framework resources and system properties | Robotnix overlays/properties can set some ROM defaults. They are build-time settings, not a way to change the active user or bypass secure-setting and sandbox restrictions on stock ROMs. |
| Backup and restore | Export in the app or use supported platform backup. Restore on disposable test data; hardware-bound keys, encrypted app data and profile ownership may not transfer. |

Treat OS builds, provisioning, and backup/restore as independent tests.
This approach can extend to stock GrapheneOS, LineageOS and Waydroid
without requiring a custom ROM.

## Upstream gaps

GrapheneOS, LineageOS, repo locks, vendor extraction, framework options and
signing have comparatively recent implementation, but no maintenance
guarantee. Vanilla and Anbox are disabled at the evaluator. Chromium
source builds, generic kernels/webview, Seedvault, Auditor, hosts-file
support and the emulator are marked unmaintained; the emulator builder
still exists upstream (`config.build.emulator`) but FMF does not present
it as supported. The Waydroid module describes Android 10 / LineageOS
17.1 `system.img` and `vendor.img` and is not imported by Robotnix. FMF
does not expose it as a flavor that works. A modern compatible Waydroid
build is a separate upstream effort; only the post-boot provisioning
approach and pinned APK selection are candidates for reuse today.
