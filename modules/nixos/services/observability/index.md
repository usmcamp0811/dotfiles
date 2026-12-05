# Guide

* [Observability service modules](README.md) - Metrics, logs, uptime, topology, and infrastructure inventory. Put threat detection and security auditing in Security.

# Subdirectories

* [circuit-breaker](circuit-breaker/README.md) - Runs the Circuit Breaker homelab topology server (natively, no container) and agent, and keeps its map in sync with the NixOS flake that declares the infrastructure.
* [uptime-kuma](uptime-kuma/README.md) - Runs Uptime Kuma and keeps its monitors in sync with Nix - hand-written monitors plus one per enabled Traefik route, added, updated and deleted on deploy.
