{ lib, inputs, config, pkgs, ... }:
let
  inherit (lib) types mkIf mkDefault mkMerge;
  inherit (lib.fmf) mkOpt;

  cfg = config.fmf.user;
  cfg-user = config.fmf.user;
  is-darwin = pkgs.stdenv.isDarwin;

  default-key =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAclfREva2i4LsnBQPY3ZSsZzeuS5DGn11u0abBR8cFv mcamp@butler";

  # Public half of the post-quantum key rendered from Vault (users/mcamp, id_mldsa44_ed25519).
  pq-pub =
    "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAN/hXhKB58dye8nvfU3UEBj+lAEocnSQR4OBHeeBmDW96Vcj0bpOrm/kN5RpAj0yV8G6tn9dLPFGBs8doTUZhwVCrWYNhYwRaIQ7h/QkQUZc3/OKbHNWtHr0Q+/4esg4uTZZYOCQN80OIB9HQrALJEFWRfNCiEQK+pJqScvYSuIyi71JAJIrXpJ+ErjrUg84B110cfDERxAVRlsV6DFBSsb4T2IMVyyykg7DfOacTCSQNz1BtBHOXivBDID/MrafbwJxRbYuGO0xGmuu5hi1mj0HrVD50bTjS2sX2+u4HBhDceXDsgifat5fgdUuwTSeDQUJXL7lWz/4UEmYT3dt5B7ke4t9olwHCV2ay45V5xlO3azAU6X4QA0bOs4pTu5mwMLFpeUMS5ZQR4qQPtwcPwC+qCh/6maYun7j1dgYbfWlZCSv/XMu2beKrbRTTjmY1262DGvfJ4BZ+A/P7Cs94RVXBulJwPlglZXEYWX5Ke3YU5UMlvUByfrx8gRA2Q4FyOxOxdrRFqLhFOVSgM+3KJh0NXqBEH3FcmTUowb0gKmQO+m5iGIyx1IEbn5NosoBvBu3Allq0+v1DC9U7LL1hYoRitVZHL3tPAJC0+p7N2CEeeUTDcZ2K2S4g9BgEKn90n70ZwxgilZ4NC7MnG4WwS8A5mtqCwh1sFsIZJAHqPx53xY/bw46LXk//1avSRjgjUITWPJ4o20urPPmPYkfFH6qPdSaWjaGQ66EQrLQH1mC+ghvNjeQSe30xox1XuhJdKY1tXn+y5b+gmVAnelbVUphS1FJUVBuBbkg9EsxzQKLmGVULEqThLzq2nBdX7icZhG5EueLYCvLNxMYiF6/O7s5kFQw7Z/GNvXiQHW1cIGNDUaCO4AZrEc8iaRfTDihmcx/vp/eSXK3sB2ukEXqMbM0HzQnFy6PxZOtizBJwgDBpd/3Z/lfOtJEhUpec7SaGArPU87psmjqlpkujxeP5sycHDdsFrzXx/9efzONhr8IousGNgmOiurzT3WxIZMre1AcMckw7EENk2FOe9FUFxEtmqk6aRJOEoF+CLUxWIh5g7LfuYSETSMWYeX1B5Q2ixqzpYonyrEQ4AEAxGCmBWyhnqVhj1fPxe5kYWAoDsgWVPFvrmtssOnUo6FNq0S/SvC9El3FxMkQQ0/JIL4C6Ee19baRlXdqxN6DKqudL80ac79LDbwJUBNm93ADMEuCgTD3mO6xFZd73HpbSurRgfY68OpkkonoarrrYuzfQR6vlQrlkfIoiQaFvk6qZ2vvOm1edvWDmNjv6JyQFEIo2dwBItS52KisuQ2lAT7K+d9xpIo9PoO/VkdETgMeIVUll3ysRZG7ihIhRx/Qg99ruMNVVbiY/XxtSLXPruirgsSgA6xt+3KPhiFACeB68yGFBzozYGkYtmrQwh+jFtd41QFqeGqAZJhp+rLCSuZdZUX+pMKDlN5lH48eaEi3aj8/T6WeGlLEqpH6L9KVdJ+5sQolPXUoe5B9hb/CYrLF139BX+wkb44z4x5WmYRrcr4mne5xOk8GgOxNoUVjcDwHVZw/uC0y8obtDT3vwi4erRG1DfgQd/iKNpyGq7VVKUZvfSDTE1pfF7KfQMAxUM8mrI6rP6Kk2UXjYI0L93rtc13bszgHu61zzJKMTHlGYQMQkfrYZkW7WhysdUfs+FdhfXy/O+PqF46ac3XTCE+27cA+M4VhPuMrHVRrw1bt8sm66u7/+eLC2QyDvSo1xf/zVoJuFJeyXg8JEfsu9IvbjdEDyChmyKlMBS9flaZfHZ0MR mcamp@aicampground.com";

  home-directory = if cfg.name == null then
    null
  else if is-darwin then
    "/Users/${cfg.name}"
  else
    "/home/${cfg.name}";
in {
  options.fmf.user = {
    enable = mkOpt types.bool false "Whether to configure the user account.";
    name = mkOpt (types.nullOr types.str) config.snowfallorg.user.name
      "The user account.";

    uid = mkOpt types.int 1000 "UID of the user";
    fullName = mkOpt types.str "Matt Camp" "The full name of the user.";
    email = mkOpt types.str "matt@aicampground.com" "The email of the user.";

    home = mkOpt (types.nullOr types.str) home-directory
      "The user's home directory.";

    authorizedKeys = mkOpt types.str default-key "The public key to apply.";
  };

  config = mkIf cfg.enable (mkMerge [{

    assertions = [
      {
        assertion = cfg.name != null;
        message = "fmf.user.name must be set";
      }
      {
        assertion = cfg.home != null;
        message = "fmf.user.home must be set";
      }
    ];

    home = {
      username = mkDefault cfg.name;
      homeDirectory = mkDefault cfg.home;
    };
    home.activation.sshKeys =
      inputs.home-manager.lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if [ -e "/var/lib/vault/users/${cfg-user.name}/id_ed25519" ]; then
          rm -rf /home/${cfg-user.name}/.ssh/id_ed25519
          cat /var/lib/vault/users/${cfg-user.name}/id_ed25519 > /home/${cfg-user.name}/.ssh/id_ed25519
          echo "" >> /home/${cfg-user.name}/.ssh/id_ed25519
          chmod 600 /home/${cfg-user.name}/.ssh/id_ed25519
          ${pkgs.openssh}/bin/ssh-keygen -y -f /home/${cfg-user.name}/.ssh/id_ed25519 > /home/${cfg-user.name}/.ssh/id_ed25519.pub
          chmod 644 /home/${cfg-user.name}/.ssh/id_ed25519.pub
          echo "Copied id_ed25519 successfully"
        else
          echo "id_ed25519 not found"
        fi
        # Post-quantum key. It has a passphrase, so the .pub is written from pq-pub
        # instead of `ssh-keygen -y`, which would need the passphrase here.
        if [ -s "/var/lib/vault/users/${cfg-user.name}/id_mldsa44_ed25519" ]; then
          rm -f /home/${cfg-user.name}/.ssh/id_mldsa44_ed25519
          ( umask 077; cat /var/lib/vault/users/${cfg-user.name}/id_mldsa44_ed25519 > /home/${cfg-user.name}/.ssh/id_mldsa44_ed25519 )
          echo "" >> /home/${cfg-user.name}/.ssh/id_mldsa44_ed25519
          chmod 600 /home/${cfg-user.name}/.ssh/id_mldsa44_ed25519
          echo "${pq-pub}" > /home/${cfg-user.name}/.ssh/id_mldsa44_ed25519.pub
          chmod 644 /home/${cfg-user.name}/.ssh/id_mldsa44_ed25519.pub
          echo "Copied id_mldsa44_ed25519 successfully"
        else
          echo "id_mldsa44_ed25519 not found"
        fi
        if [ -e "/var/lib/vault/users/${cfg-user.name}/id_rsa" ]; then
          rm -rf /home/${cfg-user.name}/.ssh/id_rsa
          cat /var/lib/vault/users/${cfg-user.name}/id_rsa > /home/${cfg-user.name}/.ssh/id_rsa
          echo "" >> /home/${cfg-user.name}/.ssh/id_rsa
          ${pkgs.openssh}/bin/ssh-keygen -y -f /home/${cfg-user.name}/.ssh/id_rsa > /home/${cfg-user.name}/.ssh/id_rsa.pub
          chmod 600 /home/${cfg-user.name}/.ssh/id_rsa
          chmod 644 /home/${cfg-user.name}/.ssh/id_rsa.pub
          echo "Copied id_rsa successfully"
        else
          echo "id_rsa not found"
        fi
      '';
  }]);
}
