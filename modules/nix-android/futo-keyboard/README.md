---
type: nix-android Module
title: FUTO Keyboard (fmf.apps.futo-keyboard)
description: Install FUTO Keyboard from FUTO's F-Droid repository on a nix-android phone, optionally select it as the default input method and turn off its voice input.
resource: ./default.nix
tags: [android, nix-android, keyboard]
---

# FUTO Keyboard

This module is for nix-android device configurations (`systems/android/<name>/nix-android.nix`). It is not a NixOS module. See [Manage apps and settings on an Android phone](../../../docs/NIX-ANDROID.md).

```nix
{
  fmf.apps.futo-keyboard = {
    enable = true;
    defaultInputMethod = true; # enable it and select it as the default keyboard
    voiceInput = false; # revoke the microphone permission
  };
}
```

| Option | Default | Effect on the phone |
| --- | --- | --- |
| `enable` | `false` | Installs `org.futo.inputmethod.latin` from `apps.fdroid.repos.futo` (`https://app.futo.org/fdroid/repo`). |
| `defaultInputMethod` | `false` | Adds `org.futo.inputmethod.latin/.LatinIME` to `android.inputMethod.enabled` and sets it as `android.inputMethod.default`. Other keyboards stay enabled. |
| `voiceInput` | `null` | `false` revokes `android.permission.RECORD_AUDIO` from the keyboard, so its voice input cannot use the microphone. `true` grants it. `null` leaves it to the user. |

## Source and signature

FUTO publishes the repository fingerprint `39D47869...ECDFA6D6D` on the [repository index page](https://app.futo.org/fdroid/repo/index.html). The APKs in this repository and the GitHub releases (`futo-org/android-keyboard`) are signed by FUTO with the same key, SHA-256 `743FAD58...6374F995` ([FUTO Keyboard documentation](https://docs.keyboard.futo.org/)). The Google Play build is a different package (`org.futo.inputmethod.latin.playstore`), so the Play and repository builds cannot replace each other.

The module names the repository `futo`. To install another app that FUTO publishes in the same repository, such as Immich, add its package to the same entry. The URL and fingerprint come from this module:

```nix
apps.fdroid.repos.futo.packages = ["app.alextran.immich"];
```

## Limits

- Do not disable the phone's stock keyboard. A password lock screen needs a working input method if FUTO Keyboard fails or is uninstalled.
- `voiceInput = false` controls only this keyboard's microphone access. It does not change other voice input methods that the operating system ships.
- `android.inputMethod` cannot be combined with the raw `default_input_method` or `enabled_input_methods` secure settings. Evaluation fails if both are set.
