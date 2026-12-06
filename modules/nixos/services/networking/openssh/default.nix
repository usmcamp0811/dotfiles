{ options, config, lib, host ? "", format ? "", inputs ? { }, ... }:
with lib;
with lib.fmf;
let
  cfg = config.fmf.services.networking.openssh;

  user = config.users.users.${config.fmf.user.name};
  user-id = builtins.toString user.uid;

  # @TODO(jakehamilton): This is a hold-over from an earlier Snowfall Lib version which used
  # the specialArg `name` to provide the host name.
  name = host;

  default-key =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAclfREva2i4LsnBQPY3ZSsZzeuS5DGn11u0abBR8cFv mcamp@butler";

  # Post-quantum (ML-DSA-44 + Ed25519 hybrid) user key. The private half is in Vault at
  # secret/campground/users/mcamp, field id_mldsa44_ed25519 (rendered by user-secrets).
  pq-key =
    "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAN/hXhKB58dye8nvfU3UEBj+lAEocnSQR4OBHeeBmDW96Vcj0bpOrm/kN5RpAj0yV8G6tn9dLPFGBs8doTUZhwVCrWYNhYwRaIQ7h/QkQUZc3/OKbHNWtHr0Q+/4esg4uTZZYOCQN80OIB9HQrALJEFWRfNCiEQK+pJqScvYSuIyi71JAJIrXpJ+ErjrUg84B110cfDERxAVRlsV6DFBSsb4T2IMVyyykg7DfOacTCSQNz1BtBHOXivBDID/MrafbwJxRbYuGO0xGmuu5hi1mj0HrVD50bTjS2sX2+u4HBhDceXDsgifat5fgdUuwTSeDQUJXL7lWz/4UEmYT3dt5B7ke4t9olwHCV2ay45V5xlO3azAU6X4QA0bOs4pTu5mwMLFpeUMS5ZQR4qQPtwcPwC+qCh/6maYun7j1dgYbfWlZCSv/XMu2beKrbRTTjmY1262DGvfJ4BZ+A/P7Cs94RVXBulJwPlglZXEYWX5Ke3YU5UMlvUByfrx8gRA2Q4FyOxOxdrRFqLhFOVSgM+3KJh0NXqBEH3FcmTUowb0gKmQO+m5iGIyx1IEbn5NosoBvBu3Allq0+v1DC9U7LL1hYoRitVZHL3tPAJC0+p7N2CEeeUTDcZ2K2S4g9BgEKn90n70ZwxgilZ4NC7MnG4WwS8A5mtqCwh1sFsIZJAHqPx53xY/bw46LXk//1avSRjgjUITWPJ4o20urPPmPYkfFH6qPdSaWjaGQ66EQrLQH1mC+ghvNjeQSe30xox1XuhJdKY1tXn+y5b+gmVAnelbVUphS1FJUVBuBbkg9EsxzQKLmGVULEqThLzq2nBdX7icZhG5EueLYCvLNxMYiF6/O7s5kFQw7Z/GNvXiQHW1cIGNDUaCO4AZrEc8iaRfTDihmcx/vp/eSXK3sB2ukEXqMbM0HzQnFy6PxZOtizBJwgDBpd/3Z/lfOtJEhUpec7SaGArPU87psmjqlpkujxeP5sycHDdsFrzXx/9efzONhr8IousGNgmOiurzT3WxIZMre1AcMckw7EENk2FOe9FUFxEtmqk6aRJOEoF+CLUxWIh5g7LfuYSETSMWYeX1B5Q2ixqzpYonyrEQ4AEAxGCmBWyhnqVhj1fPxe5kYWAoDsgWVPFvrmtssOnUo6FNq0S/SvC9El3FxMkQQ0/JIL4C6Ee19baRlXdqxN6DKqudL80ac79LDbwJUBNm93ADMEuCgTD3mO6xFZd73HpbSurRgfY68OpkkonoarrrYuzfQR6vlQrlkfIoiQaFvk6qZ2vvOm1edvWDmNjv6JyQFEIo2dwBItS52KisuQ2lAT7K+d9xpIo9PoO/VkdETgMeIVUll3ysRZG7ihIhRx/Qg99ruMNVVbiY/XxtSLXPruirgsSgA6xt+3KPhiFACeB68yGFBzozYGkYtmrQwh+jFtd41QFqeGqAZJhp+rLCSuZdZUX+pMKDlN5lH48eaEi3aj8/T6WeGlLEqpH6L9KVdJ+5sQolPXUoe5B9hb/CYrLF139BX+wkb44z4x5WmYRrcr4mne5xOk8GgOxNoUVjcDwHVZw/uC0y8obtDT3vwi4erRG1DfgQd/iKNpyGq7VVKUZvfSDTE1pfF7KfQMAxUM8mrI6rP6Kk2UXjYI0L93rtc13bszgHu61zzJKMTHlGYQMQkfrYZkW7WhysdUfs+FdhfXy/O+PqF46ac3XTCE+27cA+M4VhPuMrHVRrw1bt8sm66u7/+eLC2QyDvSo1xf/zVoJuFJeyXg8JEfsu9IvbjdEDyChmyKlMBS9flaZfHZ0MR mcamp@aicampground.com";

  other-hosts = lib.filterAttrs
    (key: host:
      key != name && (host.config.fmf.user.name or null) != null)
    ((inputs.self.nixosConfigurations or { })
      // (inputs.self.darwinConfigurations or { }));

  other-hosts-config = lib.concatMapStringsSep "\n"
    (name:
      let
        remote = other-hosts.${name};
        remote-user-name = remote.config.fmf.user.name;
        remote-user-id =
          builtins.toString remote.config.users.users.${remote-user-name}.uid;

        forward-gpg = optionalString
          (config.programs.gnupg.agent.enable
            && remote.config.programs.gnupg.agent.enable) ''
          RemoteForward /run/user/${remote-user-id}/gnupg/S.gpg-agent /run/user/${user-id}/gnupg/S.gpg-agent.extra
          RemoteForward /run/user/${remote-user-id}/gnupg/S.gpg-agent.ssh /run/user/${user-id}/gnupg/S.gpg-agent.ssh
        '';
      in
      ''
        Host ${name}
          User ${remote-user-name}
          ForwardAgent yes
          Port ${builtins.toString cfg.port}
          ${forward-gpg}
      '')
    (builtins.attrNames other-hosts);
in
(import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.networking.openssh = with types; {
    enable = mkBoolOpt false "Whether or not to configure OpenSSH support.";
    authorizedKeys = mkOption {
      type = listOf str;
      apply = lib.unique;
      description = ''
        The public keys to apply. Ordinary host definitions add keys to the
        fmf default; use lib.mkForce to replace the list intentionally.
      '';
    };
    port = mkOpt port 2222 "The port to listen on (in addition to 22).";
    manage-other-hosts = mkOpt bool true
      "Whether or not to add other host configurations to SSH config.";
  };

  config = mkMerge [
    { fmf.services.networking.openssh.authorizedKeys = mkBefore [ default-key pq-key ]; }
    (mkIf cfg.enable {
    services.openssh = {
      enable = true;
      settings = {
        PermitRootLogin = mkForce
          (if format == "install-iso" then "yes" else "prohibit-password");
        # PermitRootLogin =
        #   if format == "install-iso" then "yes" else "without-password";
        # PasswordAuthentication = true;
        # X11Forwarding = true;
        # TODO: flip back to false when all is good
      };

      extraConfig = ''
        StreamLocalBindUnlink yes
      '';

      ports = [ 22 cfg.port ];
    };

    programs.ssh.forwardX11 = true;
    programs.ssh.extraConfig = ''
      Host *
        HostKeyAlgorithms +ssh-rsa
        # Offer the post-quantum key first, then the rest of OpenSSH's default identity
        # files (setting IdentityFile replaces that list; missing files are skipped).
        # The first path is where fmf.services.identity.user-secrets renders it from Vault.
        IdentityFile /var/lib/vault/users/%u/id_mldsa44_ed25519
        IdentityFile ~/.ssh/id_mldsa44_ed25519
        IdentityFile ~/.ssh/id_ed25519
        IdentityFile ~/.ssh/id_ed25519_sk
        IdentityFile ~/.ssh/id_ecdsa
        IdentityFile ~/.ssh/id_ecdsa_sk
        IdentityFile ~/.ssh/id_rsa

      ${optionalString cfg.manage-other-hosts other-hosts-config}
    '';

    fmf.user.extraOptions.openssh.authorizedKeys.keys =
      cfg.authorizedKeys;

    fmf.home.extraOptions = {
      programs.zsh.shellAliases = builtins.listToAttrs (map (system: {
        name = "ssh-${system}";
        value = "ssh ${system} -t tmux a";
      }) (builtins.attrNames other-hosts));
    };
    })
  ];
}
