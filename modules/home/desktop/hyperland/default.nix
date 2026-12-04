{ options, config, lib, pkgs, ... }:
with lib;
with lib.fmf;
let
  cfg = config.fmf.desktop.hyprland;
  toLua = lib.generators.toLua { };
in
{
  # Hyprland >= 0.57 (nixpkgs 26.11) only reads Lua configs (~/.config/hypr/hyprland.lua); the old hyprlang
  # syntax is gone. Everything here goes through home-manager's Lua renderer: every attribute of
  # `wayland.windowManager.hyprland.settings` becomes an `hl.<name>(...)` call (lists give one call each,
  # `{ _args = [ ... ]; }` gives a multi-argument call, `lib.generators.mkLuaInline` passes raw Lua).
  options.fmf.desktop.hyprland = with types; {
    enable = mkBoolOpt false "Whether or not to turn on hyperland config.";
    startup = mkOpt (listOf str) [ ]
      "Shell commands run once when Hyprland starts (hl.exec_cmd inside the hyprland.start hook).";
    appendConfig = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = ''
        Extra Lua appended to the bottom of `~/.config/hypr/hyprland.lua` (Hyprland >= 0.57 syntax, `hl.*`).
      '';
    };
    prependConfig = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = ''
        Extra Lua placed before the other extra config in `~/.config/hypr/hyprland.lua` (Hyprland >= 0.57 syntax).
      '';
    };
  };

  imports = [ ./apps.nix ./binds.nix ./variables.nix ./windowrules.nix ];

  config = mkIf cfg.enable {
    # Hyprland writes a stock hyprland.lua itself when it finds none (as it did on the first 26.11 login);
    # take that path over instead of failing activation on the existing file.
    xdg.configFile."hypr/hyprland.lua".force = true;

    fmf.desktop.hyprland.startup = mkBefore [
      ''${getExe pkgs.libnotify} --icon ~/.face -u normal "Hello $(whoami)"''
    ];

    wayland.windowManager.hyprland = {
      enable = true;
      configType = "lua";
      package = pkgs.hyprland;

      settings.env = [
        {
          _args = [
            "XDG_DATA_DIRS"
            (lib.generators.mkLuaInline ''${toLua "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}"} .. ":" .. (os.getenv("XDG_DATA_DIRS") or "")'')
          ];
        }
        { _args = [ "HYPRLAND_TRACE" "1" ]; }
      ];

      extraConfig = ''
        ${cfg.prependConfig}
        hl.on("hyprland.start", function()
        ${concatMapStrings (cmd: "  hl.exec_cmd(${toLua cmd})\n") cfg.startup}end)
        ${cfg.appendConfig}
      '';

      systemd = { enable = true; };
      xwayland.enable = true;
    };
  };
}
