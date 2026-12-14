{
  # Pixel 6 Pro. Public test keys; not for daily use.
  device = "raven";
  flavor = "grapheneos";
  stateVersion = "3";
  grapheneos = {
    channel = "stable";
    officialBuild = false;
  };
  apps.updater.enable = false;

  fmf.archetypes.phone.enable = true;
}
