---
type: NixOS Module
title: Crystal Forge (fmf.services.nix.crystal-forge)
description: Forwards fmf options to the upstream services.crystal-forge module and renders the cache encryption key and agent key from Vault.
resource: ./default.nix
tags: [services, crystal-forge, vault]
status: draft
---

# Crystal Forge

A thin wrapper around the upstream `services.crystal-forge` module (pinned in
`.tack/pins.toml`, input `crystal-forge`). The forwarded options (`server`, `build`,
`client`, `cache`, `deployment`, ...) take the same values as upstream. This module
adds only the Vault delivery of secrets.

## Secrets from Vault

On hosts with a Forge server or builder, the `crystal-forge-setup` Vault Agent renders
the `cache_encryption_key` field of the KV entry at `vault-path` (default
`secret/campground/crystal-forge`, KV v2). The `crystal-forge-setup` oneshot then copies
rendered files from `/tmp/detsys-vault/` to the service paths:

| Rendered file | Copied to | Used by |
| --- | --- | --- |
| `cache-encryption-key` | `/var/lib/crystal-forge/secrets/cache-encryption-key` | server and builders (encrypts stored cache and flake credentials) |
| `<hostname>.key`, only if the host renders it | `/var/lib/crystal-forge-agent/private.key` | agent |

This module does not render `<hostname>.key` itself; a host that wants a Vault agent
key adds that file to the `crystal-forge-setup` Vault Agent service.

Changing `cache_encryption_key` makes every stored credential unreadable
(`failed to decrypt cache secret` in the server journal). Do not rotate it casually.

## Agent key

There are two ways to give an agent its Ed25519 key.

**Provided key (default).** If a host does not set `client.private_key`, this module
sets it to `/var/lib/crystal-forge-agent/private.key`. Something must put the key
there (the copy above, or another mechanism), and its public key must be registered
in Forge. If the file is missing, the agent logs `Cannot derive the agent public key`
and its reports fail.

**Self-generated key.** Set `client.private_key = null`:

```nix
fmf.services.nix.crystal-forge.client = {
  enable = true;
  server_host = "crystal-forge.example.com";
  server_port = 443;
  private_key = null;
};
```

On its first start the agent creates `/var/lib/crystal-forge-agent/agent.key` and
`agent.pub`, the same way an API builder makes its key. The private key never leaves
the host. Persist `/var/lib/crystal-forge-agent` on impermanent hosts, or a reboot
creates a new identity. After the deploy, on the host:

```sh
sudo cat /var/lib/crystal-forge-agent/agent.pub
journalctl -u crystal-forge-agent | grep 'Agent public key'   # logged at every start
```

Register that public key in Forge under the hostname (**Add system**, or **Update Key**
for an existing system). The agent is recognized on its next report; no redeploy is
needed. ATA HQ's `ata-hq-nuc-1` and `ata-hq-strix` use this method.

**Troubleshooting.** If the agent's reports are rejected, compare the key in the Forge
Systems page with the `Agent public key` line in the agent journal. If the host had an
earlier `private.key` registered, it is not used after switching to the
self-generated key; register the new key.
