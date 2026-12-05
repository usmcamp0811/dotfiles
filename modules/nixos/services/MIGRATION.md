---
type: Changelog
title: Migrate NixOS service options to categorized names
description: Old and canonical option paths, compatibility behavior, and the complete NixOS service source relocation map.
tags: [nixos, services, migration]
---

# Migrate NixOS service options to categorized names

NixOS service options move from `fmf.services.<name>` to
`fmf.services.<category>.<directory>`. The category and directory match the
service's source location. Leaf names and values stay the same. Two old names
did not match their directories: `fmf.services.jupyter` becomes
`fmf.services.data.jupyterlab`, and `fmf.services.wgautomesh` becomes
`fmf.services.networking.wg-automesh`. RKVM still uses `fmf.desktop.addons.rkvm`.

## Upgrade a configuration

1. Replace the old prefix in NixOS definitions, `config` and `options` lookups,
   and CLI attribute paths. For nested attrsets, insert the category above the
   service key. For example, change `fmf.services.openssh.enable = true;` to
   `fmf.services.networking.openssh.enable = true;`. Keep the rest of each leaf
   path, such as `authorizedKeys`, as-is.
2. Keep existing public flake imports such as `fmf.nixosModules."services/openssh"`.
   The `nixosModules` export names are unchanged; only direct imports of source
   files need the categorized paths below.
3. Re-evaluate or build your configuration before switching, for example with
   `nix build .#nixosConfigurations.<host>.config.system.build.toplevel` (replace
   `<host>`). Resolve any rename warnings by moving the remaining definitions to
   their canonical paths.

Compatibility uses `lib.mkRenamedOptionModule` for each writable option leaf.
Definitions at old writable leaves are forwarded and warn when used. Old
read-only options remain readable without forwarding definitions. The old service
tree is not a second canonical schema: update consumers that traverse option
trees or look up whole service configurations to use the categorized paths.
Avoid defining the same setting under both names. This migration does not rename
Home Manager options or upstream NixOS options such as `services.openssh`.

## Source and option map

All source paths in the tables are relative to `modules/nixos/services/`, both
before and after the move. The tables cover all 134 `default.nix` modules and
their nine companion Nix files. Option paths are prefixes: append the original
leaf suffix. A row marked **No service options** declares no `fmf.services`
options of its own; it may still configure or use options declared elsewhere.

### `ai`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `chromadb/default.nix` | `ai/chromadb/default.nix` | `fmf.services.chromadb` → `fmf.services.ai.chromadb` |
| `label-studio/default.nix` | `ai/label-studio/default.nix` | `fmf.services.label-studio` → `fmf.services.ai.label-studio` |
| `llama-cpp/default.nix` | `ai/llama-cpp/default.nix` | `fmf.services.llama-cpp` → `fmf.services.ai.llama-cpp` |
| `llama-cpp-client/default.nix` | `ai/llama-cpp-client/default.nix` | `fmf.services.llama-cpp-client` → `fmf.services.ai.llama-cpp-client` |
| `local-ai/default.nix` | `ai/local-ai/default.nix` | `fmf.services.local-ai` → `fmf.services.ai.local-ai` |
| `mlflow/default.nix` | `ai/mlflow/default.nix` | `fmf.services.mlflow` → `fmf.services.ai.mlflow` |
| `nix-ai/default.nix` | `ai/nix-ai/default.nix` | `fmf.services.nix-ai` → `fmf.services.ai.nix-ai` |
| `ollama/default.nix` | `ai/ollama/default.nix` | `fmf.services.ollama` → `fmf.services.ai.ollama` |
| `open-webui/default.nix` | `ai/open-webui/default.nix` | `fmf.services.open-webui` → `fmf.services.ai.open-webui` |
| `opencode-server/default.nix` | `ai/opencode-server/default.nix` | `fmf.services.opencode-server` → `fmf.services.ai.opencode-server` |
| `opencode-server/watchdog.nix` | `ai/opencode-server/watchdog.nix` | **No service options** (helper) |
| `qdrant/default.nix` | `ai/qdrant/default.nix` | `fmf.services.qdrant` → `fmf.services.ai.qdrant` |
| `strata/default.nix` | `ai/strata/default.nix` | `fmf.services.strata` → `fmf.services.ai.strata` |
| `strata-client/default.nix` | `ai/strata-client/default.nix` | `fmf.services.strata-client` → `fmf.services.ai.strata-client` |

### `data`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `airflow/default.nix` | `data/airflow/default.nix` | `fmf.services.airflow` → `fmf.services.data.airflow` |
| `akhq/default.nix` | `data/akhq/default.nix` | `fmf.services.akhq` → `fmf.services.data.akhq` |
| `apache-kafka/default.nix` | `data/apache-kafka/default.nix` | `fmf.services.apache-kafka` → `fmf.services.data.apache-kafka` |
| `hadoop/default.nix` | `data/hadoop/default.nix` | `fmf.services.hadoop` → `fmf.services.data.hadoop` |
| `jupyterlab/default.nix` | `data/jupyterlab/default.nix` | `fmf.services.jupyter` → `fmf.services.data.jupyterlab` |
| `kafka-connect/default.nix` | `data/kafka-connect/default.nix` | `fmf.services.kafka-connect` → `fmf.services.data.kafka-connect` |
| `karapace/default.nix` | `data/karapace/default.nix` | `fmf.services.karapace` → `fmf.services.data.karapace` |
| `spark/default.nix` | `data/spark/default.nix` | `fmf.services.spark` → `fmf.services.data.spark` |
| `zookeeper/default.nix` | `data/zookeeper/default.nix` | `fmf.services.zookeeper` → `fmf.services.data.zookeeper` |

### `databases`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `example_postgresql/default.nix` | `databases/example_postgresql/default.nix` | `fmf.services.example_postgresql` → `fmf.services.databases.example_postgresql` |
| `mysql/default.nix` | `databases/mysql/default.nix` | `fmf.services.mysql` → `fmf.services.databases.mysql` |
| `postgresql/default.nix` | `databases/postgresql/default.nix` | `fmf.services.postgresql` → `fmf.services.databases.postgresql` |

### `development`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `gitea/default.nix` | `development/gitea/default.nix` | `fmf.services.gitea` → `fmf.services.development.gitea` |
| `github-runner/default.nix` | `development/github-runner/default.nix` | `fmf.services.github-runner` → `fmf.services.development.github-runner` |
| `gitlab/default.nix` | `development/gitlab/default.nix` | `fmf.services.gitlab` → `fmf.services.development.gitlab` |
| `gitlab-runner/default.nix` | `development/gitlab-runner/default.nix` | `fmf.services.gitlab-runner` → `fmf.services.development.gitlab-runner` |

### `identity`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `authentik/default.nix` | `identity/authentik/default.nix` | `fmf.services.authentik` → `fmf.services.identity.authentik` |
| `cac/default.nix` | `identity/cac/default.nix` | `fmf.services.cac` → `fmf.services.identity.cac` |
| `cert-manager/default.nix` | `identity/cert-manager/default.nix` | `fmf.services.cert-manager` → `fmf.services.identity.cert-manager` |
| `keycloak/default.nix` | `identity/keycloak/default.nix` | `fmf.services.keycloak` → `fmf.services.identity.keycloak` |
| `ldap-client/default.nix` | `identity/ldap-client/default.nix` | `fmf.services.ldap-client` → `fmf.services.identity.ldap-client` |
| `ldap-server/default.nix` | `identity/ldap-server/default.nix` | `fmf.services.ldap-server` → `fmf.services.identity.ldap-server` |
| `renew-pki/default.nix` | `identity/renew-pki/default.nix` | `fmf.services.renew-pki` → `fmf.services.identity.renew-pki` |
| `secret-service/default.nix` | `identity/secret-service/default.nix` | `fmf.services.secret-service` → `fmf.services.identity.secret-service` |
| `tang/default.nix` | `identity/tang/default.nix` | `fmf.services.tang` → `fmf.services.identity.tang` |
| `user-secrets/default.nix` | `identity/user-secrets/default.nix` | `fmf.services.user-secrets` → `fmf.services.identity.user-secrets` |
| `vault/default.nix` | `identity/vault/default.nix` | `fmf.services.vault` → `fmf.services.identity.vault` |
| `vault-agent/default.nix` | `identity/vault-agent/default.nix` | `fmf.services.vault-agent` → `fmf.services.identity.vault-agent` |
| `vaultwarden/default.nix` | `identity/vaultwarden/default.nix` | `fmf.services.vaultwarden` → `fmf.services.identity.vaultwarden` |
| `zfs-key-server/default.nix` | `identity/zfs-key-server/default.nix` | `fmf.services.zfs-key-server` → `fmf.services.identity.zfs-key-server` |

### `media`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `frigate/default.nix` | `media/frigate/default.nix` | `fmf.services.frigate` → `fmf.services.media.frigate` |
| `funkwhale/default.nix` | `media/funkwhale/default.nix` | `fmf.services.funkwhale` → `fmf.services.media.funkwhale` |
| `home-assistant/default.nix` | `media/home-assistant/default.nix` | `fmf.services.home-assistant` → `fmf.services.media.home-assistant` |
| `immich/default.nix` | `media/immich/default.nix` | `fmf.services.immich` → `fmf.services.media.immich` |
| `jellyfin/default.nix` | `media/jellyfin/default.nix` | `fmf.services.jellyfin` → `fmf.services.media.jellyfin` |
| `navidrome/default.nix` | `media/navidrome/default.nix` | `fmf.services.navidrome` → `fmf.services.media.navidrome` |
| `nostalgex/default.nix` | `media/nostalgex/default.nix` | `fmf.services.nostalgex` → `fmf.services.media.nostalgex` |
| `photoprism/default.nix` | `media/photoprism/default.nix` | `fmf.services.photoprism` → `fmf.services.media.photoprism` |

### `networking`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `adguard/default.nix` | `networking/adguard/default.nix` | `fmf.services.adguard` → `fmf.services.networking.adguard` |
| `coturn/default.nix` | `networking/coturn/default.nix` | `fmf.services.coturn` → `fmf.services.networking.coturn` |
| `dnscrypt-proxy/default.nix` | `networking/dnscrypt-proxy/default.nix` | `fmf.services.dnscrypt-proxy` → `fmf.services.networking.dnscrypt-proxy` |
| `dnsmasq/default.nix` | `networking/dnsmasq/default.nix` | `fmf.services.dnsmasq` → `fmf.services.networking.dnsmasq` |
| `haproxy/default.nix` | `networking/haproxy/default.nix` | `fmf.services.haproxy` → `fmf.services.networking.haproxy` |
| `keepalived/default.nix` | `networking/keepalived/default.nix` | `fmf.services.keepalived` → `fmf.services.networking.keepalived` |
| `netbird/default.nix` | `networking/netbird/default.nix` | `fmf.services.netbird` → `fmf.services.networking.netbird` |
| `netmaker/default.nix` | `networking/netmaker/default.nix` | `fmf.services.netmaker` → `fmf.services.networking.netmaker` |
| `ntp/default.nix` | `networking/ntp/default.nix` | `fmf.services.ntp` → `fmf.services.networking.ntp` |
| `openssh/default.nix` | `networking/openssh/default.nix` | `fmf.services.openssh` → `fmf.services.networking.openssh` |
| `openvpn/default.nix` | `networking/openvpn/default.nix` | `fmf.services.openvpn` → `fmf.services.networking.openvpn` |
| `traefik/default.nix` | `networking/traefik/default.nix` | `fmf.services.traefik` → `fmf.services.networking.traefik` |
| `wg-automesh/default.nix` | `networking/wg-automesh/default.nix` | `fmf.services.wgautomesh` → `fmf.services.networking.wg-automesh` |
| `wg-quick/default.nix` | `networking/wg-quick/default.nix` | `fmf.services.wg-quick` → `fmf.services.networking.wg-quick` |
| `wg-quick/peers.nix` | `networking/wg-quick/peers.nix` | **No service options** (peer data) |
| `wireguard/default.nix` | `networking/wireguard/default.nix` | `fmf.services.wireguard` → `fmf.services.networking.wireguard` |
| `wireguard-client/default.nix` | `networking/wireguard-client/default.nix` | `fmf.services.wireguard-client` → `fmf.services.networking.wireguard-client` |

### `nix`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `attic/default.nix` | `nix/attic/default.nix` | `fmf.services.attic` → `fmf.services.nix.attic` |
| `attic-watch-store/default.nix` | `nix/attic-watch-store/default.nix` | `fmf.services.attic-watch-store` → `fmf.services.nix.attic-watch-store` |
| `crystal-forge/default.nix` | `nix/crystal-forge/default.nix` | `fmf.services.crystal-forge` → `fmf.services.nix.crystal-forge` |
| `crystal-forge-mcp-client/default.nix` | `nix/crystal-forge-mcp-client/default.nix` | `fmf.services.crystal-forge-mcp-client` → `fmf.services.nix.crystal-forge-mcp-client` |
| `flakeforge/default.nix` | `nix/flakeforge/default.nix` | `fmf.services.flakeforge` → `fmf.services.nix.flakeforge` |
| `hydra/default.nix` | `nix/hydra/default.nix` | `fmf.services.hydra` → `fmf.services.nix.hydra` |
| `niks3/default.nix` | `nix/niks3/default.nix` | `fmf.services.niks3` → `fmf.services.nix.niks3` |
| `niks3-auto-upload/default.nix` | `nix/niks3-auto-upload/default.nix` | `fmf.services.niks3-auto-upload` → `fmf.services.nix.niks3-auto-upload` |
| `nix-grpc-store/default.nix` | `nix/nix-grpc-store/default.nix` | `fmf.services.nix-grpc-store` → `fmf.services.nix.nix-grpc-store` |
| `nixery/default.nix` | `nix/nixery/default.nix` | `fmf.services.nixery` → `fmf.services.nix.nixery` |

### `observability`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `circuit-breaker/default.nix` | `observability/circuit-breaker/default.nix` | `fmf.services.circuit-breaker` → `fmf.services.observability.circuit-breaker` |
| `circuit-breaker/agent.nix` | `observability/circuit-breaker/agent.nix` | `fmf.services.circuit-breaker.agent` → `fmf.services.observability.circuit-breaker.agent` |
| `circuit-breaker/server.nix` | `observability/circuit-breaker/server.nix` | `fmf.services.circuit-breaker.server` → `fmf.services.observability.circuit-breaker.server` |
| `circuit-breaker/sync.nix` | `observability/circuit-breaker/sync.nix` | `fmf.services.circuit-breaker.flakeSync` → `fmf.services.observability.circuit-breaker.flakeSync` |
| `grafana/default.nix` | `observability/grafana/default.nix` | `fmf.services.grafana` → `fmf.services.observability.grafana` |
| `librenms/default.nix` | `observability/librenms/default.nix` | `fmf.services.librenms` → `fmf.services.observability.librenms` |
| `loki/default.nix` | `observability/loki/default.nix` | `fmf.services.loki` → `fmf.services.observability.loki` |
| `microvm-healthcheck/default.nix` | `observability/microvm-healthcheck/default.nix` | `fmf.services.microvm-healthcheck` → `fmf.services.observability.microvm-healthcheck` |
| `netbox/default.nix` | `observability/netbox/default.nix` | `fmf.services.netbox` → `fmf.services.observability.netbox` |
| `netdata/default.nix` | `observability/netdata/default.nix` | `fmf.services.netdata` → `fmf.services.observability.netdata` |
| `ntopng/default.nix` | `observability/ntopng/default.nix` | `fmf.services.ntopng` → `fmf.services.observability.ntopng` |
| `prometheus/default.nix` | `observability/prometheus/default.nix` | `fmf.services.prometheus` → `fmf.services.observability.prometheus` |
| `promtail/default.nix` | `observability/promtail/default.nix` | `fmf.services.promtail` → `fmf.services.observability.promtail` |
| `uptime-kuma/default.nix` | `observability/uptime-kuma/default.nix` | `fmf.services.uptime-kuma` → `fmf.services.observability.uptime-kuma` |
| `uptime-kuma/traefik.nix` | `observability/uptime-kuma/traefik.nix` | **No service options** (helper) |

### `productivity`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `collabora/default.nix` | `productivity/collabora/default.nix` | `fmf.services.collabora` → `fmf.services.productivity.collabora` |
| `firefly/default.nix` | `productivity/firefly/default.nix` | `fmf.services.firefly` → `fmf.services.productivity.firefly` |
| `firefly-plaid-connector/default.nix` | `productivity/firefly-plaid-connector/default.nix` | `fmf.services.firefly-plaid-connector` → `fmf.services.productivity.firefly-plaid-connector` |
| `hister/default.nix` | `productivity/hister/default.nix` | `fmf.services.hister` → `fmf.services.productivity.hister` |
| `hister/example.nix` | `productivity/hister/example.nix` | **No service options** (example configuration) |
| `jitsi/default.nix` | `productivity/jitsi/default.nix` | `fmf.services.jitsi` → `fmf.services.productivity.jitsi` |
| `jitsi/example.nix` | `productivity/jitsi/example.nix` | **No service options** (example configuration) |
| `mattermost/default.nix` | `productivity/mattermost/default.nix` | `fmf.services.mattermost` → `fmf.services.productivity.mattermost` |
| `mealie/default.nix` | `productivity/mealie/default.nix` | `fmf.services.mealie` → `fmf.services.productivity.mealie` |
| `n8n/default.nix` | `productivity/n8n/default.nix` | `fmf.services.n8n` → `fmf.services.productivity.n8n` |
| `nextcloud/default.nix` | `productivity/nextcloud/default.nix` | `fmf.services.nextcloud` → `fmf.services.productivity.nextcloud` |
| `onlyoffice/default.nix` | `productivity/onlyoffice/default.nix` | `fmf.services.onlyoffice` → `fmf.services.productivity.onlyoffice` |
| `paperless/default.nix` | `productivity/paperless/default.nix` | `fmf.services.paperless` → `fmf.services.productivity.paperless` |

### `security`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `crowdsec/default.nix` | `security/crowdsec/default.nix` | `fmf.services.crowdsec` → `fmf.services.security.crowdsec` |
| `lynis/default.nix` | `security/lynis/default.nix` | `fmf.services.lynis` → `fmf.services.security.lynis` |
| `vulnix/default.nix` | `security/vulnix/default.nix` | `fmf.services.vulnix` → `fmf.services.security.vulnix` |
| `wazuh-agent/default.nix` | `security/wazuh-agent/default.nix` | `fmf.services.wazuh-agent` → `fmf.services.security.wazuh-agent` |
| `wazuh-manager/default.nix` | `security/wazuh-manager/default.nix` | `fmf.services.wazuh-manager` → `fmf.services.security.wazuh-manager` |
| `zeek/default.nix` | `security/zeek/default.nix` | `fmf.services.zeek` → `fmf.services.security.zeek` |

### `storage`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `borgbackup/default.nix` | `storage/borgbackup/default.nix` | `fmf.services.borgbackup` → `fmf.services.storage.borgbackup` |
| `file-share/default.nix` | `storage/file-share/default.nix` | `fmf.services.file-share` → `fmf.services.storage.file-share` |
| `garage/default.nix` | `storage/garage/default.nix` | `fmf.services.garage` → `fmf.services.storage.garage` |
| `glusterfs/default.nix` | `storage/glusterfs/default.nix` | `fmf.services.glusterfs` → `fmf.services.storage.glusterfs` |
| `minio/default.nix` | `storage/minio/default.nix` | `fmf.services.minio` → `fmf.services.storage.minio` |
| `openwrt-backup/default.nix` | `storage/openwrt-backup/default.nix` | `fmf.services.openwrt-backup` → `fmf.services.storage.openwrt-backup` |
| `syncthing/default.nix` | `storage/syncthing/default.nix` | `fmf.services.syncthing` → `fmf.services.storage.syncthing` |

### `virtualization`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `busybox/default.nix` | `virtualization/busybox/default.nix` | `fmf.services.busybox` → `fmf.services.virtualization.busybox` |
| `docker/default.nix` | `virtualization/docker/default.nix` | `fmf.services.docker` → `fmf.services.virtualization.docker` |
| `entrypoint/default.nix` | `virtualization/entrypoint/default.nix` | `fmf.services.entrypoint` → `fmf.services.virtualization.entrypoint` |
| `k0s/default.nix` | `virtualization/k0s/default.nix` | `fmf.services.k0s` → `fmf.services.virtualization.k0s` |
| `k0s/default_1.nix` | `virtualization/k0s/default_1.nix` | **No service options** in `fmf.services` (alternate file uses `campground.services.k0s`) |
| `k3s/default.nix` | `virtualization/k3s/default.nix` | `fmf.services.k3s` → `fmf.services.virtualization.k3s` |
| `k8s-control-plane/default.nix` | `virtualization/k8s-control-plane/default.nix` | `fmf.services.k8s-control-plane` → `fmf.services.virtualization.k8s-control-plane` |
| `k8s-worker/default.nix` | `virtualization/k8s-worker/default.nix` | `fmf.services.k8s-worker` → `fmf.services.virtualization.k8s-worker` |
| `kubernetes/default.nix` | `virtualization/kubernetes/default.nix` | `fmf.services.kubernetes` → `fmf.services.virtualization.kubernetes` |
| `macos-vm/default.nix` | `virtualization/macos-vm/default.nix` | `fmf.services.macos-vm` → `fmf.services.virtualization.macos-vm` |
| `nix-snapshotter/default.nix` | `virtualization/nix-snapshotter/default.nix` | `fmf.services.nix-snapshotter` → `fmf.services.virtualization.nix-snapshotter` |
| `pikvm/default.nix` | `virtualization/pikvm/default.nix` | `fmf.services.pikvm` → `fmf.services.virtualization.pikvm` |
| `rkvm/default.nix` | `virtualization/rkvm/default.nix` | **No service options** in `fmf.services`; `fmf.desktop.addons.rkvm` is unchanged |

### `web`

| Old source | Categorized source | Old option prefix → canonical option prefix |
| --- | --- | --- |
| `campground-blog/default.nix` | `web/campground-blog/default.nix` | `fmf.services.campground-blog` → `fmf.services.web.campground-blog` |
| `crystal-forge-website/default.nix` | `web/crystal-forge-website/default.nix` | `fmf.services.crystal-forge-website` → `fmf.services.web.crystal-forge-website` |
| `homer/default.nix` | `web/homer/default.nix` | `fmf.services.homer` → `fmf.services.web.homer` |
| `lemmy/default.nix` | `web/lemmy/default.nix` | `fmf.services.lemmy` → `fmf.services.web.lemmy` |
| `matomo/default.nix` | `web/matomo/default.nix` | `fmf.services.matomo` → `fmf.services.web.matomo` |
| `matt-camp-website/default.nix` | `web/matt-camp-website/default.nix` | `fmf.services.matt-camp-website` → `fmf.services.web.matt-camp-website` |
| `nix-slide-website/default.nix` | `web/nix-slide-website/default.nix` | `fmf.services.nix-slide-website` → `fmf.services.web.nix-slide-website` |
| `pds/default.nix` | `web/pds/default.nix` | `fmf.services.pds` → `fmf.services.web.pds` |
| `remark42/default.nix` | `web/remark42/default.nix` | `fmf.services.remark42` → `fmf.services.web.remark42` |
| `searx/default.nix` | `web/searx/default.nix` | `fmf.services.searx` → `fmf.services.web.searx` |
