---
type: Reference
title: android-rebuild (nix-android CLI with FMF's safety policy)
description: Command that plans and applies a nix-android phone configuration over adb, with upstream's syntax plus explicit device selection, a confirmed plan before every change, and an explicit opt-in for uninstalling apps.
tags: [android, nix-android, adb, android-rebuild]
status: draft
---

# android-rebuild

`android-rebuild` is the [nix-android](https://github.com/devindudeman/nix-android) command line tool at the revision FMF pins (`.tack/pins.toml`, `nix-android`), wrapped with four rules. The guide is [Manage apps and settings on an Android phone](../../../docs/NIX-ANDROID.md).

```sh
android-rebuild plan   --flake .#<NAME> --serial <SERIAL>    # read-only: what switch would change
android-rebuild switch --flake .#<NAME> --serial <SERIAL>    # plan, ask, then apply
```

Every option and exit code is upstream's (`android-rebuild --help`). The wrapper only refuses or asks before it passes the unchanged arguments to upstream:

| Rule | Why |
| --- | --- |
| `plan`, `switch`, `status`, `assist`, `bootstrap` and `import` need `--serial <SERIAL>` on the command line. `ANDROID_SERIAL` is removed from the environment. | Upstream accepts `ANDROID_SERIAL` instead of `--serial`. A variable left over in a shell would choose the phone without anyone typing it. |
| `switch` and `bootstrap` need `--flake <REF>#<NAME>`. | Upstream selects the only configuration of a flake when no name is given. The wrapper never guesses which configuration to apply. |
| `switch` and `bootstrap` run `plan` first, print it, and continue only after you type `yes` on the terminal. Without a terminal they stop. | Upstream applies at once. `switch` then recomputes the plan and applies it, so if the phone changed between the two, the applied plan (printed again) can differ; read it. |
| A configuration with `apps.cleanup = "uninstall"` is refused by `switch` and `bootstrap` unless you add `--allow-uninstall`. | Uninstalling deletes the app's data. Upstream does it whenever the configuration says so. |
| `update` needs `--lock <PATH>`. | Upstream writes `./apps.lock.json` by default. FMF keeps each device's lock at `systems/android/<NAME>/apps.lock.json`. |

The wrapper also adds one feature: the files in the configuration's [`fmf.files`](../../../modules/nix-android/files/README.md). `plan` lists each file that is missing on the phone or differs from the flake (`copy <name> -> <target>`), and `switch` and `bootstrap` copy them with `adb push` after you type `yes`, before upstream runs. Files are never deleted. The wrapper's `adb` is the same package that upstream uses, because two adb versions restart each other's server.

`switch` also lists the apps that its plan reports as `undeclared third-party package` (with `apps.cleanup = "report"`) and asks which to uninstall: numbers such as `1 3`, `all`, or Enter for none, followed by a `yes` confirmation, because uninstalling deletes app data. The chosen apps are uninstalled (`adb uninstall --user 0`) only after the switch succeeds. The list is read from upstream's plan notes: if their wording changes, nothing is offered and nothing is removed. The configuration's `apps.cleanup` stays `"report"`, so an app you install by hand is never removed unless you choose it.

Refusals print `android-rebuild (FMF): ...` and exit 2, like upstream's refused preflight. Upstream's exit codes pass through: 0 in sync or applied, 1 error, 2 usage or refused, 3 pending changes, 4 blocked on apps a person must install.

The wrapper runs `nix eval` once before `switch` and `bootstrap` to read `apps.cleanup`, so it needs `nix` on `PATH`, like upstream.

## Platforms

Upstream builds its CLI for `x86_64-linux` and `aarch64-darwin` controllers only (the Android `aapt2` it needs is not packaged for `aarch64-linux`). On other systems the package fails to evaluate with that message. The phone's own architecture does not matter.

## Files

| File | Contents |
| --- | --- |
| `default.nix` | Package: the pinned upstream CLI (argument `upstream`), upstream's adb (argument `adb`) and the script. |
| `android-rebuild.sh` | The policy. |

## Test

`checks/nix-android` runs the wrapper against a stub upstream, a stub `nix` and a fake phone (`adb`), and checks every rule above, including the typed confirmation in a pseudo-terminal and the file copies. It also checks that the real upstream CLI refuses device commands without a serial.

```sh
nix build .#checks.x86_64-linux.nix-android
```
