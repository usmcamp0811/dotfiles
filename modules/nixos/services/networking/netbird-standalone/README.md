---
type: NixOS Module
title: fmf.services.networking.netbird-standalone
description: Run the combined NetBird control plane and relay with an OIDC identity broker and SQLite.
resource: ./default.nix
---

# Standalone NetBird

Use this instead of FMF's legacy split NetBird server for a new non-Kubernetes
installation. It runs `pkgs.netbird-combined` under systemd. It does not start a
dashboard, enroll peers, or grant network access.

The combined server uses its embedded OIDC broker even when Authentik handles
human sign-ins. Keep `server.auth.issuer` on the NetBird `/oauth2` endpoint and
register Authentik as a Generic OIDC connector through the NetBird API or OpenTofu.
See [NetBird’s Authentik guide](https://docs.netbird.io/selfhosted/identity-providers/authentik).

```nix
fmf.services.networking.netbird-standalone = {
  enable = true;
  domain = "netbird.example.com";
};
```

The default backend is `127.0.0.1:8081`. For a separate proxy, bind explicitly
to a private address, restrict that port to the proxy in the guest firewall,
and set `trustedProxies` to the proxy's source CIDR. Proxy native signal and
management gRPC to h2c and API, OAuth, and relay/WebSocket traffic to HTTP as in
the [upstream proxy guide](https://docs.netbird.io/selfhosted/external-reverse-proxy).
Keep `/api/setup` private, including trailing-slash variants, while allowing
authenticated `/api/setup-keys`. Do not expose backend, metrics, or health ports.
Forward UDP/3478 only if using embedded STUN for direct connections; the relay
uses TCP/443 through the proxy.

Server SQLite files and encryption keys live together in `/var/lib/netbird-server`.
The service generates keys once at first start and renders its private runtime
config in `/run/netbird-server`; no keys are evaluated by Nix. Back up the complete
state directory with the service stopped (or use a consistent filesystem snapshot).
Restore the state and keys together, with the service stopped, then verify peer and
policy inventory before restarting enrollment. Do not reset a database to fix a
proxy or relay problem.

## Bootstrap a fresh account

The initial local owner is required by the combined server before it can accept
an external identity provider. Use this owner to obtain bootstrap API access,
not for everyday login. Do not set `disableLocalAuth` on an empty database.

Run as the operator **on the NetBird server**, with Bash, `curl` and `jq`.
Replace `backend`, `email`, and `name` with the private backend URL and owner details.
Verify that public HTTPS does not route `/api/setup` before proceeding.

```bash
set +x
set -euo pipefail
umask 077
backend=http://127.0.0.1:8081
email=admin@example.com
name='NetBird administrator'
work=$(mktemp -d)
trap 'rm -rf -- "$work"; unset password' EXIT
curl -fsS "$backend/api/instance" | jq -e '.setup_required == true'
read -r -s -p 'NetBird owner password: ' password
printf '\n' >&2
printf '%s' "$password" |
  jq -Rs --arg email "$email" --arg name "$name" \
    '{email:$email,name:$name,password:.,create_pat:true,pat_expire_in:1}' |
  curl -fsS "$backend/api/setup" -H 'Content-Type: application/json' --data-binary @- |
  jq -er '.personal_access_token' > "$work/pat"
unset password
printf 'Authorization: Token %s\n' "$(<"$work/pat")" > "$work/auth"
curl -fsS "$backend/api/policies" -H "@$work/auth" > "$work/policies.json"
jq -r '.[] | select(.name == "Default" and .enabled == true) | .id' "$work/policies.json" |
  while IFS= read -r id; do curl -fsS -X DELETE -H "@$work/auth" "$backend/api/policies/$id" >/dev/null; done
curl -fsS "$backend/api/policies" -H "@$work/auth" | jq -e 'all(.[]; .enabled != true)'
```

The last check is for a fresh account: no policies should be enabled before
the narrow OpenTofu policies are applied. If it fails, stop and review the
policy list; never enroll peers under `Default` (`All → All`). If setup succeeded
but a later step failed, do not reset the database. Recover the owner account
and token with the matching [NetBird
bootstrap procedures](https://docs.netbird.io/selfhosted/automated-setup).

In the same private Bash session, use the bootstrap PAT to create a separate
admin service user for OpenTofu. The service user needs network and policy write
access. Do not reuse the owner's bootstrap token for automation.

```bash
service_user=$(curl -fsS "$backend/api/users" -H "@$work/auth" \
  -H 'Content-Type: application/json' \
  --data-binary '{"name":"opentofu","role":"admin","auto_groups":[],"is_service_user":true}' |
  jq -er '.id')
curl -fsS "$backend/api/users/$service_user/tokens" -H "@$work/auth" \
  -H 'Content-Type: application/json' \
  --data-binary '{"name":"opentofu","expires_in":90}' |
  jq -er '.plain_token' > "$work/opentofu.pat"
```

Transfer the service PAT to the operator's approved private secret store before
exiting the bootstrap shell. Record the service-user ID separately and rotate the
PAT before it expires. For rotation, use the same token endpoint with an active
admin PAT, validate the new token, then revoke the old token with
`DELETE /api/users/<service-user-id>/tokens/<old-token-id>`. Revoke or let the
one-day bootstrap PAT expire; it is not needed for normal operations.

## Switch human logins to Authentik

Use the official NetBird provider on the management workstation to apply the
OIDC connector and policies. Keep the owner bootstrap shell open on the server
until the handoff is complete. Protect PATs, the OIDC secret, state, plans and keys.

On an unenrolled test client, run `sudo netbird up --management-url https://netbird.example.com`
with your actual hostname and **without a setup key**. Follow the browser prompt
and choose Authentik. A fresh instance can leave the new user pending approval.
On the server, in the owner bootstrap shell, list the account's users and
identify the Authentik user by email and ID. Do not select the temporary owner
or the OpenTofu service user. Use a distinct email for the temporary owner to
avoid any ambiguity.

```bash
curl -fsS "$backend/api/users" -H "@$work/auth" |
  jq -r '.[] | [.id, .email, .role, .is_blocked] | @tsv'
read -r -p 'Verified Authentik user ID: ' sso_user
curl -fsS "$backend/api/users" -H "@$work/auth" > "$work/users.json"
jq -e --arg id "$sso_user" 'any(.[]; .id == $id and .role == "user")' "$work/users.json"
if jq -e --arg id "$sso_user" 'any(.[]; .id == $id and .is_blocked == true)' "$work/users.json" >/dev/null; then
  curl -fsS -X POST "$backend/api/users/$sso_user/approve" -H "@$work/auth" >/dev/null
fi
curl -fsS -X PUT "$backend/api/users/$sso_user" -H "@$work/auth" \
  -H 'Content-Type: application/json' \
  --data-binary '{"role":"owner","auto_groups":[],"is_blocked":false}' |
  jq -e --arg id "$sso_user" '.id == $id and .role == "owner" and .is_blocked == false'
```

This transfers ownership and clears the recipient's automatic group assignments;
use only for the new owner with no groups to preserve. It demotes the bootstrap
owner to admin. Verify a fresh Authentik login again and confirm the account shows
the new Owner. See the [upstream ownership procedure](https://docs.netbird.io/selfhosted/identity-providers/disable-local-authentication).
Only after that, set `disableLocalAuth = true` in the host configuration and
rebuild. This also turns off first-setup PAT issuance. To recover from an SSO
failure, restore Authentik first; if needed, re-enable local login from the VM
console with a known local credential, or restore the complete known-good state.

Validate public HTTPS, enroll only intended peers, then confirm a relayed
connection and verify both allowed and denied destinations.

For startup errors, run `journalctl -u netbird-server -b` on the guest. For
enrollment or relay errors, check the TLS hostname and Traefik access log before
changing credentials or policy. Revert the proxy route to disable remote access
without destroying state.
