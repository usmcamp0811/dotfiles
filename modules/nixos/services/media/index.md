# Guide

* [Media service modules](README.md) - Media libraries and playback, home automation, and camera recording. Put team collaboration in Productivity.

# Subdirectories

* [frigate](frigate/README.md) - Runs the NixOS Frigate NVR service with RTSP cameras declared in Nix, camera passwords from Vault through a Vault Agent sidecar, and optional storage outside /var/lib/frigate.
* [frigate-event-recorder](frigate-event-recorder/README.md) - Stores every Frigate tracked object (label, camera, time, direction, speed, license plate) from a NATS JetStream stream in a local PostgreSQL database, with plate-free reporting views for dashboards.
* [home-assistant](home-assistant/README.md) - Runs the NixOS Home Assistant Core service, using fmf's usual enable/options wrapper and optional Vault Agent AppRole sidecar.
* [immich](immich/README.md) - Wraps the upstream services.immich NixOS module with Postgres (via fmf.services.databases.postgresql), Redis and machine learning defaults.
* [nostalgex](nostalgex/README.md) - Serves the Nostalgex web tuner, a retro cable-TV channel guide for a Plex, Jellyfin or Emby library, with Nginx.
