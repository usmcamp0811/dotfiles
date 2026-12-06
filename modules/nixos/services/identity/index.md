# Guide

* [Identity service modules](README.md) - Authentication, directories, PKI, and secret or key delivery. Put intrusion detection and auditing in Security.

# Subdirectories

* [ldap-client](ldap-client/README.md) - This module provides LDAP client support for NixOS.
* [user-secrets](user-secrets/README.md) - Renders per-user secrets from Vault into /var/lib/vault/users/<user>, re-fetches them on every switch, and deletes ones no longer configured.
* [vault](vault/README.md) - This module simplifies the configuration and management of HashiCorp Vault on NixOS.
* [vault-agent](vault-agent/README.md) - This guide will walk you through the process of securely providing secrets to a NixOS system using Hashicorp Vault.
