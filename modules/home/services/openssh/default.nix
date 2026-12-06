{ options, config, lib, host ? "", inputs ? { }, ... }:
with lib;
with lib.fmf;
let
  cfg = config.fmf.services.openssh;

  user = config.users.users.${config.fmf.user.name};
  user-id = builtins.toString user.uid;

  name = host; # Use the provided hostname or default if not specified.

  default-key =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAclfREva2i4LsnBQPY3ZSsZzeuS5DGn11u0abBR8cFv mcamp@butler";

  # Post-quantum user key; same key as pq-key in modules/nixos/services/networking/openssh.
  pq-key =
    "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAN/hXhKB58dye8nvfU3UEBj+lAEocnSQR4OBHeeBmDW96Vcj0bpOrm/kN5RpAj0yV8G6tn9dLPFGBs8doTUZhwVCrWYNhYwRaIQ7h/QkQUZc3/OKbHNWtHr0Q+/4esg4uTZZYOCQN80OIB9HQrALJEFWRfNCiEQK+pJqScvYSuIyi71JAJIrXpJ+ErjrUg84B110cfDERxAVRlsV6DFBSsb4T2IMVyyykg7DfOacTCSQNz1BtBHOXivBDID/MrafbwJxRbYuGO0xGmuu5hi1mj0HrVD50bTjS2sX2+u4HBhDceXDsgifat5fgdUuwTSeDQUJXL7lWz/4UEmYT3dt5B7ke4t9olwHCV2ay45V5xlO3azAU6X4QA0bOs4pTu5mwMLFpeUMS5ZQR4qQPtwcPwC+qCh/6maYun7j1dgYbfWlZCSv/XMu2beKrbRTTjmY1262DGvfJ4BZ+A/P7Cs94RVXBulJwPlglZXEYWX5Ke3YU5UMlvUByfrx8gRA2Q4FyOxOxdrRFqLhFOVSgM+3KJh0NXqBEH3FcmTUowb0gKmQO+m5iGIyx1IEbn5NosoBvBu3Allq0+v1DC9U7LL1hYoRitVZHL3tPAJC0+p7N2CEeeUTDcZ2K2S4g9BgEKn90n70ZwxgilZ4NC7MnG4WwS8A5mtqCwh1sFsIZJAHqPx53xY/bw46LXk//1avSRjgjUITWPJ4o20urPPmPYkfFH6qPdSaWjaGQ66EQrLQH1mC+ghvNjeQSe30xox1XuhJdKY1tXn+y5b+gmVAnelbVUphS1FJUVBuBbkg9EsxzQKLmGVULEqThLzq2nBdX7icZhG5EueLYCvLNxMYiF6/O7s5kFQw7Z/GNvXiQHW1cIGNDUaCO4AZrEc8iaRfTDihmcx/vp/eSXK3sB2ukEXqMbM0HzQnFy6PxZOtizBJwgDBpd/3Z/lfOtJEhUpec7SaGArPU87psmjqlpkujxeP5sycHDdsFrzXx/9efzONhr8IousGNgmOiurzT3WxIZMre1AcMckw7EENk2FOe9FUFxEtmqk6aRJOEoF+CLUxWIh5g7LfuYSETSMWYeX1B5Q2ixqzpYonyrEQ4AEAxGCmBWyhnqVhj1fPxe5kYWAoDsgWVPFvrmtssOnUo6FNq0S/SvC9El3FxMkQQ0/JIL4C6Ee19baRlXdqxN6DKqudL80ac79LDbwJUBNm93ADMEuCgTD3mO6xFZd73HpbSurRgfY68OpkkonoarrrYuzfQR6vlQrlkfIoiQaFvk6qZ2vvOm1edvWDmNjv6JyQFEIo2dwBItS52KisuQ2lAT7K+d9xpIo9PoO/VkdETgMeIVUll3ysRZG7ihIhRx/Qg99ruMNVVbiY/XxtSLXPruirgsSgA6xt+3KPhiFACeB68yGFBzozYGkYtmrQwh+jFtd41QFqeGqAZJhp+rLCSuZdZUX+pMKDlN5lH48eaEi3aj8/T6WeGlLEqpH6L9KVdJ+5sQolPXUoe5B9hb/CYrLF139BX+wkb44z4x5WmYRrcr4mne5xOk8GgOxNoUVjcDwHVZw/uC0y8obtDT3vwi4erRG1DfgQd/iKNpyGq7VVKUZvfSDTE1pfF7KfQMAxUM8mrI6rP6Kk2UXjYI0L93rtc13bszgHu61zzJKMTHlGYQMQkfrYZkW7WhysdUfs+FdhfXy/O+PqF46ac3XTCE+27cA+M4VhPuMrHVRrw1bt8sm66u7/+eLC2QyDvSo1xf/zVoJuFJeyXg8JEfsu9IvbjdEDyChmyKlMBS9flaZfHZ0MR mcamp@aicampground.com";

  other-hosts = lib.filterAttrs
    (key: host: key != name && (host.config.fmf.user.name or null) != null)
    ((inputs.self.nixosConfigurations or { })
      // (inputs.self.darwinConfigurations or { }));

  other-hosts-config = lib.concatMapStringsSep "\n" (name:
    let
      remote = other-hosts.${name};
      remote-user-name = remote.config.fmf.user.name;
      remote-user-id =
        builtins.toString remote.config.users.users.${remote-user-name}.uid;

      # forward-gpg = optionalString
      #   (config.programs.gnupg.agent.enable
      #     && remote.config.programs.gnupg.agent.enable) ''
      #   RemoteForward /run/user/${remote-user-id}/gnupg/S.gpg-agent /run/user/${user-id}/gnupg/S.gpg-agent.extra
      #   RemoteForward /run/user/${remote-user-id}/gnupg/S.gpg-agent.ssh /run/user/${user-id}/gnupg/S.gpg-agent.ssh
      # '';
    in ''
      Host ${name}
        User ${remote-user-name}
        ForwardAgent yes
        Port ${builtins.toString cfg.port}
    '') (builtins.attrNames other-hosts);
in {
  options.fmf.services.openssh = with types; {
    enable = mkEnableOption "OpenSSH support";
    authorizedKeys = mkOption {
      type = listOf str;
      default = [ default-key pq-key ];
      description = "The public keys to apply.";
    };
    port = mkOption {
      type = port;
      default = 2222;
      description = "The port to listen on (in addition to 22).";
    };
    manage-other-hosts = mkOption {
      type = bool;
      default = true;
      description = "Whether to add other host configurations to SSH config.";
    };
    extraConfigs = mkOption {
      type = lines;
      default = "";
      description = "Additional SSH configurations.";
    };
  };

  config = mkIf cfg.enable {
    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;
      settings."*" = { HostKeyAlgorithms = "+ssh-rsa"; };
      extraConfig = ''
        ${optionalString cfg.manage-other-hosts other-hosts-config}
        ${cfg.extraConfigs}
      '';
    };

    home.activation.authorizedKeys =
      inputs.home-manager.lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        mkdir -p "${config.home.homeDirectory}/.ssh"
        echo "${
          concatStringsSep "\n" cfg.authorizedKeys
        }" > "${config.home.homeDirectory}/.ssh/authorized_keys"
        chmod 600 "${config.home.homeDirectory}/.ssh/authorized_keys"
      '';

    programs.zsh.shellAliases = builtins.listToAttrs (map (system: {
      name = "ssh-${system}";
      value = "ssh ${system} -t tmux a";
    }) (builtins.attrNames other-hosts));
  };
}
