{ options, config, lib, ... }:
with lib;
with lib.fmf;
let
  cfg = config.fmf.nfs.client;
  legacy = cfg.shares == null;
  share = types.submodule {
    options = {
      device = mkOption {
        type = types.str;
        example = "storage.example.com:/export/projects";
        description = "NFS server and export path, in server:/path form.";
      };
      options = mkOpt (types.listOf types.str) [ "nfsvers=4" "noatime" "_netdev" ] "Options passed to the NFS mount.";
    };
  };
  legacyMounts = [
    { what = "reckless:/export/media"; where = "/mnt/media"; }
    { what = "webb:/export/webb"; where = "/mnt/webb"; }
    { what = "reckless:/export/nextcloud"; where = "/mnt/nextcloud"; }
  ] ++ optional cfg.glusterfs-shared {
    what = "10.8.0.9:/glusterfs/shared";
    where = "/mnt/gluster/shared";
    mountConfig = {
      Options = "noatime,soft,timeo=10,retrans=2,_netdev";
      TimeoutSec = "10s";
    };
  };
  mounts = if legacy then legacyMounts else mapAttrsToList (where: share: {
    inherit where;
    what = share.device;
    mountConfig = {
      Options = concatStringsSep "," share.options;
      TimeoutSec = "15s";
    };
  }) cfg.shares;
in {
  options.fmf.nfs.client = with types; {
    enable = mkBoolOpt false "NFS";
    shares = mkOpt (nullOr (attrsOf share)) null "On-demand NFS shares keyed by local mount point. A non-null set replaces the legacy mount list.";
    webb = mkBoolOpt false "Whether or not to Webb mount.";
    campfs = mkBoolOpt false "Whether or not to campfs mount.";
    chestyfs = mkBoolOpt false "Whether or not to chestyfs mount.";
    k8s = mkBoolOpt false "Whether or not to k8s mount.";
    media = mkBoolOpt false "Whether or not to media mount.";
    glusterfs-shared = mkBoolOpt false "Whether or not to mount highly available GlusterFS shared volume.";
  };

  config = mkIf cfg.enable {
    services.rpcbind.enable = mkIf legacy true;
    # NixOS cannot infer the mount helper from native systemd units.
    boot.supportedFilesystems.nfs = mkIf (!legacy && mounts != [ ]) true;
    systemd.mounts = map (mount: {
      type = "nfs";
      mountConfig.Options = "noatime";
    } // mount) mounts;
    systemd.automounts = map (mount: {
      inherit (mount) where;
      wantedBy = [ "multi-user.target" ];
      automountConfig.TimeoutIdleSec = "600";
    }) mounts;
    #   fileSystems."/mnt/webb" = {
    #     device = "webb:/webb";
    #     fsType = "nfs";
    #     options = [ "rw" "soft" "x-systemd.automount" "noauto" ];
    #   };
    # } // mkIf cfg.campfs {
    #   fileSystems."/mnt/campfs" = {
    #     device = "campfs:/campfs";
    #     fsType = "nfs";
    #     options = [ "rw" "soft" "x-systemd.automount" "noauto" ];
    #   };
    # } // mkIf cfg.chestyfs {
    #   fileSystems."/mnt/chestyfs" = {
    #     device = "chesty:/mnt/chestyfs";
    #     fsType = "nfs";
    #     options = [ "rw" "soft" "x-systemd.automount" "noauto" ];
    #   };
    # } // mkIf cfg.media {
    #   fileSystems."/mnt/media" = {
    #     device = "webb:/export/media";
    #     fsType = "nfs";
    #     options = [ "rw" "soft" "x-systemd.automount" "noauto" ];
    #   };
    # } // mkIf cfg.k8s {
    #   fileSystems."/mnt/k8s" = {
    #     device = "k8s:/k8s";
    #     fsType = "nfs";
    #     options = [ "rw" "soft" "x-systemd.automount" "noauto" ];
    #   };
  };
}
