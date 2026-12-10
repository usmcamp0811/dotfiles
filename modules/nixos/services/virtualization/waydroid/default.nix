{ config
, lib
, pkgs
, ...
}: {
  options.fmf.services.virtualization.waydroid.enable = lib.mkEnableOption "the optional Waydroid Android container";

  config = lib.mkIf config.fmf.services.virtualization.waydroid.enable {
    virtualisation.waydroid = {
      enable = true;
      # waydroid-net.sh prefers iptables-legacy, but nixpkgs kernels are built without
      # NETFILTER_XTABLES_LEGACY, so the bridge setup fails ("Table does not exist").
      # The nftables build adds its rules with nft instead, even when the host
      # firewall uses the iptables (nft-backed) frontend.
      package = lib.mkDefault pkgs.waydroid-nftables;
    };
  };
}
