---
name: fmf-netbird-standalone
description: Deploy or troubleshoot the standalone NetBird MicroVM, TCP/443 relay, one-time owner bootstrap, and OpenTofu network policies. Use for NetBird outside Kubernetes or as a WireGuard fallback.
---

# Standalone NetBird

Follow the [module runbook](../../../modules/nixos/services/networking/netbird-standalone/README.md)
and the downstream site's deployment and OpenTofu runbooks. Follow
[fmf-add-microvm](../fmf-add-microvm/SKILL.md) for guest placement and fleet generation.

1. Inventory the current VPN and HTTPS paths. Keep any break-glass VPN unchanged;
   do not migrate legacy NetBird state or redirect DNS unless explicitly requested.
2. Configure the combined service and private state. Proxy only the required
   gRPC, HTTP and relay paths. Keep first-owner setup private. Check the proxy
   and direct STUN port independently, and never publish protected LAN services.
3. Hand off one-time setup to the operator. Do not handle live passwords, PATs,
   enrollment keys, Vault credentials or OpenTofu state. Verify the default broad
   policy is absent or disabled before enrollment.
4. Describe the external OIDC connector, routes, split DNS and narrow policies in
   OpenTofu. Verify external login and owner handoff before disabling local auth.
   Validate locally,
   review a plan, and apply only with explicit authorization. Verify effective
   access from both a permitted and a nonpermitted peer.
5. Test the relay with direct UDP unavailable on a network you control, then
   test a real destination. Verify the independent break-glass VPN separately.
   Keep backups and document recovery without resetting the NetBird database.
