# Router security hardening module
{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.router.security;
  routerCfg = config.fmf.router;
in {
  options.fmf.router.security = {
    enable = mkEnableOption "Router security hardening" // {default = routerCfg.enable;};

    enableSSH = mkOption {
      type = types.bool;
      default = true;
      description = "Enable SSH server (LAN only)";
    };

    sshPort = mkOption {
      type = types.int;
      default = 22;
      description = "SSH port";
    };

    enableWebUI = mkOption {
      type = types.bool;
      default = false;
      description = "Enable web UI for management (future implementation)";
    };

    allowedServices = mkOption {
      type = types.listOf (types.submodule {
        options = {
          port = mkOption {
            type = types.int;
            description = "Port number";
          };
          protocol = mkOption {
            type = types.enum ["tcp" "udp"];
            description = "Protocol";
          };
          interface = mkOption {
            type = types.str;
            default = "br-lan";
            description = "Interface to allow service on";
          };
        };
      });
      default = [];
      description = "Additional services to allow";
    };

    fail2ban = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Enable fail2ban for SSH protection";
      };

      maxRetry = mkOption {
        type = types.int;
        default = 3;
        description = "Maximum retry attempts before ban";
      };

      banTime = mkOption {
        type = types.int;
        default = 3600;
        description = "Ban time in seconds";
      };
    };
  };

  config = mkIf (routerCfg.enable && cfg.enable) {
    # Disable unnecessary services
    services.avahi.enable = mkForce false;
    services.printing.enable = mkForce false;
    # hardware.pulseaudio.enable = mkForce false;

    # SSH configuration - LAN only
    # Note: We extend the fmf.services.networking.openssh configuration
    services.openssh = mkIf cfg.enableSSH {
      settings = {
        # Only allow from LAN interface
        ListenAddress = mkDefault routerCfg.lan.gateway;

        # Key exchange: post-quantum hybrids first (ML-KEM-768 and sntrup761, each
        # combined with X25519), so a recorded session cannot be decrypted later by a
        # quantum computer. curve25519 stays as a fallback for clients older than
        # OpenSSH 9.0. This must be set here and not in extraConfig: sshd uses the
        # first value it reads, and settings come before extraConfig, so a
        # KexAlgorithms line in extraConfig is silently ignored.
        KexAlgorithms = mkDefault [
          "mlkem768x25519-sha256"
          "sntrup761x25519-sha512"
          "sntrup761x25519-sha512@openssh.com"
          "curve25519-sha256"
          "curve25519-sha256@libssh.org"
        ];
        # Ciphers: AEAD and CTR only. Every cipher here uses a 256-bit or 128-bit key;
        # Grover's algorithm only halves symmetric strength, so these remain sound.
        Ciphers = mkDefault [
          "chacha20-poly1305@openssh.com"
          "aes256-gcm@openssh.com"
          "aes128-gcm@openssh.com"
          "aes256-ctr"
          "aes192-ctr"
          "aes128-ctr"
        ];
      };
    };

    # Ensure sshd starts after network interfaces are ready
    # SSH needs to bind to the br-lan IP (192.169.1.1) which may not exist yet at boot
    systemd.services.sshd = mkIf cfg.enableSSH {
      after = [
        "systemd-networkd.service"
        "network-online.target"
      ];
      wants = [
        "network-online.target"
      ];
      # Small delay to ensure bridge interface has IP configured
      serviceConfig = {
        ExecStartPre = "${pkgs.coreutils}/bin/sleep 2";
      };
    };

    # SSH firewall rules are handled in the nftables ruleset in router.core module
    # The br-lan interface is allowed full access to the router

    # fail2ban for SSH protection
    services.fail2ban = mkIf (cfg.enableSSH && cfg.fail2ban.enable) {
      enable = true;
      maxretry = cfg.fail2ban.maxRetry;
      bantime = "${toString cfg.fail2ban.banTime}";

      jails = {
        sshd.settings = {
          enabled = true;
          filter = "sshd";
          action = "nftables-allports";
        };
      };
    };

    # System security hardening
    security = {
      # Protect kernel modules
      protectKernelImage = true;

      # Restrict ptrace
      allowUserNamespaces = true;
      # (unprivilegedUsernsClone = false was a no-op: it only set a sysctl when true. Removed in 26.11.)
    };

    # Additional kernel hardening
    boot.kernel.sysctl = {
      # Disable IPv6 (router core doesn't support IPv6 yet)
      "net.ipv6.conf.all.disable_ipv6" = 1;
      "net.ipv6.conf.default.disable_ipv6" = 1;

      # Additional security
      "kernel.kptr_restrict" = 2;
      "kernel.dmesg_restrict" = 1;
      "kernel.printk" = "3 3 3 3";
      "kernel.unprivileged_bpf_disabled" = 1;
      "net.core.bpf_jit_harden" = 2;

      # Protect against SYN flood
      "net.ipv4.tcp_max_syn_backlog" = 2048;
      "net.ipv4.tcp_synack_retries" = 2;
      "net.ipv4.tcp_syn_retries" = 5;

      # Protect against time-wait assassination
      "net.ipv4.tcp_rfc1337" = 1;

      # Log martian packets
      "net.ipv4.conf.all.log_martians" = 1;
      "net.ipv4.conf.default.log_martians" = 1;
    };

    # Enable audit
    security.audit.enable = true;
    security.auditd.enable = true;

    # Clean temporary files
    boot.tmp.cleanOnBoot = true;

    # Disable coredumps
    systemd.coredump.enable = false;

    # Logging configuration for routers
    services.journald.settings.Journal = {
      SystemMaxUse = "500M";
      MaxRetentionSec = "7day";
    };

    # NTP for accurate time sync (important for security logging)
    services.timesyncd.enable = true;

    # Create security monitoring script
    environment.systemPackages =
      [
        (pkgs.writeScriptBin "router-security-check" ''
          #!${pkgs.bash}/bin/bash
          echo "=== Router Security Status ==="
          echo ""
          echo "Firewall Status:"
          ${pkgs.systemd}/bin/systemctl status nftables.service | ${pkgs.gnugrep}/bin/grep -E "(Active|Loaded)"
          echo ""
          echo "SSH Status:"
          ${pkgs.systemd}/bin/systemctl status sshd.service | ${pkgs.gnugrep}/bin/grep -E "(Active|Loaded)"
          echo ""
          echo "Active Connections:"
          ${pkgs.nettools}/bin/netstat -tn | ${pkgs.gnugrep}/bin/grep ESTABLISHED | wc -l
          echo ""
          echo "Recent SSH Attempts:"
          ${pkgs.systemd}/bin/journalctl -u sshd.service --since "1 hour ago" | ${pkgs.gnugrep}/bin/grep -i "failed\|accepted" | tail -10
          echo ""
          ${optionalString cfg.fail2ban.enable ''
            echo "fail2ban Status:"
            ${pkgs.fail2ban}/bin/fail2ban-client status sshd 2>/dev/null || echo "No bans"
            echo ""
          ''}
        '')
      ]
      ++ (with pkgs; [
        # Essential tools
        vim
        htop
        tcpdump
        ethtool
        conntrack-tools

        # Network diagnostics
        inetutils
        dnsutils
        nmap

        # Security tools
        iptables
        nftables
      ]);
  };
}
