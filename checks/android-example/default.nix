{
  inputs,
  lib,
  pkgs,
  ...
}: let
  phone = inputs.self.androidConfigurations.example-pixel-6-pro;
  inherit (phone) config;
  inherit (config.apps.prebuilt) FDroid;
in
  assert !(inputs.self.nixosConfigurations ? example-pixel-6-pro);
  assert config.device == "raven" && config.flavor == "grapheneos" && config.variant == "user";
  assert config.grapheneos.channel == "stable" && !config.grapheneos.officialBuild;
  assert config.fmf.suites.mobile.enable && FDroid.enable && FDroid.apk != null;
  assert FDroid.certificate == "PRESIGNED" && !FDroid.privileged && FDroid.privappPermissions == [];
  assert !config.apps.fdroid.enable && !config.apps.updater.enable;
  assert lib.all lib.isDerivation [
    phone.unsignedTargetFiles
    phone.img
    phone.factoryImg
    phone.bootImg
    phone.ota
    phone.releaseScript
  ];
    pkgs.runCommand "android-example-evaluation" {} "touch $out"
