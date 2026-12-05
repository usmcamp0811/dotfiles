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
    { fmf.services.networking.openssh.authorizedKeys = mkBefore [ default-key ]; }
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
