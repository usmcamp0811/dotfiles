{
  lib,
  pkgs,
  inputs,
  ...
}:
with lib;
with lib.fmf; let
  # Generated from the hosts' `fmf.host` records by `fleet` (network/generated): the LAN leases and the port
  # forwards to hosts. Edit a record and run `fleet`; do not edit them here.
  generated = {
    leases = import ../../../network/generated/leases.nix;
    forwards = import ../../../network/generated/forwards.nix;
  };
in {
  imports = [
    ./hardware.nix
    ./disko.nix
    ./impermanence.nix
  ];

  # Locale
  i18n.defaultLocale = "en_US.UTF-8";
  console = {
    font = "Lat2-Terminus16";
    keyMap = "us";
  };

  # Use campground modules for configuration
  fmf = {
    cli.aliases.root = enabled;

    suites = {
      common = enabled;
      observability = enabled;
    };

    system = {
      passwds = enabled;
    };

    services = {
      networking.ntp = enabled;
      identity.tang = enabled;

      identity.vault-agent = {
        enable = true;
        settings.vault = {
          address = "https://vault.lan.aicampground.com";
          role-id = "/var/lib/vault/blue-ridge/role-id";
          secret-id = "/var/lib/vault/blue-ridge/secret-id";
        };
      };

      networking.openssh = {
        authorizedKeys = [
          "ecdsa-sha2-nistp521 AAAAE2VjZHNhLXNoYTItbmlzdHA1MjEAAAAIbmlzdHA1MjEAAACFBAGs9njLHA3yyrX6BTf5Z3Xj8jzOh9zVYfJoeai6WhmBtjr34KV0F79YKafvJPS4gasOTFpnKXObvBo0jG3/AIN+dwBohHtFtXSYBgZecFg847XoeN+7cIveqgI2Q1Jn2sFoUTzGiwKxqLRM7ZuTtRJGfoizOxlYHdyovus67jfDxewP5A== mcamp@Butler"
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINLbrIDbLSEpfOc4onBP8y6aKCNEN5rEe0J3h7klfKzG mcamp@butler"
          "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAN/hXhKB58dye8nvfU3UEBj+lAEocnSQR4OBHeeBmDW96Vcj0bpOrm/kN5RpAj0yV8G6tn9dLPFGBs8doTUZhwVCrWYNhYwRaIQ7h/QkQUZc3/OKbHNWtHr0Q+/4esg4uTZZYOCQN80OIB9HQrALJEFWRfNCiEQK+pJqScvYSuIyi71JAJIrXpJ+ErjrUg84B110cfDERxAVRlsV6DFBSsb4T2IMVyyykg7DfOacTCSQNz1BtBHOXivBDID/MrafbwJxRbYuGO0xGmuu5hi1mj0HrVD50bTjS2sX2+u4HBhDceXDsgifat5fgdUuwTSeDQUJXL7lWz/4UEmYT3dt5B7ke4t9olwHCV2ay45V5xlO3azAU6X4QA0bOs4pTu5mwMLFpeUMS5ZQR4qQPtwcPwC+qCh/6maYun7j1dgYbfWlZCSv/XMu2beKrbRTTjmY1262DGvfJ4BZ+A/P7Cs94RVXBulJwPlglZXEYWX5Ke3YU5UMlvUByfrx8gRA2Q4FyOxOxdrRFqLhFOVSgM+3KJh0NXqBEH3FcmTUowb0gKmQO+m5iGIyx1IEbn5NosoBvBu3Allq0+v1DC9U7LL1hYoRitVZHL3tPAJC0+p7N2CEeeUTDcZ2K2S4g9BgEKn90n70ZwxgilZ4NC7MnG4WwS8A5mtqCwh1sFsIZJAHqPx53xY/bw46LXk//1avSRjgjUITWPJ4o20urPPmPYkfFH6qPdSaWjaGQ66EQrLQH1mC+ghvNjeQSe30xox1XuhJdKY1tXn+y5b+gmVAnelbVUphS1FJUVBuBbkg9EsxzQKLmGVULEqThLzq2nBdX7icZhG5EueLYCvLNxMYiF6/O7s5kFQw7Z/GNvXiQHW1cIGNDUaCO4AZrEc8iaRfTDihmcx/vp/eSXK3sB2ukEXqMbM0HzQnFy6PxZOtizBJwgDBpd/3Z/lfOtJEhUpec7SaGArPU87psmjqlpkujxeP5sycHDdsFrzXx/9efzONhr8IousGNgmOiurzT3WxIZMre1AcMckw7EENk2FOe9FUFxEtmqk6aRJOEoF+CLUxWIh5g7LfuYSETSMWYeX1B5Q2ixqzpYonyrEQ4AEAxGCmBWyhnqVhj1fPxe5kYWAoDsgWVPFvrmtssOnUo6FNq0S/SvC9El3FxMkQQ0/JIL4C6Ee19baRlXdqxN6DKqudL80ac79LDbwJUBNm93ADMEuCgTD3mO6xFZd73HpbSurRgfY68OpkkonoarrrYuzfQR6vlQrlkfIoiQaFvk6qZ2vvOm1edvWDmNjv6JyQFEIo2dwBItS52KisuQ2lAT7K+d9xpIo9PoO/VkdETgMeIVUll3ysRZG7ihIhRx/Qg99ruMNVVbiY/XxtSLXPruirgsSgA6xt+3KPhiFACeB68yGFBzozYGkYtmrQwh+jFtd41QFqeGqAZJhp+rLCSuZdZUX+pMKDlN5lH48eaEi3aj8/T6WeGlLEqpH6L9KVdJ+5sQolPXUoe5B9hb/CYrLF139BX+wkb44z4x5WmYRrcr4mne5xOk8GgOxNoUVjcDwHVZw/uC0y8obtDT3vwi4erRG1DfgQd/iKNpyGq7VVKUZvfSDTE1pfF7KfQMAxUM8mrI6rP6Kk2UXjYI0L93rtc13bszgHu61zzJKMTHlGYQMQkfrYZkW7WhysdUfs+FdhfXy/O+PqF46ac3XTCE+27cA+M4VhPuMrHVRrw1bt8sm66u7/+eLC2QyDvSo1xf/zVoJuFJeyXg8JEfsu9IvbjdEDyChmyKlMBS9flaZfHZ0MR mcamp@aicampground.com"
        ];
      };
    };

    ############################################################
    # Router configuration
    ############################################################
    router = {
      enable = true;

      # WAN: upstream network
      wan = {
        interface = "enp1s0";
        dhcp = true;
      };

      # LAN: bridge + gateway
      lan = {
        interfaces = ["enp2s0" "enp3s0" "enp4s0"];
        gateway = "192.169.1.1";
        prefixLength = 24;
      };

      # DHCP for VMs only (static reservations below)
      # Note: LAN zone DHCP is disabled (AdGuard handles it)
      # WiFi/IoT/Guest zones use dnsmasq for DHCP
      dhcp = {
        enable = true;
        rangeStart = "192.169.1.10";
        rangeEnd = "192.169.1.40";
        leaseTime = "12h";
      };

      # DNS forwarding to AdGuard for filtering
      # Router itself uses AdGuard, which then forwards to upstream (1.1.1.1, etc.)
      dns = {
        enable = true;
        forwarders = ["192.169.1.2"]; # AdGuard IP
        enableDNSSEC = false; # AdGuard handles DNSSEC
        dnssecCheckUnsigned = false;
      };

      # Network zones (VLAN-based segmentation)
      zones = {
        enable = true;

        zones = {
          # LAN - Native/untagged VLAN (existing network)
          # DHCP handled by AdGuard (192.169.1.2)
          lan = {
            vlanId = null; # Native VLAN
            subnet = "192.169.1.0/24";
            gateway = "192.169.1.1";
            dhcp = {
              enable = false; # AdGuard handles DHCP for LAN
              rangeStart = "192.169.1.50";
              rangeEnd = "192.169.1.200";

              # Static DHCP leases (MAC → IP) served by dnsmasq: every host on the LAN, generated from its
              # fmf.host record (network/generated/leases.nix).
              staticLeases = generated.leases.lan or [];
            };
            dns = {
              servers = ["192.169.1.2"]; # AdGuard for DNS filtering
            };
            allowInternet = true;
            isolation = "none"; # LAN can talk to all zones
            description = "Main LAN network for trusted devices and VMs";
          };

          # WiFi - VLAN 10
          # DHCP handled by dnsmasq, DNS filtering via AdGuard
          wifi = {
            vlanId = 10;
            subnet = "192.169.10.0/24";
            gateway = "192.169.10.1";
            dhcp = {
              enable = true;
              rangeStart = "192.169.10.50";
              rangeEnd = "192.169.10.200";
            };
            dns = {
              servers = ["192.169.1.2"]; # AdGuard for DNS filtering
            };
            allowInternet = true;
            isolation = "partial"; # Can access LAN only
            description = "WiFi network for wireless devices";
          };

          # IoT - VLAN 20
          # DHCP handled by dnsmasq, DNS filtering via AdGuard
          iot = {
            vlanId = 20;
            subnet = "192.169.20.0/24";
            gateway = "192.169.20.1";
            dhcp = {
              enable = true;
              rangeStart = "192.169.20.50";
              rangeEnd = "192.169.20.200";
              # Static DHCP leases for IoT devices (MAC → IP)
              staticLeases = [
                # Example: smart thermostat
                # {
                #   mac = "aa:bb:cc:dd:ee:ff";
                #   ip = "192.169.20.100";
                #   hostname = "thermostat";
                # }
                # Example: smart lights hub
                # {
                #   mac = "11:22:33:44:55:66";
                #   ip = "192.169.20.101";
                #   hostname = "hue-bridge";
                # }
              ];
            };
            dns = {
              servers = ["192.169.1.2"]; # AdGuard for DNS filtering
            };
            allowInternet = true;
            isolation = "full"; # Isolated from other zones
            description = "IoT network for smart home devices";
          };

          # Guest - VLAN 30
          # DHCP handled by dnsmasq, DNS filtering via AdGuard
          guest = {
            vlanId = 30;
            subnet = "192.169.30.0/24";
            gateway = "192.169.30.1";
            dhcp = {
              enable = true;
              rangeStart = "192.169.30.50";
              rangeEnd = "192.169.30.200";
            };
            dns = {
              servers = ["192.169.1.2"]; # AdGuard for DNS filtering
            };
            allowInternet = true;
            isolation = "full"; # Fully isolated
            description = "Guest network for visitors";
          };
        }; # end zones

        # Inter-zone routing with granular port/protocol restrictions
        # Uncomment and customize as needed
        interZoneRoutes = [
          # Example: IoT devices can reach Home Assistant on LAN (TCP port 8123 only)
          # {
          #   from = "iot";
          #   to = ["lan"];
          #   protocol = "tcp";
          #   ports = [8123];
          #   destinationIPs = ["192.169.1.100"];  # Home Assistant IP
          #   description = "IoT to Home Assistant";
          # }

          # Example: WiFi can access file shares and SSH on LAN
          # {
          #   from = "wifi";
          #   to = ["lan"];
          #   protocol = "tcp";
          #   ports = [22 139 445];  # SSH, SMB
          #   description = "WiFi to LAN services";
          # }

          # Example: WiFi can ping LAN devices
          # {
          #   from = "wifi";
          #   to = ["lan"];
          #   protocol = "icmp";
          #   description = "WiFi ICMP to LAN";
          # }

          # Example: LAN has full admin access to IoT network
          # {
          #   from = "lan";
          #   to = ["iot"];
          #   description = "LAN admin access to IoT";
          # }

          # Example: IoT can reach DNS/NTP on LAN
          # {
          #   from = "iot";
          #   to = ["lan"];
          #   protocol = "udp";
          #   ports = [53 123];  # DNS, NTP
          #   description = "IoT to LAN DNS/NTP";
          # }

          # Example: Guest can access printer only
          # {
          #   from = "guest";
          #   to = ["lan"];
          #   protocol = "tcp";
          #   ports = [9100 631];  # IPP, HP JetDirect
          #   destinationIPs = ["192.169.1.50"];  # Printer IP
          #   description = "Guest to LAN printer";
          # }
        ];
      };

      # Router security hardening
      security = {
        enable = true;
        enableSSH = true;
        sshPort = 22;
        fail2ban = {
          enable = true;
          maxRetry = 3;
          banTime = 3600;
        };
      };

      # Port forwarding: every forward to a host is generated from its fmf.host record
      # (`expose`, network/generated/forwards.nix).
      portForwards = generated.forwards;
    };

    # User configuration
    user = {
      name = "admin";
      fullName = "System Administrator";
      email = "admin@aicampground.com";
      extraGroups = [];
      uid = 1000;
    };
  };

  ############################################################
  # MicroVM host configuration
  ############################################################
  microvm.host = {
    enable = true;
    useNotifySockets = true;
  };

  # The VM stanzas (flake, autostart, restartIfChanged), their host directories and their start ordering
  # are generated from each VM's fmf.host record (network/generated/microvms.nix, read by
  # network/microvm-host.nix). vm-vault leaves restartIfChanged unset on purpose: restarting it seals Vault.

  ############################################################
  # Networking
  ############################################################
  networking.useNetworkd = true;

  # Router module controls firewall; avoid conflicts.
  networking.firewall.enable = lib.mkForce false;

  # Host itself should use AdGuard for DNS (plus a fallback)
  networking.nameservers = [
    "192.169.1.2"
    "1.1.1.1"
  ];

  # Add MicroVM TAP interfaces to the LAN bridge (br-lan)
  systemd.network.networks."30-lan-vm-taps" = {
    matchConfig.Name = "vm-*";
    networkConfig.Bridge = "br-lan";
    linkConfig.RequiredForOnline = "enslaved";
  };

  system.stateVersion = "23.05";
}
