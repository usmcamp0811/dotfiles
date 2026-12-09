---
name: fmf-add-user
description: Add a second or additional user to an fmf host by adding homes/<arch>/<user>@<host>/, plus the system-side users.users settings (UID, shell, groups, SSH keys, password file). Use when asked to add a user, account, or admin to a machine.
---

# Add a user to a host

Source of truth: [More than one user on a host](../../../docs/MULTI-USER-HOSTS.md). Template with this layout: `templates/example-downstream-flake`.

## Steps

1. Create `homes/<arch>/<user>@<host>/default.nix`. `<arch>` and `<host>` must match the system directory exactly. Snowfall then creates `users.users.<user>` (in `wheel` by default), the Home Manager config, and adds the user to `nix.settings.allowed-users`. No option or fork is needed.
2. Home Manager cannot set NixOS options, and system-side `fmf.user` describes only the main user. Put the new user's `uid`, `shell`, `extraGroups` and `openssh.authorizedKeys.keys` in the host's `default.nix` under `users.users.<user>`, as in [What you still set on the system](../../../docs/MULTI-USER-HOSTS.md#what-you-still-set-on-the-system). Set `fmf.user.uid` in the home to the same UID if a home module reads it.
3. Not an administrator: `snowfallorg.users.<user>.admin = false;`.
4. Check the [catches](../../../docs/MULTI-USER-HOSTS.md#things-that-catch-people-out):
   - The user has **no password**. On an ephemeral-root host use `hashedPasswordFile` or SSH keys; never put a password hash or secret in Git.
   - Set `uid` explicitly unless `/var/lib/nixos` persists.
   - Crystal Forge STIG presets replace `allowed-users` with `root` and `@wheel`; a non-wheel user's Home Manager activation then fails. Keep `wheel` or turn the presets off.

## Verify

```bash
git add "homes/<arch>/<user>@<host>"
nix eval --json .#nixosConfigurations.<host>.config.home-manager.users --apply builtins.attrNames
nix eval --json .#nixosConfigurations.<host>.config.users.users.<user> \
  --apply 'u: {inherit (u) uid extraGroups home; shell = toString u.shell;}'
nix eval --json .#nixosConfigurations.<host>.config.nix.settings.allowed-users
```

An untracked home folder is silently ignored. After the operator switches, `systemctl status home-manager-<user>` should be `active (exited)`.
