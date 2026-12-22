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
| `oidc.enable` | `false` | Sign in with an OIDC provider. See [Single sign-on](#single-sign-on-oidc). |
| `oidc.issuer` | none | Issuer URL, for example `https://auth.example.com/application/o/dawarich/`. |
| `oidc.providerName` | `"Single sign-on"` | Label of the sign-in button. |
| `smtp.enable` | `false` | Send email with settings from Vault. See [Email](#email-smtp). |
| `vaultPath` | `null` | KV v2 path with the OIDC and SMTP secrets. Required when `oidc` or `smtp` is on. |

Other settings stay on the upstream module. Set `services.dawarich.*`
directly, for example `services.dawarich.sidekiqThreads`. Do not combine
`smtp.enable` with `services.dawarich.smtp`: the Vault values override it.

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

Upstream creates a demo admin user on the first start (`db/seeds.rb`):
`demo@dawarich.app` with the password `safepassword`. Log in, create your own
admin user, then delete the demo user or change its password at once.

Accounts that single sign-on creates are not admins. To make one an admin,
run on the host (`dawarich-rails` comes from the upstream module):

```bash
sudo dawarich-rails runner 'User.find_by!(email: "<your-email>").update!(admin: true)'
```

## Single sign-on (OIDC)

With `oidc.enable`, the sign-in page shows a button for the provider.
Email and password sign-in stays available. Phone apps still use each
user's API key; OIDC does not change them.

Prerequisites: the host runs `fmf.services.identity.vault-agent` with an
AppRole, and you can write to the Vault KV v2 mount.

1. At the provider, create a confidential OAuth2/OIDC client. Set the
   redirect URI to exactly `https://<domain>/users/auth/openid_connect/callback`
   (`domain`, not one of `extraDomains`). In Authentik, the issuer is
   `https://<authentik-host>/application/o/<application-slug>/`.
2. Store the client credentials in Vault. Run on a machine with the `vault`
   CLI and a token that can write the path. `read -rs` keeps the secret out
   of the shell history (bash syntax; in zsh use `read -rs "VAR?prompt"`):

   ```bash
   read -rsp "Client secret: " OIDC_SECRET; echo
   printf '%s' "$OIDC_SECRET" | vault kv put <vault-path> \
     OIDC_CLIENT_ID="<client-id>" OIDC_CLIENT_SECRET=-
   unset OIDC_SECRET
   ```

   `vault kv put` replaces all keys at the path. Use `vault kv patch` to
   change one key.
3. Turn it on:

   ```nix
   fmf.services.productivity.dawarich = {
     vaultPath = "<vault-path>";
     oidc = {
       enable = true;
       issuer = "https://auth.example.com/application/o/dawarich/";
       providerName = "Authentik";
     };
   };
   ```

4. Give the host's AppRole read access to `<vault-path>`. With fmf's
   `vault-access`, the policy is generated from the template; regenerate it
   and apply it to Vault before you deploy the host.
5. Deploy the host. Open `https://<domain>`, choose the provider button
   and sign in.

Dawarich creates an account at the first sign-in of a new identity
(`OIDC_AUTO_REGISTER`, default true). Limit who can sign in with the
provider's application bindings. If an account with the same email already
exists, Dawarich links the identity to it only when the provider sends
`email_verified: true`, and then asks the user to confirm the link. Without
that claim the sign-in fails with an "email not verified" message. (Checked
against the Dawarich 1.23.0 source, `app/services/auth/find_or_create_oauth_user.rb`.)

Sign-in through the provider always returns to `domain`. Start it there:
a sign-in started on an `extraDomains` name loses its session.

## Email (SMTP)

With `smtp.enable`, vault-agent renders the SMTP settings from `vaultPath`
into `dawarich-web` and every `dawarich-sidekiq-*` unit (Sidekiq jobs send
most mail). The Vault keys are the ones `fmf.services.identity.vaultwarden`
uses, so one mail account can serve both:

| Vault key | Dawarich variable |
| --- | --- |
| `SMTP_HOST` | `SMTP_SERVER` |
| `SMTP_PORT` | `SMTP_PORT` |
| `SMTP_USERNAME`, `SMTP_PASSWORD` | same names |
| `SMTP_FROM` | `SMTP_FROM` (the sender address) |
| `SMTP_SECURITY` (optional) | `force_tls`: `SMTP_SSL=true`; `starttls`: `SMTP_STARTTLS=true`; `off`: neither. Missing: TLS on port 465, STARTTLS on other ports. |

To copy the keys from another path without printing them (needs `jq`;
`kv patch` keeps the other keys at the target path):

```bash
vault kv get -format=json <source-path> \
  | jq '.data.data
        | {SMTP_HOST, SMTP_PORT, SMTP_USERNAME, SMTP_PASSWORD, SMTP_FROM, SMTP_SECURITY}
        | with_entries(select(.value != null))' \
  | vault kv patch <vault-path> -
```

Turning on `smtp` adds vault-agent sidecars to the Sidekiq units, so
`vault-access` generates new policies for them: regenerate and apply them
before you deploy. Values are written unquoted into a systemd environment
file; a password with quotes or backslashes needs quoting in Vault.

Check it on the host after a deploy. The rendered files must exist and
contain the expected variable names (this prints names only, not values):

```bash
sudo sh -c 'for f in /run/keys/environment/dawarich-*/smtp.EnvFile; do echo "$f"; cut -d= -f1 "$f"; done'
```

To test delivery, use the "Forgot your password?" link on the sign-in page,
then read `journalctl -u dawarich-sidekiq-all -b | grep -iE 'mail|smtp'`.
`dawarich-rails` does not load the vault-agent files, so it cannot show
these settings.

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
- **Sign-in page only reloads; log shows `HTTP Origin header (https://...)
  didn't match request.base_url (http://...)` and status 422**: Rails thinks
  the request is plain HTTP. The module passes the reverse proxy's
  `X-Forwarded-Proto` through nginx (`$dawarich_forwarded_proto`). Make sure
  the reverse proxy sends `X-Forwarded-Proto: https` (Traefik does by default).
- **No provider button on the sign-in page**: `journalctl -u dawarich-web -b | grep OIDC`.
  `OIDC: Not configured` means the client ID or secret is empty. Check that
  both keys exist (`vault kv get -field=OIDC_CLIENT_ID <vault-path>`) and the
  sidecar: `journalctl -u detsys-vaultAgent-dawarich-web -b`.
- **`dawarich-web` waits and does not start**: its vault-agent sidecar cannot
  read the secret (usually a missing policy or AppRole credentials). See the
  vault-agent README, "Troubleshooting a hung start".
- **Provider error "redirect URI mismatch"**: the URI registered at the
  provider is not exactly `https://<domain>/users/auth/openid_connect/callback`.

## Upgrades and rollback

The package comes from the fmf `nixpkgs` input. `dawarich-init-db` runs the
database migrations on each start. A NixOS rollback does not undo the
migrations. Before a large upgrade, read the
[Dawarich release notes](https://github.com/Freika/dawarich/releases) and
make sure that a recent database dump exists.
