# Storage and store layout for vm-nats (fmf.host; spec: docs/HOST-MODEL.md, Phase 3).
{...}: {
  fmf.host = {
    derive = true;
    # Read-only view of the hypervisor's /nix/store: the VM never builds anything itself.
    nixStore = "none";
    # Key-only admin: no root-password hash share.
    standardShares.rootPassword = false;
    storage = {
      # JetStream streams and their metadata. systemd's StateDirectory chowns it to nats at start.
      jetstream = {
        order = 10;
        mountPoint = "/var/lib/nats";
        mode = "0750";
      };
    };
  };
}
