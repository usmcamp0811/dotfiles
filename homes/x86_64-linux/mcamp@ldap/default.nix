{ inputs, lib, pkgs, config, osConfig ? { }, format ? "unknown", ... }:
with lib;
with lib.fmf; {
  fmf = {
    user = {
      enable = true;
      name = "mcamp";
      fullName = "Matt Camp";
      email = "matt@aicampground.com";
    };
    desktop = {
      addons = {
        waynergy = enabled;
        rofi = enabled;
        swaynotificationcenter = enabled;
        networkmanagerapplet = enabled;
        swayidle = enabled;
        swaylock = enabled;
        input-leap = enabled;
        qt = enabled;
        kitty = enabled;
        waybar = {
          enable = true;
          display = "HDMI-A-3";
        };
        hyprpaper = {
          enable = true;
          monitors = [
            {
              name = "HDMI-A-3";
              wallpaper =
                "${pkgs.fmf.wallpapers}/share/wallpapers/hsv-saturnV.jpg";
            }
            {
              name = "HDMI-A-2";
              wallpaper =
                "${pkgs.fmf.wallpapers}/share/wallpapers/hsv-saturnV.jpg";
            }
            {
              name = "HDMI-A-1";
              wallpaper =
                "${pkgs.fmf.wallpapers}/share/wallpapers/hsv-saturnV.jpg";
            }
            {
              name = "eDP-1";
              wallpaper =
                "${pkgs.fmf.wallpapers}/share/wallpapers/hsv-saturnV.jpg";
            }
          ];

          wallpapers = [
            "${pkgs.fmf.wallpapers}/share/wallpapers/hsv-saturnV.jpg"
          ];
        };
        gbar = enabled;
        wofi = enabled;
      };
      wallpapers = enabled;
      qtile = {
        enable = true;
        wallpaper = "hsv-saturnV.jpg";
      };
      hyprland = {
        enable = true;
        startup = [
          "${getExe pkgs.networkmanagerapplet}"
          "${getExe pkgs.firefox}"
          "${getExe pkgs.mattermost}"
          "${getExe pkgs._1password-gui} --silent"
        ];
      };
    };

    cli = {
      zsh = enabled;
      bash = enabled;
      env = enabled;
      home-manager = enabled;
      k9s = enabled;
      broot = enabled;
      yazi = enabled;
      neovim = enabled;
      misc = enabled;
    };
    services = {
      openssh = {
        enable = true;
        authorizedKeys = [
          "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCz1jfoM5vFTtLxbHhhFQbKbMxy589qWE3vnWAYJJ9vUSh8k2uqLrwT/5z9dd5/+cvCsz3EcRJR7zlE1hGkyYfGgkEUhEvC2g5uVHtNlEAyAycHqJ/EmjdUdKITSnF92GEA4EpyOZWjlxPnOVsaqNqw0E3hekDJN6e88jjR3wszOf4bVmpDfg64tM6GHfArI7fbkiR4NhgZm5u90yVr+7orrUKQddkmqVxEovqU0iJmXRRwTRLKYWN5B1kqEGsy2z82DLO6GHCvLEb0kXt7SX00Y+1yIoToMpJLRCaHcdcGsNszdO/X8GYHK0IFN43+1M47FF0Dd0nBx7T98tgute7cg7yl5JM0ocJRUILbPXXan6iY6YMz7aJrsspvcXzh8WiY1zJkVWuWCdbYM9DtlXrT5AbWx3h/RZntxadd/mGKKgsS5x8N/aBLLgwZExjumBzNo9XoCpJ+C2/TjEFLpk/6vS+jM1klla/okiyr7OZ9DdRddjgFA8yNcWfsO8blE/c= mcamp@ATA-NUC"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINLbrIDbLSEpfOc4onBP8y6aKCNEN5rEe0J3h7klfKzG mcamp@butler"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAclfREva2i4LsnBQPY3ZSsZzeuS5DGn11u0abBR8cFv mcamp@butler"
          "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAN/hXhKB58dye8nvfU3UEBj+lAEocnSQR4OBHeeBmDW96Vcj0bpOrm/kN5RpAj0yV8G6tn9dLPFGBs8doTUZhwVCrWYNhYwRaIQ7h/QkQUZc3/OKbHNWtHr0Q+/4esg4uTZZYOCQN80OIB9HQrALJEFWRfNCiEQK+pJqScvYSuIyi71JAJIrXpJ+ErjrUg84B110cfDERxAVRlsV6DFBSsb4T2IMVyyykg7DfOacTCSQNz1BtBHOXivBDID/MrafbwJxRbYuGO0xGmuu5hi1mj0HrVD50bTjS2sX2+u4HBhDceXDsgifat5fgdUuwTSeDQUJXL7lWz/4UEmYT3dt5B7ke4t9olwHCV2ay45V5xlO3azAU6X4QA0bOs4pTu5mwMLFpeUMS5ZQR4qQPtwcPwC+qCh/6maYun7j1dgYbfWlZCSv/XMu2beKrbRTTjmY1262DGvfJ4BZ+A/P7Cs94RVXBulJwPlglZXEYWX5Ke3YU5UMlvUByfrx8gRA2Q4FyOxOxdrRFqLhFOVSgM+3KJh0NXqBEH3FcmTUowb0gKmQO+m5iGIyx1IEbn5NosoBvBu3Allq0+v1DC9U7LL1hYoRitVZHL3tPAJC0+p7N2CEeeUTDcZ2K2S4g9BgEKn90n70ZwxgilZ4NC7MnG4WwS8A5mtqCwh1sFsIZJAHqPx53xY/bw46LXk//1avSRjgjUITWPJ4o20urPPmPYkfFH6qPdSaWjaGQ66EQrLQH1mC+ghvNjeQSe30xox1XuhJdKY1tXn+y5b+gmVAnelbVUphS1FJUVBuBbkg9EsxzQKLmGVULEqThLzq2nBdX7icZhG5EueLYCvLNxMYiF6/O7s5kFQw7Z/GNvXiQHW1cIGNDUaCO4AZrEc8iaRfTDihmcx/vp/eSXK3sB2ukEXqMbM0HzQnFy6PxZOtizBJwgDBpd/3Z/lfOtJEhUpec7SaGArPU87psmjqlpkujxeP5sycHDdsFrzXx/9efzONhr8IousGNgmOiurzT3WxIZMre1AcMckw7EENk2FOe9FUFxEtmqk6aRJOEoF+CLUxWIh5g7LfuYSETSMWYeX1B5Q2ixqzpYonyrEQ4AEAxGCmBWyhnqVhj1fPxe5kYWAoDsgWVPFvrmtssOnUo6FNq0S/SvC9El3FxMkQQ0/JIL4C6Ee19baRlXdqxN6DKqudL80ac79LDbwJUBNm93ADMEuCgTD3mO6xFZd73HpbSurRgfY68OpkkonoarrrYuzfQR6vlQrlkfIoiQaFvk6qZ2vvOm1edvWDmNjv6JyQFEIo2dwBItS52KisuQ2lAT7K+d9xpIo9PoO/VkdETgMeIVUll3ysRZG7ihIhRx/Qg99ruMNVVbiY/XxtSLXPruirgsSgA6xt+3KPhiFACeB68yGFBzozYGkYtmrQwh+jFtd41QFqeGqAZJhp+rLCSuZdZUX+pMKDlN5lH48eaEi3aj8/T6WeGlLEqpH6L9KVdJ+5sQolPXUoe5B9hb/CYrLF139BX+wkb44z4x5WmYRrcr4mne5xOk8GgOxNoUVjcDwHVZw/uC0y8obtDT3vwi4erRG1DfgQd/iKNpyGq7VVKUZvfSDTE1pfF7KfQMAxUM8mrI6rP6Kk2UXjYI0L93rtc13bszgHu61zzJKMTHlGYQMQkfrYZkW7WhysdUfs+FdhfXy/O+PqF46ac3XTCE+27cA+M4VhPuMrHVRrw1bt8sm66u7/+eLC2QyDvSo1xf/zVoJuFJeyXg8JEfsu9IvbjdEDyChmyKlMBS9flaZfHZ0MR mcamp@aicampground.com"
        ];

        extraConfigs = ''
          Host github.com-usmcamp0811
            HostName github.com
            User git
            IdentityFile ~/.ssh/id_ed25519
            IdentitiesOnly yes

          Host github.com-mcamp-ata
            HostName github.com
            User git
            IdentityFile ~/.ssh/id_rsa.ata
            IdentitiesOnly yes
        '';
      };
      syncthing = enabled;
    };

    apps = {
      barrier = enabled;
      firefox = enabled;
      brave = enabled;
      libreoffice = enabled;
      alacritty = enabled;
      mpv = enabled;
      zoom = enabled;
      qutebrowser = enabled;
      ckb-next = enabled;
      mattermost-desktop = enabled;
      slack = enabled;
    };
    tools = {
      git = enabled;
      vault = enabled;
      direnv = enabled;
      virtmanager = enabled; # don't forget to add to libvirtd group
      julia = enabled;
      # jupyter = enabled;
      # python = enabled;
      emoji-picker = enabled;
      # dvc = enabled;
    };
  };

  home.stateVersion = "23.05";
}
