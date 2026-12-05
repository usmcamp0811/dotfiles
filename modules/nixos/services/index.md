# Changelog

* [Migrate NixOS service options to categorized names](MIGRATION.md) - Old and canonical option paths, compatibility behavior, and the complete NixOS service source relocation map.

# Guide

* [NixOS service module organization](README.md) - Find NixOS service implementations and option paths by category, and migrate from flat option names.

# Subdirectories

* [ai](ai/) - Model inference, model tooling, and vector search. Put batch processing and general-purpose notebooks in Data.
* [data](data/) - Pipelines, streaming, distributed computation, and notebooks. Put general-purpose relational databases in Databases and model-serving tools in AI.
* [databases](databases/) - Relational database servers and their examples. Put vector stores in AI and object or file storage in Storage.
* [development](development/) - Source hosting and CI runners. Put Nix-specific build and cache infrastructure in Nix.
* [identity](identity/) - Authentication, directories, PKI, and secret or key delivery. Put intrusion detection and auditing in Security.
* [media](media/) - Media libraries and playback, home automation, and camera recording. Put team collaboration in Productivity.
* [networking](networking/) - DNS, time, proxies, VPNs, and remote access. Put network inventory and monitoring in Observability.
* [nix](nix/) - Nix-specific build, store, cache, and fleet infrastructure. Put general-purpose CI runners in Development and runtime orchestration in Virtualization.
* [observability](observability/) - Metrics, logs, uptime, topology, and infrastructure inventory. Put threat detection and security auditing in Security.
* [productivity](productivity/) - Team collaboration, documents, personal workflows, and business applications. Put site publishing and public-facing web utilities in Web.
* [security](security/) - Security auditing, vulnerability scanning, abuse prevention, and threat detection. Put authentication and credentials in Identity; routine monitoring belongs in Observability.
* [storage](storage/) - File and object storage, synchronization, and backups. Put relational engines in Databases and Nix-specific stores and caches in Nix.
* [virtualization](virtualization/) - VMs, containers, cluster orchestration, hosted execution utilities, and remote console hardware. Put Nix caches in Nix and VM health probes in Observability.
* [web](web/) - Site publishing, public-facing web applications, and web utilities. Put reverse proxy infrastructure in Networking and office or team tools in Productivity.
