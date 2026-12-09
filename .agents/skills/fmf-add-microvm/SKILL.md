---
name: fmf-add-microvm
description: Add a MicroVM (vm-<name>) to a hypervisor with fmf.host records and fleet - default.nix, host.nix, storage.nix, running fleet, reviewing network/generated, Vault credentials, and deploying the hypervisor. Use when asked to add a VM, MicroVM, or guest, or to set up a host as a hypervisor.
---

# Add a MicroVM

Sources of truth: [MicroVMs from records](../../../docs/FLEET-TUTORIAL-VMS.md) (full file templates), [Fleet runbook: Add a MicroVM](../../../docs/FLEET-RUNBOOK.md#add-a-microvm), [host record reference](../../../modules/nixos/system/host/README.md). Working examples in this repo: `systems/x86_64-linux/vm-*/` (for example `vm-agent`).

`fleet` means `nix run -j0 .#fleet --` in fmf, and `nix run -j0 --inputs-from . fmf#fleet --` in a downstream flake.

## Ask first

VM name, hypervisor (`placement.runsOn`), zone, services, vCPU and memory, folders to keep, whether it reads Vault secrets, and whether it may restart on deploy.

## Steps

1. Pick a free `ip` in the zone, **outside the DHCP pool** (see `network/zones.nix`), and a unique MAC `02:00:00:00:00:XX`. Check existing records and `network/generated/leases.nix`; `fleet` also rejects duplicates.
2. Create `systems/x86_64-linux/vm-<name>/` with three files, copied from the [tutorial](../../../docs/FLEET-TUTORIAL-VMS.md#step-2-write-the-first-vm) or the nearest existing `vm-*`:
   - `default.nix`: boot loaders `lib.mkForce false`, `microvm.{hypervisor,vcpu,mem,socket}` (`mem = 2047`, not 2048: QEMU bug), store optimisation off, `fmf.user`, the services, `system.stateVersion`. **No** `microvm.shares`, `writableStoreOverlay`, `microvm.interfaces` or network settings.
   - `host.nix`: `kind = "microvm"`, `placement.runsOn`, `network.derive = true`, the interface. Add `boot.after = ["vm-vault"]` if it uses vault-agent on the same hypervisor as the Vault VM. Custom resolvers go in `fmf.host.network.dns`, not `networking.nameservers`.
   - `storage.nix`: `derive = true`, `standardShares.rootPassword = false` unless it uses `fmf.system.passwds`, one `storage.<name>.mountPoint` per kept folder. `nixStore` defaults to `"persistent"`.
3. `restartIfChanged`: leave unset for a VM that must never restart by itself (always for the Vault VM: restart seals Vault). Set `true` for ordinary VMs that should pick up changes on deploy.
4. If the hypervisor is new, give it `host.nix`, `attachment.nix` (`hypervisor.networks.<zone>.bridge`, `tapRules = true`) and `microvm.host.enable = true` per [step 1 of the tutorial](../../../docs/FLEET-TUTORIAL-VMS.md#step-1-describe-the-hypervisor). Never combine `tapRules = true` with a hand-written `vm-*` tap glob. Bridge changes can cut off access: deploy from a console.
5. Add a host `README.md` (OKF `type: Host`) and index it with [fmf-okf-docs](../fmf-okf-docs/SKILL.md).

## Fleet loop

```bash
git add systems/x86_64-linux/vm-<name>
fleet                          # refuses to write while records have errors
git diff network/generated     # exactly what changes on the network
fleet --check                  # "fleet: up to date"
```

Never edit `network/generated/`. Never put a recorded host in a hand-kept lease file. Commit the records **and** the generated files together. Errors and warnings: [Fleet troubleshooting](../../../docs/FLEET-TROUBLESHOOTING.md).

## Verify without booting

```bash
nix eval --json .#nixosConfigurations.vm-<name>.config.microvm.shares \
  --apply 'l: map (s: s.tag + "  " + s.source + "  ->  " + s.mountPoint) l'
nix eval --json '.#nixosConfigurations.vm-<name>.config.systemd.network.networks."20-lan0"' \
  --apply 'n: { inherit (n) address gateway; }'
nix eval --raw .#nixosConfigurations.<hypervisor>.config.system.build.toplevel.drvPath
```

Expect the standard shares (`ro-store`, `rw-store`, `ssh-host-keys`, plus `vault-agent` if used) followed by your storage entries. More guest checks: [Verifying a guest without booting it](../../../docs/MICROVM-TROUBLESHOOTING.md#verifying-a-guest-without-booting-it).

## Operator steps (give these; do not run them)

1. If it uses vault-agent: follow [fmf-vault-access](../fmf-vault-access/SKILL.md). Credentials go in `/persist/system/var/lib/vault/vm-<name>/` on the **hypervisor**; the hypervisor creates the directory, not the files.
2. Deploy the hypervisor, then `sudo systemctl start microvm@vm-<name>` if it did not start. Check `journalctl -u microvm@vm-<name> -e`.
3. Deploy the router and DNS server so the lease, name and any forwards exist.

Boot failures (emergency mode, stale store overlay, NetworkManager taking the NIC): [MicroVM troubleshooting](../../../docs/MICROVM-TROUBLESHOOTING.md). Other fleet changes (move, retire, park, change address): [fmf-fleet-operations](../fmf-fleet-operations/SKILL.md).
