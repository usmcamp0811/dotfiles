{
  pkgs,
  lib,
  ...
}:
pkgs.writeShellApplication {
  name = "borg-status";
  runtimeInputs = with pkgs; [coreutils openssh];
  text = builtins.replaceStrings ["@COLLECT@"] ["${./collect.sh}"] (builtins.readFile ./borg-status.sh);
  meta = with lib; {
    description = "Show the state of every NixOS borgbackup job on a list of hosts in one table";
    license = licenses.mit;
    platforms = platforms.linux;
    mainProgram = "borg-status";
  };
}
