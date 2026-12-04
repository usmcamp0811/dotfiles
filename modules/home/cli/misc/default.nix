{ options
, config
, lib
, pkgs
, ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.cli.misc;
in
{
  options.fmf.cli.misc = with types; {
    enable = mkBoolOpt false "Whether or not to misc cli programs.";
  };

  config = mkIf cfg.enable {
    fmf.cli.aliases = {
      ls = "${pkgs.lsd}/bin/lsd --group-dirs first $@";
      la = "${pkgs.lsd}/bin/lsd -laF --group-dirs first $@";
      lt = "${pkgs.lsd}/bin/lsd --tree --depth 3 $@";
      cat = "${pkgs.bat}/bin/bat $@";
      pcat = "${pkgs.bat}/bin/bat -p $@";
      # A plain alias (no $@): with $ in it, convertAlias emits a `grep() {}` function, which zsh fails to
      # parse ("defining function based on alias") once anything else has aliased grep first.
      grep = "${pkgs.gnugrep}/bin/grep --color=auto";

    } // optionalAttrs config.fmf.archetypes.desktop.enable {
      zathura = "${pkgs.devour}/bin/devour ${pkgs.zathura}/bin/zathura $@";
    };
    home.packages = with pkgs; [
      nurl
      ripgrep-all
      ripgrep
      fzf
      killall
      unzip
      file
      jq
      clac
      wget
      ripgrep
      bat
      lsd
      rsync
      tldr
      gcc
      zig
      btop
      deno
      devour
      neovim
    ];
  };
}
