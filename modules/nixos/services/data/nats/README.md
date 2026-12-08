---
type: NixOS Module
title: NATS with JetStream (fmf.services.data.nats)
description: Runs nats-server with JetStream, a TLS certificate from a Vault PKI role and password users from Vault KV, both delivered by a Vault Agent sidecar and reloaded without a restart.
resource: ./default.nix
tags: [services, nats, jetstream, messaging, vault, pki]
---

# NATS with JetStream (`fmf.services.data.nats`)

Wraps the NixOS `services.nats` module (its user, state directory and hardening) and adds:

- **TLS, required.** One certificate for `hostname` (plus `ipSans`/`altNames`) from the Vault PKI
  role `pki.path`, 72h by default. vault-agent renews it; the unit's reload rebuilds the files and
  sends SIGHUP, so clients stay connected. A renewal whose key does not match its certificate, or
  that no CA from `<mount>/cert/ca` validates, is refused and the old certificate is kept.
- **Users from Vault.** Each `users.<name>` reads its password from the KV secret `vault-path`,
  field `<name>_password` (`passwordField`), and can carry a NATS `permissions` block. The
  authorization block is rendered by vault-agent into the unit's private `/tmp` and appended to
  the config at start and on reload; no password enters the Nix store.
- **JetStream** on `dataDir` with `jetstream.maxMemory` / `jetstream.maxFile` server limits.

The config from Nix is checked with `nats-server -t` at build time (with a throwaway certificate and
placeholder passwords).

## Example

```nix
fmf.services.data.nats = {
  enable = true;
  hostname = "nats.lan.example.com";
  ipSans = ["192.168.50.30"];
  openFirewall = true;
  users = {
    admin = {};
    sensors.permissions = {
      publish.allow = ["sensors.>"];
      subscribe.allow = ["_INBOX.>"];
    };
  };
};
fmf.services.identity.vault-agent = {
  enable = true;
  settings.vault = {
    address = "https://vault.lan.example.com";
    role-id = "/var/lib/vault/vm-nats/role-id";
    secret-id = "/var/lib/vault/vm-nats/secret-id";
  };
};
```

A full MicroVM using it: `systems/aarch64-linux/vm-nats`.

## Vault setup (once)

A dedicated PKI mount, so the CA is one you control and that is valid:

```bash
vault secrets enable -path=nats-pki pki
vault secrets tune -max-lease-ttl=87600h nats-pki
vault write -field=certificate nats-pki/root/generate/internal \
  common_name="nats-ca" key_type=ec key_bits=256 ttl=87600h > nats-ca.pem
vault write nats-pki/roles/nats-server \
  allowed_domains="nats.lan.example.com" allow_bare_domains=true allow_subdomains=false \
  allow_ip_sans=true server_flag=true client_flag=false key_type=ec key_bits=256 max_ttl=720h

# hex: nothing to escape
vault kv put secret/campground/nats admin_password="$(openssl rand -hex 32)"
```

The host's AppRole needs `update` on `nats-pki/issue/nats-server` and `read` on `nats-pki/cert/ca`
and the KV secret. `vault-access` derives exactly that policy from this module's templates
(`svc-nats`); see docs/VAULT-APPROLES.md.

## Clients

Clients must trust the CA (`nats-ca.pem`, or `vault read -field=certificate nats-pki/cert/ca`):

```bash
nats --server tls://nats.lan.example.com:4222 --tlsca nats-ca.pem \
  --user admin --password "$(vault kv get -field=admin_password secret/campground/nats)" account info
```

### Preconfigured `nats` command

On any host where you have a Vault token:

```nix
fmf.services.data.nats.client = {
  enable = true;
  url = "tls://nats.lan.example.com:4222";
  # user = "admin";   # password from vault-path, field <user>_password
};
```

`nats` then runs natscli with the server, user, password and CA filled in: `nats account info`,
`nats stream ls`, `nats pub foo bar`. The password and CA are read from Vault with your own token on
each run (the CA is cached for a day under `$XDG_RUNTIME_DIR`) and passed through natscli's
environment variables, so nothing secret is written to disk or shown in `ps`. Set `NATS_URL`,
`NATS_USER`, `NATS_PASSWORD` or `NATS_CA` (or pass flags) to override any of them.

## Checks on the host

```bash
systemctl status nats detsys-vaultAgent-nats
journalctl -u nats -u detsys-vaultAgent-nats -n 50
```

`<file> has not been rendered by vault-agent` from `nats-prepare` means the sidecar could not log in
or read a secret (check its journal for `permission denied`).
