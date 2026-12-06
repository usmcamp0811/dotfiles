{
  pkgs,
  config,
  lib,
  inputs,
  ...
}:
with lib;
with lib.fmf; let
  newUser = name: {
    isNormalUser = true;
    createHome = true;
    home = "/home/${name}";
    shell = pkgs.zsh;
  };
in {
  imports = [./hardware.nix];

  # Configure power management
  services.power-profiles-daemon.enable = mkForce false;
  services.tlp = {
    enable = true;
    settings = {
      CPU_SCALING_GOVERNOR_ON_AC = "performance";
      CPU_SCALING_GOVERNOR_ON_BAT = "powersave";
      CPU_ENERGY_PERF_POLICY_ON_AC = "performance";
      CPU_ENERGY_PERF_POLICY_ON_BAT = "power";
    };
  };
  # programs.adb is gone in 26.11: systemd 258 grants device access (uaccess) itself; only the tool is needed.
  environment.systemPackages = [pkgs.android-tools];
  boot.kernelPackages = pkgs.linuxPackages;
  # hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.mkDriver {
  #   version = "555.42.02";
  #   sha256_64bit = "sha256-k7cI3ZDlKp4mT46jMkLaIrc2YUx1lh1wj/J4SVSHWyk=";
  #   sha256_aarch64 = "sha256-rtDxQjClJ+gyrCLvdZlT56YyHQ4sbaL+d5tL4L4VfkA=";
  #   openSha256 = "sha256-rtDxQjClJ+gyrCLvdZlT56YyHQ4sbaL+d5tL4L4VfkA=";
  #   settingsSha256 = "sha256-rtDxQjClJ+gyrCLvdZlT56YyHQ4sbaL+d5tL4L4VfkA=";
  #   persistencedSha256 = lib.fakeSha256;
  # };
  fmf = {
    user = {
      name = "mcamp";
      fullName = "Matt Camp";
      email = "matt@aicampground.com";
      extraGroups = ["wheel" "docker" "adbusers" "kvm"];
      uid = 10000;
    };
    # stig = {
    #   # enable = true;
    #   banner = {
    #     enable = false;
    #     justification = [ "i said so" ];
    #   };
    # };
    # desktop.cinnamon = enabled;
    suites = {
      public-hosting = {
        enable = true;
        interface = "enp0s13f0u3";
      };
      # kubernetes = {
      #   enable = true;
      #   role = "worker";
      #   interface = "enp0s13f0u3";
      #   # isLeader = true;
      # };
    };
    # apps = {steam = enabled;};

    archetypes = {
      laptop = enabled;
      workstation = enabled;
    };

    nfs.client = {enable = true;};

    hardware = {
      bluetooth = enabled;
      # nvidia-prime = enabled;
    };

    services = {
      virtualization.k3s = {
        # enable = true;
        serverAddr = "10.8.0.197";
        role = "agent";
      };
      identity.ldap-client = {enable = mkForce false;};
      # nix.attic-watch-store = enabled;
      identity.zfs-key-server = {
        enable = true;
        tang-servers = [
          "http://pikvm:1234"
          "http://webb:1234"
          "http://lucas:1234"
          "http://chesty:1234"
        ];
      };
      networking.netbird.client = enabled;
      # networking.wireguard-client = {
      #   enable = true;
      #   port = 1149;
      #   ips = [ "10.100.0.2/32" ];
      #   ip = "10.100.0.2/32";
      #   publicKey = "uMOWdQXLQL7QHstypM/yrSw1kTpMZKysRA/SxSjAZwA=";
      # };
      identity.user-secrets = {
        enable = true;
        users = {
          mcamp = {files = ["id_ed25519" "id_mldsa44_ed25519" "passwords" "kubeconfig"];};
        };
      };
      identity.vault-agent = {
        enable = true;
        settings = {
          vault = {
            address = "https://vault.lan.aicampground.com";
            role-id = "/var/lib/vault/butler/role-id";
            secret-id = "/var/lib/vault/butler/secret-id";
          };
        };
      };
    };
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "23.05"; # Did you read the comment?
}
