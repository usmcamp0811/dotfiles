{
  pkgs,
  lib,
  inputs,
  # The pinned upstream CLI. checks/nix-android replaces it with a stub to test the policy.
  upstream ? inputs.nix-android.packages.${pkgs.stdenv.hostPlatform.system}.android-rebuild
    or (throw "android-rebuild: nix-android supports x86_64-linux and aarch64-darwin controllers only, not ${pkgs.stdenv.hostPlatform.system}"),
  ...
}:
# android-rebuild: the nix-android CLI (docs/NIX-ANDROID.md) with FMF's safety policy. See README.md.
pkgs.writeShellApplication {
  name = "android-rebuild";
  runtimeInputs = [pkgs.coreutils];
  text =
    ''
      UPSTREAM=${lib.getExe' upstream "android-rebuild"}
    ''
    + builtins.readFile ./android-rebuild.sh;
  meta = {
    description = "Plan and apply nix-android phone configurations over adb, with explicit device selection and confirmation";
    license = lib.licenses.mit;
    platforms = ["x86_64-linux" "aarch64-darwin"];
    mainProgram = "android-rebuild";
  };
}
