---
name: fmf-fleet-operations
description: Change existing fmf.host fleet records - change an IP or MAC, open or close a port forward, add a device lease, add a zone or VLAN, park (standby), move or retire a MicroVM, convert a hand-written VM, enable tap rules, and update fmf. Use for any edit to host.nix, storage.nix, attachment.nix, network/zones.nix or network/devices.
---

# Fleet operations

Source of truth: [Fleet runbook](../../../docs/FLEET-RUNBOOK.md). Errors: [Fleet troubleshooting](../../../docs/FLEET-TROUBLESHOOTING.md). Copy-paste records: [Fleet examples](../../../docs/FLEET-EXAMPLES.md). Design: [Host model](../../../docs/HOST-MODEL.md). New VM: [fmf-add-microvm](../fmf-add-microvm/SKILL.md).

`fleet` means `nix run -j0 .#fleet --` in fmf, and `nix run -j0 --inputs-from . fmf#fleet --` downstream.

## Every change

1. Edit the record; `git add` new files.
2. Run `fleet`. Fix the record it names; never edit `network/generated/`.
3. Read `git diff network/generated`. If it is larger than the change implies, stop and explain why.
4. `fleet --check` must print `fleet: up to date`. Commit the record and generated files together.
5. Tell the operator which machines to deploy. The table below is a summary; the runbook section is authoritative.

| Job | Runbook section | Deploy |
| --- | --- | --- |
| Change IP or MAC | [Change an address or MAC](../../../docs/FLEET-RUNBOOK.md#change-an-address-or-mac) | Router; also the machine itself if `static = true` or `network.derive`; hypervisor and VM for a VM MAC |
| Open or close a port | [Open or close a port](../../../docs/FLEET-RUNBOOK.md#open-or-close-a-port) (`fmf.host.expose`) | Router |
| Device without a record | [Add or change a device](../../../docs/FLEET-RUNBOOK.md#add-or-change-a-device-a-machine-with-no-record) | Router and DNS |
| New zone or VLAN | [Add a network zone or VLAN](../../../docs/FLEET-RUNBOOK.md#add-a-network-zone-or-vlan) | Router (VLAN created by the router module), hypervisors with `attachment.nix` entries |
| Park a VM | [Park a VM](../../../docs/FLEET-RUNBOOK.md#park-a-vm-standby-and-bring-it-back) | Hypervisor |
| Move a VM | [Move a MicroVM](../../../docs/FLEET-RUNBOOK.md#move-a-microvm-to-another-hypervisor) | Old hypervisor, then new |
| Retire a host | [Retire a host](../../../docs/FLEET-RUNBOOK.md#retire-a-host) | Router, DNS, hypervisor; Vault role per [fmf-vault-access](../fmf-vault-access/SKILL.md) |
| Convert a hand-written VM | [Convert an existing hand-written VM](../../../docs/FLEET-RUNBOOK.md#convert-an-existing-hand-written-vm) | Hypervisor (the VM restarts) |
| Generated tap rules | [Turn on generated tap rules](../../../docs/FLEET-RUNBOOK.md#turn-on-generated-tap-rules) | Hypervisor |

## Hazards

- **Moving a VM:** stop it on the old hypervisor before starting it on the new one (same MAC twice breaks both), and copy `/persist/vm-data/vm-<name>`, `/persist/vm-stores/vm-<name>` and the Vault directory first. These are operator steps on hosts you cannot reach.
- **Converting a VM:** capture `microvm.shares`, `writableStoreOverlay` and the hypervisor's `tmpfiles` rules **before** editing, and compare the shares as a set afterwards. Use `createDirectory = false` or `placement.hostDirectories = "external"` for directories that already hold data. Do one VM at a time.
- **Retiring:** any record still naming the host in `boot.after` or `placement.runsOn` becomes an error. Fix those rather than deleting the check.
- **Address of the gateway or a DHCP server:** do it from a console that does not depend on the old address.
- **Updating fmf:** after `nix flake update fmf`, a non-empty `network/generated` diff is a rule change in fmf. Read it and the [log](../../../docs/log.md) before committing.

Roll back with `git revert` of the commit (record and generated files together), then deploy the same machines.
