{
  lib,
  inputs,
  ...
}: rec {
  # nix-android: declare apps and settings on a phone that already runs Android, and converge it
  # over adb (docs/NIX-ANDROID.md). Robotnix, which builds Android itself, is in lib/android.
  nixAndroidModules = {
    files = ../../modules/nix-android/files;
    futo-keyboard = ../../modules/nix-android/futo-keyboard;
  };

  # Finds systems/android/<name>/nix-android.nix and returns one nix-android device per directory,
  # for the flake output `androidConfigurations`. Each device's app lock is the apps.lock.json beside
  # it. `system` is the controller that runs adb (gray, sledge: x86_64-linux), not the phone.
  #
  # Each device is upstream's mkDevice result plus `fmfFiles`: a JSON file listing the device's
  # fmf.files with every `source` as a store path. FMF's android-rebuild builds it, which puts the
  # files into the local store (a path inside a flake source is not always on disk).
  mkNixAndroidConfigurations = {
    src,
    modules ? [],
    system ? "x86_64-linux",
  }: let
    dir = src + "/systems/android";
    entries =
      if builtins.pathExists dir
      then builtins.readDir dir
      else {};
    devices = lib.filterAttrs (name: kind:
      kind == "directory" && builtins.pathExists (dir + "/${name}/nix-android.nix"))
    entries;
    pkgs = inputs.nix-android.inputs.nixpkgs.legacyPackages.${system};
  in
    builtins.mapAttrs (name: _: let
      device = inputs.nix-android.lib.mkDevice {
        inherit system;
        modules =
          builtins.attrValues nixAndroidModules
          ++ modules
          ++ [
            # The generation history (~/.local/state/nix-android/<device.name>) follows the output name.
            {device.name = lib.mkDefault name;}
            (dir + "/${name}/nix-android.nix")
          ];
        lockFile = let
          lock = dir + "/${name}/apps.lock.json";
        in
          if builtins.pathExists lock
          then lock
          else
            throw ''
              nix-android: systems/android/${name}/apps.lock.json is missing. Create an empty lock, add it to Git, then run `android-rebuild update`:
                printf '%s\n' '{"abi":"arm64-v8a","lockedAt":0,"packages":{}}' > systems/android/${name}/apps.lock.json'';
      };
    in
      device
      // {
        fmfFiles = pkgs.writeText "${name}-fmf-files.json" (builtins.toJSON (map (file: {
            source = "${file.source}";
            inherit (file) target;
          })
          device.config.fmf.files));
      })
    devices;
}
