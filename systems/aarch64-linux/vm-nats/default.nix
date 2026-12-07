{
  lib,
  pkgs,
  ...
}: {
  # vm-nats: example aarch64 MicroVM running NATS with JetStream (fmf.services.data.nats).
  # Address, MAC and zone: ./host.nix. Shares (JetStream storage): ./storage.nix.
  # Like krulak it does NOT use fmf's common suite: much of it is not cached for aarch64.
  #
  # Before the first start, in Vault (see modules/nixos/services/data/nats/README.md):
  #   - a PKI mount and role that may issue the hostname below (pki.path, default nats-pki/issue/nats-server)
  #   - the KV secret vault-path with one <user>_password field per user
  #   - an AppRole for this VM, its role-id and secret-id in the vault-agent share on the hypervisor

  boot.loader.grub.enable = lib.mkForce false;
  boot.loader.systemd-boot.enable = lib.mkForce false;
  boot.kernelParams = ["random.trust_cpu=on"];

  microvm = {
    hypervisor = "qemu";
    vcpu = 2;
    mem = 2048;
    socket = "control.socket";
  };

  services.resolved.enable = true;

  fmf.services.data.nats = {
    enable = true;
    hostname = "nats.lan.example.com";
    ipSans = ["192.169.1.30"];
    openFirewall = true; # 4222, TLS and a password required
    jetstream = {
      maxMemory = "1G";
      maxFile = "20G";
    };
    users.admin = {};
  };

  fmf.services.identity.vault-agent = {
    enable = true;
    # The RKVM module declares a template even when neither RKVM mode runs.
    services.rkvm = {
      enable = lib.mkForce false;
      secrets.environment.templates = lib.mkForce {};
      secrets.file.files = lib.mkForce {};
    };
    settings.vault = {
      address = "https://vault.lan.example.com";
      role-id = "/var/lib/vault/vm-nats/role-id";
      secret-id = "/var/lib/vault/vm-nats/secret-id";
    };
  };

  # Key-only admin with passwordless sudo, no root login.
  fmf.user = {
    name = "admin";
    fullName = "NATS Administrator";
    email = "admin@example.com";
    extraGroups = ["wheel"];
    uid = 1000;
    initialPassword = null;
  };
  security.sudo.wheelNeedsPassword = false;
  users.users.admin.openssh.authorizedKeys.keys = []; # add your public keys
  users.users.root.hashedPassword = "!";

  home-manager.users.admin = {
    snowfallorg.user.name = "admin";
    # fmf's Neovim pulls ImageMagick into the closure and compiles it on aarch64.
    home.sessionVariables.EDITOR = lib.mkForce "${pkgs.nano}/bin/nano";
  };

  services.openssh = {
    enable = true;
    # The ssh-host-keys standard share is mounted at /persist/ssh.
    hostKeys = [
      {
        path = "/persist/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
    ];
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  crystal-forge.stig-presets.off.enable = true;

  fmf.nix.enable = false;
  nix = {
    package = pkgs.nixVersions.stable;
    optimise.automatic = lib.mkForce false;
    settings.auto-optimise-store = lib.mkForce false;
  };

  networking.firewall.enable = true;
  time.timeZone = "America/Chicago";
  system.stateVersion = "26.05";
}
