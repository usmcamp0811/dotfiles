{
  lib,
  inputs,
  ...
}: rec {
  # Robotnix: build Android OS images (docs/ANDROID.md). For managing apps and settings on a phone
  # that already runs Android, see lib/nix-android (docs/NIX-ANDROID.md).
  robotnixModules = {
    apps = ../../modules/android/apps;
    fdroid = ../../modules/android/fdroid;
    "suites/mobile" = ../../modules/android/suites/mobile;
    "archetypes/phone" = ../../modules/android/archetypes/phone;
  };

  mkRobotnixConfigurations = {
    src,
    modules ? [],
  }: let
    # Snowfall finds systems/<target>/<name>/default.nix and would treat an
    # Android device there as NixOS. Only Robotnix reads these entry points.
    dir = src + "/systems/android";
    entries =
      if builtins.pathExists dir
      then builtins.readDir dir
      else {};
    devices = lib.filterAttrs (name: kind:
      kind == "directory" && builtins.pathExists (dir + "/${name}/robotnix.nix"))
    entries;
  in
    builtins.mapAttrs (name: _: let
      evaluated = inputs.robotnix.lib.robotnixSystem {
        imports = builtins.attrValues robotnixModules ++ modules ++ [(dir + "/${name}/robotnix.nix")];
      };
    in {
      inherit (evaluated) config options img factoryImg bootImg ota releaseScript;
      # Robotnix's unsignedTargetFiles alias is undefined at this pin.
      # build.android is the actual derivation that packages target files and otatools.
      unsignedTargetFiles = evaluated.config.build.android;
    })
    devices;
}
