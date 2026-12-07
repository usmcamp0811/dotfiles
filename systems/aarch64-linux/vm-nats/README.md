---
type: Host
title: vm-nats — NATS with JetStream MicroVM example
description: An aarch64 MicroVM running NATS with JetStream through fmf.services.data.nats, with its TLS certificate and user passwords from Vault and its JetStream storage on a host share.
resource: ./default.nix
tags: [vm-nats, microvm, arm64, nats, jetstream, example]
---

# vm-nats

An example aarch64 MicroVM for [`fmf.services.data.nats`](../../../modules/nixos/services/data/nats/README.md):
NATS on port 4222 (TLS and a password required) with JetStream (1G memory, 20G file).

- `host.nix`: the identity record. It is standby here (no `placement.runsOn`); place it on an
  aarch64 hypervisor that has a host record and run `fleet`.
- `storage.nix`: a read-only host store and one share, `jetstream`, mounted at `/var/lib/nats`.
- `default.nix`: the guest. Add your SSH keys to `users.users.admin.openssh.authorizedKeys.keys`.

Before the first start, set up Vault as in the module README, and put the VM's AppRole `role-id` and
`secret-id` in its vault-agent share on the hypervisor (`/persist/system/var/lib/vault/vm-nats/`).
