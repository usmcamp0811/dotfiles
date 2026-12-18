{
  pkgs,
  lib,
  ...
}:
# phone-install: install NixOS on an Android-bootloader phone over USB from an install bundle.
#
#   phone-install <bundle> [--check]
#
# See README.md. Downstream flakes wrap it with their host's bundle.
pkgs.writeShellApplication {
  name = "phone-install";
  # sudo is not here: the command uses the system's setuid sudo for cryptsetup and mount.
  runtimeInputs = with pkgs; [android-tools cryptsetup util-linux coreutils gnused gawk gnugrep jq openssl];
  text = builtins.readFile ./phone-install.sh;
  meta = with lib; {
    description = "Install NixOS on an Android-bootloader phone over USB (fastboot/adb) from an install bundle";
    license = licenses.mit;
    platforms = platforms.linux;
    mainProgram = "phone-install";
  };
}
