{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.desktop.ratspace;
  toml = pkgs.formats.toml {};
in {
  options.fmf.desktop.ratspace = with types; {
    enable = mkBoolOpt false "Whether or not to configure Ratspace with key bindings close to fmf.desktop.hyprland.";
    settings = mkOpt toml.type {} ''
      Settings for `~/.config/ratspace/ratspace.toml`, merged with this module's. Ratspace uses its built-in
      default for every setting that is not in the file, but a list (such as a mode's `keys`) replaces the
      built-in list. See https://ratspace.io/docs/configuration.html.
    '';
  };

  imports = [./binds.nix ./waybar.nix];

  config = mkIf cfg.enable {
    # The same input behavior as fmf.desktop.hyprland (hyperland/variables.nix).
    fmf.desktop.ratspace.settings = {
      keyboard = {
        layout = mkDefault "us";
        options = mkDefault "caps:swapescape";
      };
      pointer.hover_focus = mkDefault true;
    };

    xdg.configFile."ratspace/ratspace.toml".source = toml.generate "ratspace.toml" cfg.settings;
  };
}
