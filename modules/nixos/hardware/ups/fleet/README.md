---
type: NixOS Module
title: UPS fleet - clean shutdown of many hosts on a power failure
description: fmf.hardware.ups.fleet turns one shared power map (which UPS powers which host) into Network UPS Tools configuration on every host - upsd on the host with the USB cable, upsmon everywhere, a timed shutdown, UPS power-off and restart, and webhook alerts.
resource: ./default.nix
tags: [hardware, ups, nut, power, shutdown]
---

# UPS fleet

`fmf.hardware.ups.fleet` shuts hosts down cleanly when the mains fails, and lets them start again by
themselves when the power returns. It uses Network UPS Tools (NUT), through the stock NixOS
`power.ups` module. It adds no daemon of its own.

You write **one power map** and import it on every host. Each host reads the map, finds its own
role, and configures itself. A host that is not in the map is not affected.

## How it works

```text
           USB                      LAN (TCP 3493)
  UPS ───────────── monitoring host ◄──────────────── other hosts on that UPS
                    driver + upsd                     upsmon (secondary)
                    upsmon (primary)
```

1. The UPS goes on battery. Every host on it gets the `ONBATT` event from upsmon.
2. Each host starts a timer of `policy.onBatteryGrace` seconds (`upssched`). If the power comes back
   first, the timer is cancelled and nothing happens.
3. When the timer expires, the host runs `upsmon -c fsd`:
   - On the **monitoring host**, this sets the forced-shutdown flag (FSD) on the UPS. Every other host
     on that UPS sees it within a few seconds and shuts down too, even if its own timer has not run out.
   - On any **other host**, it shuts down only that host.
4. The monitoring host waits `policy.primaryWait` seconds so the others can finish, then powers off.
5. With `policy.killPower`, the last step of the monitoring host's shutdown tells the UPS to switch off
   its outlets. The UPS switches them on again when the mains returns. Hosts whose BIOS is set to
   "power on after AC loss" then boot by themselves.

The UPS can also signal low battery earlier than the timer. With `policy.minRuntime` (or
`minCharge`), the driver declares low battery at that level, and every host on the UPS shuts down at
once. If a host loses contact with upsd while the UPS was on battery, upsmon treats the UPS as
critical and shuts that host down too.

Each step posts a message (step 1, the shutdown, the return of power, and "back up" after the next
boot). The monitoring host posts the UPS events once for all of its hosts.

## Roles

| The map says | The host runs | `power.ups.mode` |
|---|---|---|
| `upses.<u>.monitoredBy = <host>` | driver + upsd for `<u>`, listening on `127.0.0.1` and `upses.<u>.address`; upsmon **primary**; firewall port open | `netserver` |
| `hosts.<host>.ups = <u>`, and the host does not monitor `<u>` | upsmon **secondary**, logs in to `<u>`'s monitoring host | `netclient` |
| neither | nothing | (module inactive) |

A host that monitors exactly one UPS and is not in `hosts` is assumed to be powered by that UPS.
A host can monitor a UPS that does not power it (for example, a UPS for monitors only). Its events are
then reported, but it never shuts that host down, and kill-power is never sent to it.

## Example

```nix
# network/power.nix in the downstream flake, imported on every host
{...}: {
  fmf.hardware.ups.fleet = {
    upses = {
      ups-a = { monitoredBy = "server1"; address = "192.168.50.10"; vendorId = "0764"; productId = "0601"; };
    };
    hosts = {
      server1.ups = "ups-a";
      server2.ups = "ups-a";
    };
    policy = { onBatteryGrace = 120; minRuntime = 420; primaryWait = 120; killPower = true; };
    notify.webhook.enable = true;
  };
}
```

Use IP addresses, not names, for `address`: DNS may be the first service to fail in an outage.

## Options

All options are under `fmf.hardware.ups.fleet`.

| Option | Default | Meaning |
|---|---|---|
| `upses.<name>.monitoredBy` | required | Host with the UPS's USB cable |
| `upses.<name>.address` | required | That host's IP; upsd listens on it, other hosts connect to it |
| `upses.<name>.upsdPort` | `3493` | upsd TCP port |
| `upses.<name>.vendorId` / `productId` | `null` | USB IDs (`lsusb`); needed to pick a device when a host has several |
| `upses.<name>.serial` | `null` | USB serial, for two UPSes with the same IDs on one host |
| `upses.<name>.driver` / `device` | `usbhid-ups` / `auto` | NUT driver and port |
| `upses.<name>.directives` | `[]` | Extra `ups.conf` lines |
| `upses.<name>.killPower` | `null` | Overrides `policy.killPower` for this UPS |
| `hosts.<host>.ups` | required | The UPS that powers the host |
| `hosts.<host>.onBatteryGrace` | `null` | Overrides `policy.onBatteryGrace` for this host |
| `policy.onBatteryGrace` | `120` | Seconds on battery before shutdown |
| `policy.minRuntime` | `null` | Low battery when estimated runtime (s) is below this |
| `policy.minCharge` | `null` | Low battery when charge (%) is below this |
| `policy.primaryWait` | `120` | Seconds the monitoring host waits for the others before it powers off |
| `policy.killPower` | `false` | Switch the UPS outlets off at the end of the shutdown |
| `stateDir` | `/var/lib/ups-fleet` | Local copy of the secrets, and the shutdown marker. **Persist it on impermanent hosts.** |
| `secrets.source` | `"vault"` | `vault` or `files` |
| `secrets.vault.pathPrefix` | `secret/campground/ups` | Reads `<prefix>/primary`, `<prefix>/secondary` (field `password`) and `<prefix>/notify` (field `webhook_url`) |
| `secrets.{primary,secondary}PasswordFile`, `webhookUrlFile` | `null` | With `source = "files"` |
| `notify.webhook.enable` | `false` | Post to a Mattermost/Slack incoming webhook |
| `notify.extraCommand` | `""` | Shell run for every message, with `UPS_FLEET_HOST` and `UPS_FLEET_MESSAGE` set (e.g. send an email) |

Choose `primaryWait` longer than the slowest host's shutdown (stopping VMs, exporting pools). Choose
`onBatteryGrace + primaryWait` well below the UPS's runtime: `battery.runtime` in `upsc <ups>@<host>`.

## Secrets

There are two upsd logins: `fleet-primary` (used only by the monitoring host, on loopback) and
`fleet-secondary` (used by every other host). There is one optional webhook URL.

With `secrets.source = "vault"`, a vault-agent oneshot (`ups-fleet-secrets`) copies the rendered
values to `stateDir/secrets/`. NUT reads only that copy. When Vault is down at boot, the shutdown
machinery still starts, with the last good copy. On the first boot of a new host there is no copy
yet; upsd and upsmon retry every 15 s until the oneshot has run.

## Files and units

| What | Where |
|---|---|
| Generated NUT configuration | `/etc/nut/{ups.conf,upsd.conf,upssched.conf}`, `/run/nut/{upsmon.conf,upsd.users}` |
| Services | `upsdrv`, `upsd` (monitoring host only), `upsmon`, `ups-fleet-secrets`, `ups-fleet-fsd` (+ `.path`), `ups-fleet-boot-report`, `ups-killpower` |
| upssched pipe and the shutdown request | `/run/ups-fleet/` |
| Marker of a power shutdown | `stateDir/power-shutdown` (removed by `ups-fleet-boot-report`) |
| Messages | journal tag `ups-fleet`, plus the webhook |

Why the request file: `upssched` runs as the unprivileged `nutmon` user. It only creates
`/run/ups-fleet/fsd-request`. The root unit `ups-fleet-fsd`, started by a path unit, runs `upsmon -c fsd`.

## Checking a host

```bash
systemctl status upsd upsdrv upsmon --no-pager          # upsd/upsdrv exist only on a monitoring host
upsc <ups>@<monitoring-host-ip> ups.status               # OL = on line, OB = on battery
upsc <ups>@<monitoring-host-ip> battery.runtime          # seconds
upsc -c <ups>@<monitoring-host-ip>                       # clients logged in (all hosts on that UPS)
sudo upsmon -c reload                                    # works only if upsmon is running and reachable
journalctl -t ups-fleet -t upsmon -t upssched -b --no-pager
```

On the monitoring host, `upsc -c` must list every host on that UPS. A host that is missing will not
receive FSD.

## Testing safely

- **Without a power cut:** check that `upsc -c` lists every host, and that `upsmon` on each host
  logs `Communications with UPS ... established`.
- **Short cut:** pull the UPS's **mains** plug for less than `onBatteryGrace` seconds, then put it back.
  Expect an "on battery" message, then "power restored", and no shutdown.
- **Full test:** only in a maintenance window. Pull the mains plug and leave it out. Expect every host
  on the UPS to shut down, the UPS to switch its outlets off (with killPower), and everything to come
  back when you plug it in. Do this once per UPS model: some UPSes do not restart their outlets when
  the mains was already back at the moment they were told to switch off.

Never pull the USB cable to test: a lost connection is not a power failure.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `upsd` fails, `can't bind ... Cannot assign requested address` | `upses.<u>.address` is not an address of the monitoring host. Fix the map. upsd retries every 15 s. |
| `upsmon`: `Login on UPS ... failed - got [ACCESS-DENIED]` | Passwords differ, or `stateDir/secrets/*-password` is missing. Run `systemctl start ups-fleet-secrets` and read its journal. |
| `upsmon`: `UPS ... is unavailable` / `COMMBAD` on a secondary | Firewall, wrong `address`, or upsd down on the monitoring host. Test with `upsc <ups>@<address>` from the secondary. |
| `Can't connect to UPS [<u>]` in upsd | The driver is not running. `systemctl status upsdrv`; check `lsusb` and the vendor/product IDs. |
| Driver log: `OL+DISCHRG state` | CyberPower firmware quirk, while the mains returns or is unstable. Harmless. Add `onlinedischarge_calibration` to `directives` if it repeats. |
| No webhook messages | Check `journalctl -t ups-fleet`: `webhook URL file ... missing`, or `webhook post failed`. Posting is best effort and never blocks a shutdown. |
| A host did not come back after power returned | BIOS/iDRAC "AC power recovery" is not On, or the UPS did not restart its outlets (see Testing). |

To stop the automatic shutdown on one host during maintenance: `sudo systemctl stop upsmon`.
It starts again on the next boot or deploy. To remove it for good, delete the host from `hosts`.

## Relation to `fmf.hardware.ups.cp1500`

`cp1500` is the older, single-host monitoring module with script hooks and no shutdown. A host cannot
use both (an assertion checks this). Use `fleet` for shutdown and alerts.
