{
  lib,
  inputs,
  ...
}: rec {
  androidModules = {
    apps = ../../modules/android/apps;
    fdroid = ../../modules/android/fdroid;
    "suites/mobile" = ../../modules/android/suites/mobile;
    "archetypes/phone" = ../../modules/android/archetypes/phone;
  };

  mkAndroidConfigurations = {
    src,
    modules ? [],
  }: let
    dir = src + "/android";
    entries =
      if builtins.pathExists dir
      then builtins.readDir dir
      else {};
    devices = lib.filterAttrs (name: kind:
      kind == "directory" && builtins.pathExists (dir + "/${name}/default.nix"))
    entries;
  in
    builtins.mapAttrs (name: _: let
      evaluated = inputs.robotnix.lib.robotnixSystem {
        imports = builtins.attrValues androidModules ++ modules ++ [(dir + "/${name}/default.nix")];
      };
    in {
      inherit (evaluated) config options img factoryImg bootImg ota releaseScript;
      # Robotnix's unsignedTargetFiles alias is undefined at this pin.
      # build.android is the actual derivation that packages target files and otatools.
      unsignedTargetFiles = evaluated.config.build.android;
    })
    devices;
}
