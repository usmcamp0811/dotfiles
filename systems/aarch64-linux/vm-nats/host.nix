# Host record for vm-nats: an example aarch64 MicroVM running NATS with JetStream
# (fmf.services.data.nats). Standby here: to run it, drop `lifecycle`, set placement.runsOn to an
# aarch64 hypervisor that has a host record, then run `fleet`. Spec: docs/HOST-MODEL.md.
{...}: {
  fmf.host = {
    kind = "microvm";
    lifecycle = "standby";
    network = {
      derive = true;
      interfaces.lan = {
        ip = "192.169.1.30";
        mac = "02:00:00:00:00:52";
        zone = "lan";
      };
    };
  };
}
