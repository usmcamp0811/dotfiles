{
  lib,
  config,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.services.virtualization.k3s;
  serverAddr = "https://${cfg.serverAddr}:6443";

  # Derive k3s data-dir from cfg.config if provided; otherwise fall back to k3s default.
  # Supports either "data-dir" (k3s flag style) or dataDir (camelCase).
  dataDir =
    if cfg.config ? "data-dir"
    then cfg.config."data-dir"
    else if cfg.config ? dataDir
    then cfg.config.dataDir
    else "/var/lib/rancher/k3s";

  serverStateDir = "${dataDir}/server";
  nodeTokenFile = "${serverStateDir}/node-token";
  serverTokenFile = "${serverStateDir}/token";
in (import ../../../../../lib/module/service-renames.nix {inherit lib;}) {
  options.fmf.services.virtualization.k3s = {
    enable = mkEnableOption "Enable k3s cluster";
    package = lib.mkPackageOption pkgs "k3s" {};

    config = mkOption {
      type = types.attrs;
      default = {
        disable = ["servicelb" "traefik"];
      };
      description = "K3s Config Yaml";
      example = literalExpression ''
        {
          disable = ["servicelb"];
          clusterInit = true;
          tlsSan = [ "my-lb.example.com" "10.0.0.10" ];
          nodeName = "chesty";
          "data-dir" = "/var/lib/rancher";
        }
      '';
    };

    role = mkOption {
      type = types.enum ["server" "agent"];
      default = "server";
      description = "The role of this k3s node.";
    };

    serverAddr = mkOption {
      type = types.nullOr types.str;
      default = "10.8.0.197";
      description = "HA Proxy IP or K3s Server IP (used by agents).";
    };

    extraFlags = mkOption {
      type = types.listOf types.str;
      default = [];
      description = "Extra flags passed to k3s.";
    };

    snapshotter = mkOption {
      type = types.nullOr (types.enum ["overlayfs" "fuse-overlayfs" "native"]);
      default = null;
      description = ''
        Container snapshotter to use. Set to "fuse-overlayfs" for virtiofs compatibility (e.g., MicroVMs).
        If null, k3s will use its default (overlayfs).
      '';
    };

    clusterInit = mkOption {
      type = types.bool;
      default = false;
      description = "Whether this node should store the k3s token into Vault.";
    };

    role-id =
      mkOpt types.str
      config.fmf.services.identity.vault-agent.settings.vault.role-id
      "Absolute path to the Vault role-id";

    secret-id =
      mkOpt types.str
      config.fmf.services.identity.vault-agent.settings.vault.secret-id
      "Absolute path to the Vault secret-id";

    vault-path =
      mkOpt types.str "secret/campground/k3s"
      "The Vault path to the KV containing the k0s secrets.";

    vault-address = mkOption {
      type = types.str;
      default = config.fmf.services.identity.vault-agent.settings.vault.address;
      description = "The address of your Vault";
    };

    kvVersion = mkOption {
      type = types.enum ["v1" "v2"];
      default = "v2";
      description = "KV store version";
    };

    gitops = {
      enable = mkEnableOption "Enable GitOps bootstrap with ArgoCD";

      package = mkOption {
        type = types.package;
        default = pkgs.fmf.kubernetes-gitops;
        description = "The gitops package containing the root app and manifests";
      };

      argocdVersion = mkOption {
        type = types.str;
        default = "7.7.0";
        description = "ArgoCD Helm chart version to install";
      };

      argocdNamespace = mkOption {
        type = types.str;
        default = "argocd";
        description = "Namespace for ArgoCD installation";
      };

      repoURL = mkOption {
        type = types.str;
        default = "https://gitlab.com/usmcamp0811/dotfiles.git";
        description = "Git repository URL for GitOps content";
      };

      targetRevision = mkOption {
        type = types.str;
        default = "nixos";
        description = "Git branch/tag to sync from";
      };

      clusterName = mkOption {
        type = types.str;
        default = "campground";
        description = "Cluster name (determines path in gitops repo)";
      };

      enableAuthentikOIDC = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Enable Authentik OIDC authentication for ArgoCD.
          When enabled, the k3s preStart script will automatically configure Vault Kubernetes auth
          and create the necessary ClusterRoleBinding for ExternalSecrets to sync OIDC credentials.
          Requires vault-auth ServiceAccount to exist in external-secrets namespace.
        '';
      };
    };
  };

  config = mkIf cfg.enable {
    # Ensure kubelet + rancher paths exist early
    systemd.tmpfiles.rules = [
      "d /var/lib/kubelet 0755 root root -"
      "d /var/lib/rancher 0755 root root -"
      "d /var/lib/rancher/k3s 0755 root root -"
    ];

    # For bare-metal/physical hosts: create bind mounts with rshared propagation.
    # For MicroVMs: these will be overridden by virtiofs mounts, but we handle
    # propagation separately via systemd service below.
    fileSystems."/var/lib/kubelet" = mkDefault {
      device = "/var/lib/kubelet";
      fsType = "none";
      options = ["bind" "rshared"];
      neededForBoot = true;
    };

    fileSystems."/var/lib/rancher" = mkDefault {
      device = "/var/lib/rancher";
      fsType = "none";
      options = ["bind" "rshared"];
      neededForBoot = true;
    };

    # Ensure mount propagation is set AFTER filesystems are mounted.
    # This handles both bind mounts (bare-metal) and virtiofs mounts (MicroVMs).
    # Longhorn requires shared propagation for proper mount handling.
    systemd.services.longhorn-mount-propagation = {
      description = "Ensure rshared mount propagation for Longhorn paths";
      after = ["local-fs.target"];
      before = ["k3s.service"];
      wantedBy = ["multi-user.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        # Ensure /var/lib/kubelet exists and has rshared propagation
        mkdir -p /var/lib/kubelet
        ${pkgs.util-linux}/bin/mount --make-rshared /var/lib/kubelet || true

        # Ensure /var/lib/rancher exists and has rshared propagation
        mkdir -p /var/lib/rancher
        ${pkgs.util-linux}/bin/mount --make-rshared /var/lib/rancher || true

        echo "Mount propagation set to rshared for Longhorn paths"
      '';
    };

    # open ports for MetalLB (memberlist)
    networking.firewall.allowedTCPPorts = [443 6443 7946];
    networking.firewall.allowedUDPPorts = [7946];

    # Enable kernel modules for Longhorn storage
    # - iSCSI for block storage (RWO volumes)
    # - NFS for ReadWriteMany (RWX) volumes (Longhorn uses NFS servers in containers)
    # - dm_crypt for encrypted volumes
    boot.supportedFilesystems = ["nfs" "nfs4"];
    boot.kernelModules = [
      # iSCSI modules
      "iscsi_tcp"
      "libiscsi"
      "libiscsi_tcp"
      "scsi_transport_iscsi"
      # NFS modules (some may be built into kernel)
      "nfs"
      "nfsd"
      "nfs_acl"
      "lockd"
      "sunrpc"
      # Encryption support
      "dm_crypt"
      "dm_mod"
    ];

    # Enable iSCSI daemon for Longhorn storage
    services.openiscsi = {
      enable = true;
      name = "iqn.2016-04.com.open-iscsi:${config.networking.hostName}";
    };

    # Fix for Longhorn instance-manager pods accessing iscsiadm via nsenter
    # Longhorn dynamically creates instance-manager pods that use nsenter to call iscsiadm
    # in the iscsid service's namespace. By bind-mounting NixOS's bin directory to /bin,
    # these pods can find iscsiadm at the expected path.
    # See: https://github.com/longhorn/longhorn/issues/2166#issuecomment-2359937734
    systemd.services.iscsid.serviceConfig = {
      PrivateMounts = "yes";
      BindPaths = "/run/current-system/sw/bin:/bin";
    };

    # Ensure all Longhorn-required kernel modules load at boot
    # These are compiled as modules (=m) so must be explicitly loaded
    systemd.services.longhorn-kernel-modules = {
      description = "Load kernel modules required by Longhorn";
      wantedBy = ["multi-user.target"];
      before = ["k3s.service" "iscsid.service"];
      after = ["systemd-modules-load.service"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -euo pipefail

        echo "Loading Longhorn kernel modules..."

        # Device mapper and encryption
        ${pkgs.kmod}/bin/modprobe dm_mod || echo "dm_mod already loaded"
        ${pkgs.kmod}/bin/modprobe dm_crypt || echo "dm_crypt already loaded"

        # iSCSI
        ${pkgs.kmod}/bin/modprobe iscsi_tcp || echo "iscsi_tcp already loaded"
        ${pkgs.kmod}/bin/modprobe libiscsi || echo "libiscsi already loaded"
        ${pkgs.kmod}/bin/modprobe libiscsi_tcp || echo "libiscsi_tcp already loaded"
        ${pkgs.kmod}/bin/modprobe scsi_transport_iscsi || echo "scsi_transport_iscsi already loaded"

        # NFS (for RWX volumes)
        ${pkgs.kmod}/bin/modprobe sunrpc || echo "sunrpc already loaded"
        ${pkgs.kmod}/bin/modprobe nfs || echo "nfs already loaded"
        ${pkgs.kmod}/bin/modprobe nfsd || echo "nfsd already loaded"
        ${pkgs.kmod}/bin/modprobe nfs_acl || echo "nfs_acl already loaded"
        ${pkgs.kmod}/bin/modprobe lockd || echo "lockd already loaded"

        echo "Longhorn kernel modules loaded successfully"
        ${pkgs.kmod}/bin/lsmod | ${pkgs.gnugrep}/bin/grep -E "dm_crypt|iscsi_tcp|nfs|nfsd" || true
      '';
    };

    # Enable NFS client support for Longhorn RWX volumes
    # Longhorn uses containerized NFS servers for RWX volumes, but nodes need NFS client capabilities
    services.rpcbind.enable = true;

    # Ensure RPC services and modules load before k3s
    systemd.services.k3s.after = [
      "rpcbind.service"
      "network-online.target"
      "longhorn-kernel-modules.service"
      "iscsid.service"
    ];
    systemd.services.k3s.wants = [
      "longhorn-kernel-modules.service"
      "iscsid.service"
    ];

    # Make rpcbind less strict - it may fail but k3s can still work
    systemd.services.rpcbind.unitConfig = {
      # Don't block boot if rpcbind fails
      DefaultDependencies = false;
    };

    # Extract kernel config for Longhorn's environment checker
    # Longhorn expects to find kernel config at /boot/config-$(uname -r)
    # but NixOS provides it at /proc/config.gz
    systemd.services.longhorn-kernel-config = {
      description = "Extract kernel config for Longhorn";
      wantedBy = ["multi-user.target"];
      after = ["local-fs.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -euo pipefail

        mkdir -p /boot

        KERNEL_VERSION=$(${pkgs.coreutils}/bin/uname -r)
        CONFIG_FILE="/boot/config-$KERNEL_VERSION"

        if [ -f /proc/config.gz ]; then
          ${pkgs.gzip}/bin/zcat /proc/config.gz > "$CONFIG_FILE"
          chmod 644 "$CONFIG_FILE"
          echo "Extracted kernel config to $CONFIG_FILE for kernel version $KERNEL_VERSION"
          echo "Longhorn will access this as /host/boot/config-$KERNEL_VERSION from its containers"
        else
          echo "ERROR: /proc/config.gz not available - kernel may not have CONFIG_IKCONFIG_PROC enabled"
          exit 1
        fi
      '';
    };

    # Create FHS-compatible symlinks for Longhorn
    # Longhorn uses nsenter to execute iscsiadm/mount.nfs/cryptsetup/mkfs/findmnt/etc on the host,
    # but expects them at /usr/bin, /usr/sbin, /sbin, /bin.
    system.activationScripts.longhornFhsCompat = ''
      set -euo pipefail

      mkdir -p /usr/bin /usr/sbin /sbin /bin

      # iSCSI
      ln -sf /run/current-system/sw/bin/iscsiadm /usr/bin/iscsiadm
      ln -sf /run/current-system/sw/bin/iscsiadm /usr/sbin/iscsiadm
      ln -sf /run/current-system/sw/bin/iscsiadm /sbin/iscsiadm

      # nsenter
      ln -sf /run/current-system/sw/bin/nsenter /usr/bin/nsenter

      # NFS utilities for RWX volume support
      ln -sf /run/current-system/sw/bin/mount.nfs /sbin/mount.nfs
      ln -sf /run/current-system/sw/bin/mount.nfs4 /sbin/mount.nfs4
      ln -sf /run/current-system/sw/bin/rpc.statd /usr/sbin/rpc.statd
      ln -sf /run/current-system/sw/bin/rpc.statd /sbin/rpc.statd
      ln -sf /run/current-system/sw/bin/rpcbind /usr/sbin/rpcbind

      # Encryption support for encrypted volumes
      ln -sf /run/current-system/sw/bin/cryptsetup /sbin/cryptsetup
      ln -sf /run/current-system/sw/bin/cryptsetup /usr/sbin/cryptsetup

      # util-linux: Longhorn checks for these
      ln -sf /run/current-system/sw/bin/blkid /sbin/blkid
      ln -sf /run/current-system/sw/bin/lsblk /bin/lsblk
      ln -sf /run/current-system/sw/bin/findmnt /bin/findmnt
      ln -sf /run/current-system/sw/bin/mount /bin/mount
      ln -sf /run/current-system/sw/bin/umount /bin/umount

      # mkfs tools: Longhorn checks these too
      ln -sf /run/current-system/sw/bin/mkfs.ext4 /sbin/mkfs.ext4
      ln -sf /run/current-system/sw/bin/mkfs.xfs /sbin/mkfs.xfs
    '';

    services.k3s = {
      enable = true;
      package = cfg.package;
      clusterInit = cfg.clusterInit;
      role = cfg.role;

      # IMPORTANT: tokenFile must match the effective data-dir.
      tokenFile = mkIf (!cfg.clusterInit) nodeTokenFile;

      serverAddr = mkIf (!cfg.clusterInit) serverAddr;

      configPath = mkIf (cfg.role == "server") (
        let
          configText = lib.generators.toYAML {} cfg.config;
        in
          pkgs.writeText "k3s-config.yaml" configText
      );

      extraFlags = mkMerge [
        (mkDefault cfg.extraFlags)
        (mkIf (cfg.snapshotter != null) (mkForce ["--snapshotter" cfg.snapshotter]))
      ];

      # GitOps Bootstrap: Serve ArgoCD chart via k3s static charts
      charts = mkIf cfg.gitops.enable {
        argocd =
          pkgs.runCommand "argocd.tgz" {
            nativeBuildInputs = [pkgs.gnutar pkgs.gzip];
          } ''
            cp -r ${pkgs.nixhelmCharts.argoproj.argo-cd} argocd
            tar -czf $out -C argocd .
          '';
      };

      # GitOps Bootstrap Manifests
      manifests = mkIf cfg.gitops.enable {
        # Install ArgoCD using k3s HelmChart CRD with local chart
        "00-argocd-install".content = {
          apiVersion = "helm.cattle.io/v1";
          kind = "HelmChart";
          metadata = {
            name = "argocd";
            namespace = "kube-system";
          };
          spec = {
            chart = "https://${cfg.serverAddr}:6443/static/charts/argocd.tgz";
            targetNamespace = cfg.gitops.argocdNamespace;
            createNamespace = true;
            valuesContent = ''
              # ArgoCD Helm Chart Values
              # Self-management configuration for ArgoCD

              # CRDs
              crds:
                install: true
                keep: true

              global:
                domain: argocd.k8s.aicampground.com

              # Server configuration
              server:
                service:
                  type: ClusterIP

                ingress:
                  enabled: false  # Using Traefik IngressRoute instead

                config:
                  # Repository credentials will be provided via bootstrap secret

              # Controller configuration
              controller:
                metrics:
                  enabled: true

              # Dex (SSO) - disabled in favor of Authentik OIDC
              dex:
                enabled: false

              # Redis configuration
              redis:
                enabled: true

              # Repo server configuration
              repoServer:
                metrics:
                  enabled: true

              # Application controller
              applicationSet:
                enabled: true

              # Notifications controller
              notifications:
                enabled: false

              # Configs
              configs:
                params:
                  server.insecure: true  # Using Traefik for TLS termination

                cm:
                  # Timeout settings
                  timeout.reconciliation: 180s
                  timeout.hard.reconciliation: 0s

                  # OIDC Configuration for Authentik
                  url: https://argocd.k8s.aicampground.com
                  oidc.config: |
                    name: Authentik
                    issuer: https://auth.aicampground.com/application/o/argocd/
                    clientID: $oidc.authentik.clientId
                    clientSecret: $oidc.authentik.clientSecret
                    requestedScopes:
                      - openid
                      - profile
                      - email
                      - groups
                    requestedIDTokenClaims:
                      groups:
                        essential: true

                secret:
                  # ArgoCD will read OIDC credentials from argocd-secret
                  # The credentials are added to argocd-secret via vault-agent rendered manifest
                  # which merges with the Helm-managed secret
                  createSecret: true

                rbac:
                  # Default RBAC policy
                  policy.default: role:readonly

                  # RBAC policy for Authentik groups
                  policy.csv: |
                    g, ArgoCD Admins, role:admin
                    g, ArgoCD Viewers, role:readonly
            '';
          };
        };

        # Install root Application pointing to GitOps repo
        "20-root-app" = {
          target = "root-app.yaml";
          source = cfg.gitops.package.mkRootApp {
            inherit (cfg.gitops) repoURL targetRevision clusterName;
            clusterPath = "packages/kubernetes-gitops/clusters/${cfg.gitops.clusterName}";
          };
        };
      };
    };

    # Add better logging for k3s service
    systemd.services.k3s = {
      environment = {
        K3S_DEBUG = "false"; # Set to "true" for verbose logging if needed
      };

      serviceConfig = {
        # Restart more aggressively on failure for joining nodes
        RestartSec = mkIf (!cfg.clusterInit) (mkForce "10s");
        StartLimitBurst = mkIf (!cfg.clusterInit) (mkForce 10);
        StartLimitIntervalSec = mkIf (!cfg.clusterInit) (mkForce "200s");
      };
    };

    # Ensure required tools are in PATH for k3s service (including Longhorn requirements)
    systemd.services.k3s.path =
      [
        pkgs.coreutils
        pkgs.gnugrep
        pkgs.curl
        pkgs.openiscsi
        pkgs.nfs-utils # NFSv4 client for Longhorn RWX volumes
        pkgs.util-linux # Provides nsenter, mount utilities
        pkgs.e2fsprogs # Filesystem utilities
        pkgs.xfsprogs # XFS filesystem support
        pkgs.cryptsetup # For Longhorn encrypted volumes (dm_crypt)
      ]
      ++ (optionals (cfg.snapshotter == "fuse-overlayfs") [pkgs.fuse-overlayfs pkgs.fuse3]);

    # Configure Vault Kubernetes auth for ArgoCD OIDC (after k3s is running)
    systemd.services.configure-vault-k8s-auth = mkIf (cfg.clusterInit && cfg.gitops.enable && cfg.gitops.enableAuthentikOIDC) {
      description = "Configure Vault Kubernetes Auth for External Secrets";
      after = [
        "k3s.service"
        "vault-agent.service"
        "network-online.target"
      ];
      wants = ["network-online.target"];
      requires = ["k3s.service"];
      wantedBy = ["multi-user.target"];
      serviceConfig = {
        Type = "oneshot";
        User = "root";
        ExecStart = pkgs.writeShellScript "configure-vault-k8s-auth" ''
          set -e

          echo "Configuring Vault Kubernetes auth for ArgoCD OIDC..."

          # Wait for K3s API to be ready
          echo "Waiting for K3s API server to start..."
          MAX_K8S_WAIT=60
          K8S_WAIT_COUNT=0
          until ${pkgs.k3s}/bin/k3s kubectl get --raw /healthz >/dev/null 2>&1; do
            K8S_WAIT_COUNT=$((K8S_WAIT_COUNT + 1))
            if [ $K8S_WAIT_COUNT -ge $MAX_K8S_WAIT ]; then
              echo "WARNING: K3s API not ready after $MAX_K8S_WAIT attempts"
              echo "Skipping Vault Kubernetes auth configuration"
              exit 0
            fi
            echo "Waiting for K3s API (attempt $K8S_WAIT_COUNT/$MAX_K8S_WAIT)..."
            sleep 2
          done

          echo "K3s API is ready!"

          # Wait for external-secrets namespace and vault-auth ServiceAccount
          echo "Waiting for external-secrets namespace and vault-auth ServiceAccount..."
          MAX_NS_WAIT=60
          NS_WAIT_COUNT=0
          until ${pkgs.k3s}/bin/k3s kubectl get namespace external-secrets >/dev/null 2>&1 && \
                ${pkgs.k3s}/bin/k3s kubectl get serviceaccount -n external-secrets vault-auth >/dev/null 2>&1; do
            NS_WAIT_COUNT=$((NS_WAIT_COUNT + 1))
            if [ $NS_WAIT_COUNT -ge $MAX_NS_WAIT ]; then
              echo "WARNING: external-secrets namespace or vault-auth ServiceAccount not found after $MAX_NS_WAIT attempts"
              echo "ArgoCD may not have synced the vault-backend Application yet"
              echo "Skipping Vault Kubernetes auth configuration - it will be retried on next k3s restart"
              exit 0
            fi
            echo "Waiting for external-secrets resources (attempt $NS_WAIT_COUNT/$MAX_NS_WAIT)..."
            sleep 2
          done

          echo "external-secrets namespace and vault-auth ServiceAccount found!"

          # Create ClusterRoleBinding for vault-auth to have system:auth-delegator
          echo "Creating ClusterRoleBinding for vault-auth..."
          ${pkgs.k3s}/bin/k3s kubectl create clusterrolebinding vault-auth-delegator \
            --clusterrole=system:auth-delegator \
            --serviceaccount=external-secrets:vault-auth \
            --dry-run=client -o yaml | ${pkgs.k3s}/bin/k3s kubectl apply -f - || echo "ClusterRoleBinding may already exist"

          # Login to Vault using AppRole
          echo "Logging in to Vault..."
          export VAULT_ADDR="${cfg.vault-address}"
          HOSTNAME=${config.networking.hostName}
          ROLE_ID=$(cat /var/lib/vault/$HOSTNAME/role-id)
          SECRET_ID=$(cat /var/lib/vault/$HOSTNAME/secret-id)
          VAULT_TOKEN=$(${pkgs.vault-bin}/bin/vault write -field=token auth/approle/login role_id="$ROLE_ID" secret_id="$SECRET_ID")
          export VAULT_TOKEN

          # Create token for Vault
          echo "Creating token for vault-auth ServiceAccount..."
          ${pkgs.k3s}/bin/k3s kubectl -n external-secrets create token vault-auth --duration=24h > /tmp/token.jwt

          # Get cluster CA
          echo "Reading cluster CA..."
          ${pkgs.k3s}/bin/k3s kubectl -n kube-system get configmap kube-root-ca.crt -o jsonpath='{.data.ca\.crt}' > /tmp/ca.crt

          # Configure Vault Kubernetes auth
          echo "Configuring Vault Kubernetes auth backend..."
          ${pkgs.vault-bin}/bin/vault write auth/kubernetes/config \
            token_reviewer_jwt=@/tmp/token.jwt \
            kubernetes_host="https://${cfg.serverAddr}:6443" \
            kubernetes_ca_cert=@/tmp/ca.crt \
            disable_iss_validation=true || echo "WARNING: Failed to configure Vault Kubernetes auth"

          # Create Vault role for external-secrets
          echo "Creating Vault Kubernetes role..."
          ${pkgs.vault-bin}/bin/vault write auth/kubernetes/role/external-secrets \
            bound_service_account_names="vault-auth" \
            bound_service_account_namespaces="*" \
            policies="campground" \
            ttl=24h || echo "WARNING: Failed to create Vault Kubernetes role"

          # Clean up
          rm -f /tmp/token.jwt /tmp/ca.crt

          echo "Vault Kubernetes auth configuration complete!"
        '';
        RemainAfterExit = true;
      };
    };

    systemd.services.store-k3s-token = mkIf cfg.clusterInit {
      description = "Store K3s node-token and kubeconfig in Vault";
      after = [
        "k3s.service"
        "vault-agent.service"
        "network-online.target"
      ];
      wants = ["network-online.target"];
      requires = ["k3s.service"];
      wantedBy = ["multi-user.target"];

      serviceConfig = {
        Type = "oneshot";
        User = "root";
        ExecStart = pkgs.writeShellScript "store-k3s-token" ''
          set -e

          echo "Waiting for K3s to be fully ready..."

          until [ -f /etc/rancher/k3s/k3s.yaml ]; do
            echo "Waiting for k3s kubeconfig to be created..."
            sleep 5
          done

          echo "Waiting for k3s API to be responsive..."
          MAX_RETRIES=60
          RETRY_COUNT=0
          until ${cfg.package}/bin/k3s kubectl get nodes 2>/dev/null | ${pkgs.gnugrep}/bin/grep -q "Ready"; do
            RETRY_COUNT=$((RETRY_COUNT + 1))
            if [ $RETRY_COUNT -ge $MAX_RETRIES ]; then
              echo "ERROR: k3s failed to become ready after $MAX_RETRIES attempts (5 minutes)"
              exit 1
            fi
            echo "Waiting for k3s to be ready (attempt $RETRY_COUNT/$MAX_RETRIES)..."
            sleep 5
          done

          echo "K3s is ready. Getting cluster token..."

          if [ -f ${escapeShellArg nodeTokenFile} ]; then
            NODE_TOKEN=$(cat ${escapeShellArg nodeTokenFile})
            echo "Using server node-token from ${nodeTokenFile}"
          elif [ -f ${escapeShellArg serverTokenFile} ]; then
            NODE_TOKEN=$(cat ${escapeShellArg serverTokenFile})
            echo "Using server token from ${serverTokenFile}"
          else
            echo "ERROR: No token file found at ${nodeTokenFile} or ${serverTokenFile}"
            exit 1
          fi

          if [ -z "$NODE_TOKEN" ]; then
            echo "ERROR: Token is empty. Cannot proceed."
            exit 1
          fi

          echo "Token retrieved successfully (length: ''${#NODE_TOKEN})"

          echo "Reading kubeconfig..."
          KUBECONFIG_ORIG=$(cat /etc/rancher/k3s/k3s.yaml)

          HAPROXY_IP="${cfg.serverAddr}"

          KUBECONFIG_FIXED=$(
            printf '%s\n' "$KUBECONFIG_ORIG" \
              | ${pkgs.busybox}/bin/sed "s|127\.0\.0\.1|$HAPROXY_IP|g"
          )

          VAULT_PATH="${cfg.vault-path}"
          export VAULT_ADDR="${cfg.vault-address}"
          HOSTNAME=${config.networking.hostName}

          ROLE_ID=$(cat /var/lib/vault/$HOSTNAME/role-id)
          SECRET_ID=$(cat /var/lib/vault/$HOSTNAME/secret-id)

          echo "Logging in to Vault using AppRole..."
          VAULT_TOKEN=$(${pkgs.vault-bin}/bin/vault write -field=token auth/approle/login role_id="$ROLE_ID" secret_id="$SECRET_ID")
          export VAULT_TOKEN

          echo "Fetching existing Vault values (if any)..."
          EXISTING=$(${pkgs.vault-bin}/bin/vault kv get -format=json "$VAULT_PATH" || echo '{}')
          EXISTING_ROLE_ID=$(printf '%s\n' "$EXISTING" | ${pkgs.jq}/bin/jq -r '.data.data.role_id // empty')
          EXISTING_SECRET_ID=$(printf '%s\n' "$EXISTING" | ${pkgs.jq}/bin/jq -r '.data.data.secret_id // empty')

          ARGS=(
            node_token="$NODE_TOKEN"
            kubeconfig="$KUBECONFIG_FIXED"
          )
          [ -n "$EXISTING_ROLE_ID" ] && ARGS+=("role_id=$EXISTING_ROLE_ID")
          [ -n "$EXISTING_SECRET_ID" ] && ARGS+=("secret_id=$EXISTING_SECRET_ID")

          echo "Storing K3s node-token and kubeconfig in Vault at $VAULT_PATH"
          ${pkgs.vault-bin}/bin/vault kv put "$VAULT_PATH" "''${ARGS[@]}"

          echo "Done storing K3s token and kubeconfig."
        '';

        RemainAfterExit = true;
      };
    };

    environment.systemPackages =
      [
        cfg.package
        pkgs.busybox
        pkgs.openiscsi
        pkgs.nfs-utils
        pkgs.util-linux
        pkgs.e2fsprogs
        pkgs.xfsprogs
        pkgs.cryptsetup
      ]
      ++ (optionals (cfg.snapshotter == "fuse-overlayfs") [pkgs.fuse-overlayfs pkgs.fuse3]);

    # Bootstrap: copy GitOps bootstrap secret to k3s manifests directory
    systemd.services.k3s.preStart = mkMerge [
      (mkIf (cfg.clusterInit && cfg.gitops.enable) (mkBefore ''
        echo "K3s PreStart: Setting up GitOps bootstrap secret..."

        # Ensure manifests directory exists
        mkdir -p ${escapeShellArg serverStateDir}/manifests

        # Wait for vault agent to provide the argocd repo secret (with timeout)
        MAX_WAIT=30
        WAIT_COUNT=0
        while [ ! -f /tmp/detsys-vault/argocd-repo-secret.yaml ] || [ ! -s /tmp/detsys-vault/argocd-repo-secret.yaml ]; do
          WAIT_COUNT=$((WAIT_COUNT + 1))
          if [ $WAIT_COUNT -ge $MAX_WAIT ]; then
            echo "WARNING: ArgoCD repo secret not available after $MAX_WAIT seconds"
            echo "Expected file: /tmp/detsys-vault/argocd-repo-secret.yaml"
            echo "ArgoCD will not be able to sync private repositories"
            break
          fi
          echo "Waiting for vault agent to provide argocd-repo-secret (attempt $WAIT_COUNT/$MAX_WAIT)..."
          sleep 1
        done

        # Copy secret to k3s manifests directory if it exists
        if [ -f /tmp/detsys-vault/argocd-repo-secret.yaml ]; then
          cp /tmp/detsys-vault/argocd-repo-secret.yaml ${escapeShellArg serverStateDir}/manifests/10-argocd-repo-secret.yaml
          chmod 0600 ${escapeShellArg serverStateDir}/manifests/10-argocd-repo-secret.yaml
          echo "ArgoCD repo secret copied successfully"
        else
          echo "WARNING: ArgoCD repo secret not found, skipping..."
        fi

        ${optionalString cfg.gitops.enableAuthentikOIDC ''
          # Copy ArgoCD Authentik OIDC secret to k3s manifests directory
          MAX_OIDC_WAIT=30
          OIDC_WAIT_COUNT=0
          while [ ! -f /tmp/detsys-vault/argocd-authentik-oidc.yaml ] || [ ! -s /tmp/detsys-vault/argocd-authentik-oidc.yaml ]; do
            OIDC_WAIT_COUNT=$((OIDC_WAIT_COUNT + 1))
            if [ $OIDC_WAIT_COUNT -ge $MAX_OIDC_WAIT ]; then
              echo "WARNING: ArgoCD Authentik OIDC secret not available after $MAX_OIDC_WAIT seconds"
              echo "Expected file: /tmp/detsys-vault/argocd-authentik-oidc.yaml"
              echo "ArgoCD OIDC authentication will not work"
              break
            fi
            echo "Waiting for vault agent to provide argocd-authentik-oidc secret (attempt $OIDC_WAIT_COUNT/$MAX_OIDC_WAIT)..."
            sleep 1
          done

          if [ -f /tmp/detsys-vault/argocd-authentik-oidc.yaml ]; then
            cp /tmp/detsys-vault/argocd-authentik-oidc.yaml ${escapeShellArg serverStateDir}/manifests/11-argocd-authentik-oidc.yaml
            chmod 0600 ${escapeShellArg serverStateDir}/manifests/11-argocd-authentik-oidc.yaml
            echo "ArgoCD Authentik OIDC secret copied successfully"
          else
            echo "WARNING: ArgoCD Authentik OIDC secret not found, skipping..."
          fi
        ''}
      ''))

      # Joiners: copy the Vault-rendered token into the correct data-dir-derived token path.
      (mkIf (!cfg.clusterInit) (mkBefore ''
        echo "K3s PreStart: Setting up node token for joining cluster..."

        # Ensure directories exist
        mkdir -p ${escapeShellArg serverStateDir}
        mkdir -p /var/lib/rancher/k3s/server

        # Wait for vault agent to provide the token (with timeout)
        MAX_WAIT=30
        WAIT_COUNT=0
        while [ ! -f /tmp/detsys-vault/k3s-token ] || [ ! -s /tmp/detsys-vault/k3s-token ]; do
          WAIT_COUNT=$((WAIT_COUNT + 1))
          if [ $WAIT_COUNT -ge $MAX_WAIT ]; then
            echo "ERROR: Vault token file not available after $MAX_WAIT seconds"
            echo "Expected file: /tmp/detsys-vault/k3s-token"
            exit 1
          fi
          echo "Waiting for vault agent to provide k3s-token (attempt $WAIT_COUNT/$MAX_WAIT)..."
          sleep 1
        done

        # Copy token to both locations (for compatibility)
        cp /tmp/detsys-vault/k3s-token ${escapeShellArg nodeTokenFile}
        cp /tmp/detsys-vault/k3s-token /var/lib/rancher/k3s/server/node-token
        cp /tmp/detsys-vault/k3s-token /var/lib/rancher/server/node-token

        # Set restrictive permissions
        chmod 0600 ${escapeShellArg nodeTokenFile}
        chmod 0600 /var/lib/rancher/k3s/server/node-token
        chmod 0600 /var/lib/rancher/server/node-token

        echo "Token copied successfully from vault agent"
        echo "Token hash: $(sha256sum ${escapeShellArg nodeTokenFile} | cut -d' ' -f1)"

        # Wait for the K3s API server to be reachable before attempting to join
        echo "Checking if K3s API server is reachable at ${serverAddr}..."
        MAX_API_WAIT=60
        API_WAIT_COUNT=0
        while ! ${pkgs.curl}/bin/curl -sk --connect-timeout 2 ${serverAddr}/ping >/dev/null 2>&1; do
          API_WAIT_COUNT=$((API_WAIT_COUNT + 1))
          if [ $API_WAIT_COUNT -ge $MAX_API_WAIT ]; then
            echo "WARNING: K3s API server not reachable after $MAX_API_WAIT attempts"
            echo "Proceeding anyway - k3s will retry connection automatically"
            break
          fi
          echo "Waiting for K3s API server (attempt $API_WAIT_COUNT/$MAX_API_WAIT)..."
          sleep 2
        done

        if [ $API_WAIT_COUNT -lt $MAX_API_WAIT ]; then
          echo "K3s API server is reachable. Ready to join cluster."
        fi
      ''))
    ];

    fmf.services.identity.vault-agent.services.k3s = {
      settings = {
        vault.address = cfg."vault-address";
        auto_auth = {
          method = [
            {
              type = "approle";
              config = {
                role_id_file_path = cfg."role-id";
                secret_id_file_path = cfg."secret-id";
                remove_secret_id_file_after_reading = false;
              };
            }
          ];
        };
      };

      secrets = {
        file = {
          files =
            {
              "k3s-token" = {
                text = ''{{ with secret "${cfg.vault-path}"}}{{ if eq "${cfg.kvVersion}" "v1" }}{{ .Data.node_token }}{{ else }}{{ .Data.data.node_token }}{{ end }}{{ end }}'';
                permissions = "0400";
                change-action = "restart";
              };
            }
            // (
              if cfg.gitops.enable
              then {
                # ArgoCD repository credentials (SSH deploy key)
                "argocd-repo-secret.yaml" = {
                  text = ''
                    apiVersion: v1
                    kind: Secret
                    metadata:
                      name: private-repo
                      namespace: ${cfg.gitops.argocdNamespace}
                      labels:
                        argocd.argoproj.io/secret-type: repository
                    type: Opaque
                    stringData:
                      type: git
                      url: {{ with secret "secret/campground/argocd/repo" }}{{ .Data.data.url }}{{ end }}
                      sshPrivateKey: |
                    {{ with secret "secret/campground/argocd/repo" }}{{ .Data.data.ssh_private_key | indent 4 }}{{ end }}
                  '';
                  permissions = "0600";
                  change-action = "restart";
                };
              }
              else {}
            )
            // (
              if cfg.gitops.enable && cfg.gitops.enableAuthentikOIDC
              then {
                # ArgoCD Authentik OIDC credentials
                # These get added to argocd-secret via a strategic merge patch
                # ArgoCD reads OIDC credentials from argocd-secret using $variable syntax
                "argocd-authentik-oidc.yaml" = {
                  text = ''
                    apiVersion: v1
                    kind: Secret
                    metadata:
                      name: argocd-secret
                      namespace: ${cfg.gitops.argocdNamespace}
                      annotations:
                        # This will merge with the Helm-managed argocd-secret
                        # K3s applies manifests with strategic merge patch
                    type: Opaque
                    stringData:
                      oidc.authentik.clientId: {{ with secret "secret/campground/argocd" }}{{ .Data.data.OIDC_CLIENT_ID }}{{ end }}
                      oidc.authentik.clientSecret: {{ with secret "secret/campground/argocd" }}{{ .Data.data.OIDC_CLIENT_SECRET }}{{ end }}
                  '';
                  permissions = "0600";
                  change-action = "restart";
                };
              }
              else {}
            );
        };
      };
    };
  };
}
