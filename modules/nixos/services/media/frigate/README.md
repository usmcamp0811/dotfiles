---
type: NixOS Module
title: Frigate NVR (fmf.services.media.frigate)
description: Runs the NixOS Frigate NVR service with RTSP cameras declared in Nix, camera passwords from Vault through a Vault Agent sidecar, and optional storage outside /var/lib/frigate.
resource: ./default.nix
tags: [services, frigate, cameras, nvr]
---

# Frigate NVR (`fmf.services.media.frigate`)

Wraps the NixOS `services.frigate` module (Frigate behind its own nginx vhost).
The cameras are declared in Nix and are in Frigate's config on its first start.
Their passwords come from one Vault KV secret, rendered by a Vault Agent sidecar
into Frigate's environment: they never enter the Nix store.

## Quick start

```nix
{
  fmf.services.media.frigate = {
    enable = true;
    openFirewall = true;                      # UI on port 8971
    storageDir = "/persist/cameras/frigate";  # optional; default /var/lib/frigate
    cameras = {
      driveway.host = "192.168.51.174";
      frontdoor.host = "192.168.51.73";
    };
  };
}
```

Put the passwords in Vault, one field per camera (`<camera>_password` by default), from a private
file outside the repository so they stay out of shell history:

```bash
umask 077
$EDITOR /tmp/frigate.json     # {"driveway_password": "...", "frontdoor_password": "..."}
vault kv put secret/campground/frigate @/tmp/frigate.json
rm /tmp/frigate.json
```

Then regenerate the host's Vault policies (`vault-access`, see `docs/VAULT-RUNBOOK.md`): the template
reads `secret/campground/frigate`, so the host gets a new `svc-frigate` policy. Deploy the Vault host, then
the Frigate host.

On first start Frigate creates an `admin` user and prints its password once:

```bash
journalctl -u frigate -b | grep -i password
```

Log in at `http://<host>:8971` and change it.

## Options

All under `fmf.services.media.frigate`.

| Option | Default | Purpose |
| --- | --- | --- |
| `enable` | `false` | Enable Frigate |
| `package` | nixpkgs' `frigate` without fmf's overlays | fmf's taglib override would make `pkgs.frigate` build openvino from source |
| `hostname` | `"frigate"` | nginx `server_name`. Must not be another site's vhost name, or the locations merge into it |
| `port` | `8971` | UI port; Frigate's login applies |
| `openFirewall` | `false` | Open `port` |
| `storageDir` | `/var/lib/frigate` | Database, recordings, clips, exports. Any other path is bind-mounted onto `/var/lib/frigate` |
| `cameras.<name>.host` | required | Camera address |
| `cameras.<name>.port` | `554` | RTSP port |
| `cameras.<name>.username` | `"admin"` | Camera user |
| `cameras.<name>.passwordField` | `"<name>_password"` | Field of the Vault secret |
| `cameras.<name>.recordStream` | `h264Preview_01_main` | Recorded stream (Reolink path) |
| `cameras.<name>.detectStream` | `h264Preview_01_sub` | Detection stream (Reolink path) |
| `cameras.<name>.settings` | `{}` | Extra Frigate camera settings (zones, masks, objects, ...) |
| `retain.continuous` | `0` | Days to keep all footage |
| `retain.motion` | `7` | Days to keep footage with motion |
| `retain.alerts` | `30` | Days to keep alerts |
| `retain.detections` | `14` | Days to keep detections |
| `settings` | `{}` | Extra top-level Frigate settings (detectors, hwaccel, ...) |
| `mqtt.enable` | `false` | Publish events to an MQTT broker; off: Frigate's MQTT is disabled |
| `mqtt.host` | required with `mqtt.enable` | Broker address (must match its TLS certificate) |
| `mqtt.port` | `8883` | Broker port |
| `mqtt.user` | `"frigate"` | MQTT user |
| `mqtt.vault-path` | `vault-path` | KV secret with the MQTT password |
| `mqtt.passwordField` | `"mqtt_password"` | Field of that secret |
| `mqtt.caVaultPath` | `null` | Vault path of the broker's CA (`certificate` field); set: TLS, null: plain MQTT |
| `vault-path` | `secret/campground/frigate` | Logical KV path of the passwords |
| `kvVersion` | `"v2"` | `v1` or `v2` |
| `vault-address`, `role-id`, `secret-id` | the host's `fmf.services.identity.vault-agent.settings.vault` | AppRole login of the sidecar |

Nothing in `settings` or `cameras.<name>.settings` may be a credential: it is written to the Nix store.

## How it works

- **Cameras.** Each camera gets two RTSP inputs: `recordStream` (role `record`) and `detectStream`
  (role `detect`). The URL is `rtsp://<username>:{FRIGATE_<NAME>_PASSWORD}@<host>:<port>/<stream>`;
  Frigate replaces `{FRIGATE_*}` from its environment when it loads the config. Recording and detection
  are on; the detect resolution is probed from the stream. The detector is Frigate's default (CPU).
- **Secrets.** The `frigate` Vault Agent service renders
  `/run/keys/environment/frigate/frigate-cameras.EnvFile` with one `FRIGATE_<NAME>_PASSWORD` per camera
  (URL-encoded, since it goes into the URL). Frigate starts only after the first render and restarts when
  the secret changes. The build-time config check uses dummy values.
- **Storage.** The package fixes Frigate's paths to `/var/lib/frigate` (nginx serves recordings from there
  too). With another `storageDir`, a `nofail` bind mount puts it there; `frigate-storage.service` creates
  the directory first, and Frigate's `StateDirectory` gives it to the `frigate` user on start. If the
  storage is missing, only Frigate stays down; boot and nginx's other sites are unaffected.
- **Disk space.** Frigate deletes the oldest footage when the filesystem under `/var/lib/frigate` runs
  out of space. On ZFS, give the dataset a quota so that means "the quota", not "the whole pool".

## MQTT

With `mqtt.enable`, Frigate publishes its events (`frigate/events`), object counts and camera state to
an MQTT broker. Other programs consume them from there, for example
[`fmf.services.media.frigate-event-recorder`](../frigate-event-recorder/README.md), which stores
every tracked object in PostgreSQL.

```nix
fmf.services.media.frigate.mqtt = {
  enable = true;
  host = "nats.lan.example.com";      # fmf.services.data.nats with mqtt.enable works as the broker
  vault-path = "secret/example/frigate-mqtt";
  passwordField = "password";
  caVaultPath = "nats-pki/cert/ca";   # the broker certificate's CA
};
```

- **Password.** A separate Vault Agent template renders `FRIGATE_MQTT_PASSWORD` into Frigate's
  environment, and the generated `mqtt.password` is `{FRIGATE_MQTT_PASSWORD}`. Use a password without
  quotes or backslashes (`openssl rand -hex 32`); systemd reads it as an EnvironmentFile. Keep it in
  its own secret (`mqtt.vault-path`), so the broker host does not need to read the camera passwords.
- **TLS.** With `caVaultPath`, the sidecar writes the CA to `/tmp/detsys-vault/mqtt-ca.pem` in
  Frigate's private `/tmp` and Frigate verifies the broker against it (`tls_ca_certs`).
- **Vault.** The templates read `mqtt.vault-path` and `caVaultPath`: run `vault-access` and deploy the
  Vault host before the Frigate host.

Check that events arrive (on any host with a broker login), then walk past a camera:

```bash
mosquitto_sub -h nats.lan.example.com -p 8883 --cafile ca.pem -u <user> -P <password> -t 'frigate/events' -v
```

If `journalctl -u frigate` shows the MQTT connection refused as not authorized (CONNACK code 5), the
password is wrong or the broker user may not publish `frigate.>` and subscribe to `frigate.>` and
`frigate`. A TLS or certificate error means the CA does not match or `mqtt.host` is not a name in the
broker's certificate.

## Reolink notes

- RTSP is **off by default** on newer Reolink firmware: enable it in the camera's app or web UI
  (Network > Advanced > Server Settings / Port Settings).
- H.265 models use `h265Preview_01_main` as `recordStream`. Battery cameras have no RTSP.
- If RTSP drops frames, Frigate's docs recommend Reolink's HTTP-FLV stream; set the inputs in
  `cameras.<name>.settings.ffmpeg.inputs` (that replaces the generated list).

## Verification

```bash
systemctl status detsys-vaultAgent-frigate frigate frigate-storage
findmnt /var/lib/frigate                                   # the bind mount, if storageDir is set
sudo journalctl -u frigate -b --no-pager | tail -50
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:5000/api/version   # 200
```

- **`401 Unauthorized` / `method DESCRIBE failed` in the log:** wrong password or user; check the field
  names in Vault match `passwordField` (a missing field renders as `<no value>`).
- **`Connection refused` / timeout:** RTSP disabled on the camera, or the firewall between the host and
  the cameras' network.
- **Vault 403:** the host has no `svc-frigate` policy yet (`vault-access`, deploy the Vault host, restart
  `detsys-vaultAgent-frigate`).
