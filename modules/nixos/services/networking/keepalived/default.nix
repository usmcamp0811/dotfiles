{ lib, config, pkgs, ... }:
with lib;
with lib.fmf;
let cfg = config.fmf.services.networking.keepalived;
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.networking.keepalived = {
    enable = lib.mkEnableOption "Enable KeepAliveD";
    instances = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          interface = lib.mkOption {
            type = lib.types.str;
            default = "eth1";
            description = "The interface name";
          };
          ips = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "The IPs to bind to";
          };
          state = lib.mkOption {
            type = lib.types.str;
            default = "MASTER";
            description = "State";
          };
          priority = lib.mkOption {
            type = lib.types.int;
            default = 50;
            description = "Priority";
          };
          virtualRouterId = lib.mkOption {
            type = lib.types.int;
            default = 50;
            description = "Virtual Router ID";
          };
        };
      });
      default = { };
      description = "KeepAliveD instances configuration.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Use the active firewall backend instead of requiring downstream suites
    # to discard legacy extraCommands when enabling nftables.
    networking.firewall = {
      extraCommands = lib.mkIf (!config.networking.nftables.enable)
        "iptables -A INPUT -p vrrp -j ACCEPT";
      extraInputRules = lib.mkIf config.networking.nftables.enable
        "ip protocol vrrp accept";
    };
    services.keepalived.enable = true;
    services.keepalived.vrrpInstances = lib.mapAttrs'
      (name: instanceCfg:
        lib.nameValuePair name {
          interface = instanceCfg.interface;
          state = instanceCfg.state;
          priority = instanceCfg.priority;
          virtualIps = map (ip: { addr = ip; }) instanceCfg.ips;
          virtualRouterId = instanceCfg.virtualRouterId;
        })
      cfg.instances;
    environment.systemPackages = [ pkgs.tcpdump ];
  };
}
