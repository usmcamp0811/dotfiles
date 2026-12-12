---
type: NixOS Module
title: fmf.nfs.client
description: Mount host-selected NFS exports on demand with systemd automounts.
resource: ./default.nix
---

# NFS client

Set `shares` to the exports this host needs. Use absolute local mount paths as
keys and `server:/export/path` as each `device`. The server must export that path
to the client's source address, and the client's users must have file permissions.

```nix
{
  fmf.nfs.client = {
    enable = true;
    shares = {
      "/mnt/projects".device = "storage.example.com:/export/projects";
      "/mnt/archive" = {
        device = "storage.example.com:/export/archive";
        options = [ "nfsvers=4" "noatime" "_netdev" "ro" ];
      };
    };
  };
}
```

The default `options` are `[ "nfsvers=4" "noatime" "_netdev" ]`. Setting
`options` replaces that list for the share. The automounts mount at first access,
time out a mount attempt after 15 seconds, and expire after 10 minutes idle.

Omit `shares` (or set it to `null`) to keep the legacy fixed mount list and its
`glusterfs-shared` toggle. Set `shares = {};` to select no shares. A non-null set
of shares does not add any legacy mounts.

After activation, access the path as your normal user and run
`findmnt --mountpoint /mnt/projects -t nfs,nfs4`. If the mount fails, run
`journalctl -b -u mnt-projects.mount`. Check connectivity and the server's export
rules before changing mount options.
