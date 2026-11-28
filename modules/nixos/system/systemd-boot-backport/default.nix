# Backport of systemd-boot boot counting (automatic rollback after failed boots) from nixpkgs
# 26.11 to our 26.05 pin. Enable it per host with the upstream options:
#
#   boot.loader.systemd-boot.bootCounting.enable = true;
#   boot.loader.systemd-boot.bootCounting.tries = 3;   # default
#
# A new generation's boot entry gets N tries. Each boot that doesn't reach boot-complete.target
# uses one; when they run out, systemd-boot falls back to the previous generation.
# systemd-bless-boot marks the entry good once boot completes.
#
# systemd-boot.nix and systemd-boot-builder.py are nixpkgs' files from our 26.05 pin with
# https://github.com/NixOS/nixpkgs/pull/447173 applied (only those two files; release notes and
# tests dropped). The restartIfChanged below is https://github.com/NixOS/nixpkgs/pull/561855.
#
# Not a tack patch on nixpkgs: a patched nixpkgs tree would have to be in the store of every
# machine that evaluates the config (CF, the farm, each host) before it could evaluate.
#
# REMOVE THIS MODULE when nixpkgs moves to 26.11 (it already has both changes); the options are
# upstream's, so host configs don't change.
{
  lib,
  config,
  ...
}: {
  disabledModules = ["system/boot/loader/systemd-boot/systemd-boot.nix"];
  imports = [./systemd-boot.nix];

  # PR 561855: `systemd-bless-boot good` fails once the current boot has been blessed, so a
  # switch must not restart it.
  config.systemd.services.systemd-bless-boot = lib.mkIf config.systemd.package.withBootloader {
    restartIfChanged = false;
  };
}
