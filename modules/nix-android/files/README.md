---
type: nix-android Module
title: Files on the phone (fmf.files)
description: Copy files from the flake (wallpapers, ringtones, documents) to a nix-android phone's shared storage when android-rebuild switch runs.
resource: ./default.nix
tags: [android, nix-android, adb]
---

# Files on the phone

This module is for nix-android device configurations (`systems/android/<name>/nix-android.nix`), not NixOS. nix-android itself has no option for files; FMF's [`android-rebuild`](../../../packages/scripts/android-rebuild/README.md) reads this list.

```nix
{
  fmf.files = [
    {
      source = ./wallpapers/home.jpg; # a file in the flake, beside nix-android.nix
      target = "/sdcard/Pictures/Wallpapers/home.jpg";
    }
  ];
}
```

| Command | What happens to the files |
| --- | --- |
| `android-rebuild plan` | Lists each file that is missing on the phone or differs from `source` (SHA-256), as `copy <name> -> <target>`. Nothing is written. |
| `android-rebuild switch` / `bootstrap` | Shows the same list before the confirmation. After you type `yes`, creates the target directory and copies those files with `adb push`, then nix-android applies the rest of the plan. |

- `target` must be under `/sdcard/` (the phone's shared storage), using letters, digits, `.`, `_`, `-` and `/`; no path segment may start with `.`. Evaluation fails for any other path.
- Nothing is ever deleted. Removing an entry leaves the file on the phone; delete it there, or with `adb -s <SERIAL> shell rm <target>`.
- A file changed on the phone is overwritten at the next `switch`, because it no longer matches `source`.
- `status` (drift) does not check files; `plan` does.
- `source` is copied into the Nix store. Do not list files that contain secrets.
- Android cannot be told over adb to use a copied file as the wallpaper or ringtone; choose it on the phone once.
