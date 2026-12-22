---
type: NixOS Module
title: fmf.services.productivity.dawarich
description: Runs Dawarich, a self-hosted location history service, with local PostGIS, Redis and nginx, on one TCP port for a reverse proxy.
resource: ./default.nix
tags: [services, dawarich, location]
---

# fmf.services.productivity.dawarich

[Dawarich](https://dawarich.app/) stores and shows your location history. It
replaces Google Maps Timeline. Phone apps such as the Dawarich app, OwnTracks
and Overland send points to it.

This module wraps the upstream nixpkgs module `services.dawarich`
(`nixos/modules/services/web-apps/dawarich.nix`). It turns on the upstream
local PostgreSQL (with PostGIS), Redis and nginx, and it makes nginx listen
on one TCP port. A reverse proxy, such as Traefik, terminates TLS in front of
it.

## Use it

```nix
fmf.services.productivity.dawarich = {
  enable = true;
  domain = "dawarich.example.com";
  extraDomains = ["dawarich.lan.example.com"]; # optional second name
  openFirewall = true;                          # reverse proxy on another host
};
```

Then point the reverse proxy at `http://<host>:8484` (the `port` option).
Forward websockets. fmf's `lib.fmf.lookupServiceEndpoint` finds the host and
port by the service name `dawarich`.

| Option | Default | Meaning |
| --- | --- | --- |
| `domain` | none (required) | Main domain. Dawarich builds links with it. |
| `extraDomains` | `[]` | More domains for the same instance. |
| `port` | `8484` | nginx port on all addresses. |
| `openFirewall` | `false` | Open `port` in the firewall. |

Other settings stay on the upstream module. Set `services.dawarich.*`
directly, for example `services.dawarich.smtp` for email or
`services.dawarich.sidekiqThreads`.

## State and secrets

| Path | Contents |
| --- | --- |
| `/var/lib/dawarich` | Imports, exports and `secrets/` |
| `/var/lib/dawarich/secrets/secret-key-base` | Rails secret key base. Created on first start. |
| `/var/lib/dawarich/secrets/archive-encryption-key` | Key for archived points. Created on first start. |
| `/var/lib/postgresql` | The `dawarich` PostGIS database |
| `/var/lib/redis-dawarich` | Redis job queue. It holds no data that you must keep. |

Keep `/var/lib/dawarich` and `/var/lib/postgresql` on persistent storage. If
you lose the secret files, the existing sessions and the archived points
cannot be decrypted.

This module does not dump the database. On the host, turn on
`services.postgresqlBackup` with `databases = ["dawarich"]`, or use
`fmf.services.databases.postgresql.backupEnable`.

## First login

Upstream creates a demo user on the first start: `demo@dawarich.app` with the
password `password`. Log in, create your own admin user, then delete the demo
user or change its password at once.

## Check it

On the host:

```bash
systemctl status dawarich.target dawarich-web.service dawarich-sidekiq-all.service \
  dawarich-init-db.service redis-dawarich.service postgresql.service nginx.service --no-pager
curl -fsS -H 'Host: <domain>' http://127.0.0.1:8484/api/v1/health
```

The health request returns JSON with `"status":"ok"`.

## Troubleshooting

- **HTTP 403 "Blocked hosts"**: the request's `Host` is not `domain` or in
  `extraDomains`. Add the name, or make the reverse proxy keep the original
  `Host` header.
- **`dawarich-init-db` failed**: read `journalctl -u dawarich-init-db -e`. It
  runs the migrations and needs PostgreSQL and Redis to run first.
- **Web unit restarts in a loop**: read `journalctl -u dawarich-web -e`.
  Usually the database is not ready, or the secrets directory is not
  writable by the `dawarich` user.
- **Live map does not update**: the reverse proxy does not forward
  websockets.

## Upgrades and rollback

The package comes from the fmf `nixpkgs` input. `dawarich-init-db` runs the
database migrations on each start. A NixOS rollback does not undo the
migrations. Before a large upgrade, read the
[Dawarich release notes](https://github.com/Freika/dawarich/releases) and
make sure that a recent database dump exists.
