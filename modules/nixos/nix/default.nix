{ options, config, pkgs, lib, inputs, ... }:
with lib;
with lib.fmf;
let
  cfg = config.fmf.nix;
  system = pkgs.stdenv.hostPlatform.system;
  substituters-submodule = types.submodule ({ ... }: {
    options = with types; {
      key =
        mkOpt (nullOr str) null "The trusted public key for this substituter.";
    };
  });
in {
  options.fmf.nix = with types; {
    enable = mkBoolOpt true "Whether or not to manage nix configuration.";
    # nixpkgs 26.11's Nix (2.35.6) contains all three CVE-2026-39860 fixes from 2.34.5 and is in
    # cache.nixos.org. The old `nix-patched` pin (Nix's own 2.34.5 flake, following our nixpkgs) no
    # longer builds against 26.11's meson and had no cache, so every host built Nix from source.
    package = mkOpt package pkgs.nix
      "Which nix package to use (nixpkgs' Nix; 2.35.6 on 26.11, patched for CVE-2026-39860).";
    additional-authorized-users =
      mkOpt (listOf str) [ ] "List of authorized users";

    default-substituter = {
      url = mkOpt str "https://cache.nixos.org" "The url for the substituter.";
      key = mkOpt str
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "The trusted public key for the substituter.";
    };

    extra-substituters = mkOpt (attrsOf substituters-submodule) { }
      "Extra substituters to configure.";

    role-id =
      mkOpt types.str config.fmf.services.identity.vault-agent.settings.vault.role-id
      "Absolute path to the Vault role-id";
    secret-id =
      mkOpt types.str config.fmf.services.identity.vault-agent.settings.vault.secret-id
      "Absolute path to the Vault secret-id";
    vault-path = mkOpt types.str "secret/campground/netrc"
      "The Vault path to the KV containing the KVs that are for a properly formated netrc file text";
    kvVersion = mkOption {
      type = types.enum [ "v1" "v2" ];
      default = "v2";
      description = "KV store version";
    };
    vault-address = mkOption {
      type = types.str;
      default = config.fmf.services.identity.vault-agent.settings.vault.address;
      description = "The address of your Vault";
    };
  };

  config = mkIf cfg.enable {
    assertions = mapAttrsToList (name: value: {
      assertion = value.key != null;
      message = "fmf.nix.extra-substituters.${name}.key must be set";
    }) cfg.extra-substituters;
    environment.systemPackages = with pkgs; [
      fmf.nixos-revision
      (fmf.nixos-hosts.override { hosts = inputs.self.nixosConfigurations; })
      deploy-rs
      nixfmt
      nix-index
      nix-prefetch-git
      nix-output-monitor
      flake-checker
    ];
    systemd.services.nix-daemon.serviceConfig.Environment =
      "NETRC=/var/lib/nixos/netrc";

    systemd.services.nix-daemon = {
      environment = { NETRC = "/var/lib/nixos/netrc"; };
    };

    # TODO: Figure out if I can just use it straigh from the /tmp/detsys-vault/netrc location
    # Only when the copyNETRC vault-agent service below is enabled: a host that turns it off
    # (no netrc secret in its Vault) would otherwise fail this unit at every boot.
    systemd.services.copyNETRC = mkIf (config.fmf.services.identity.vault-agent.enable
      && config.fmf.services.identity.vault-agent.services.copyNETRC.enable) {
      description = "Copy the NETRC file to the correct spot";
      serviceConfig = {
        Type = "oneshot";
        User = "root";
        ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p /var/lib/nixos";
        ExecStart =
          "${pkgs.coreutils}/bin/cp /tmp/detsys-vault/netrc /var/lib/nixos/netrc";
        before = [ "nix-daemon.service" ];
      };
      wantedBy = [ "multi-user.target" ];
    };
    # In your nixos configuration (probably in modules/nixos/nix/ or similar)
    nix = let
      users = [ "root" config.fmf.user.name ] ++ cfg.additional-authorized-users
        ++ (optional config.fmf.services.nix.hydra.enable "hydra")
        ++ (optional config.fmf.services.nix.nixery.enable "nixery");
    in {
      package = cfg.package;
      registry.nixpkgs.to = lib.mkForce {
        type = "path";
        path = inputs.nixpkgs;
      };

      settings = {
        experimental-features = [ "nix-command" "flakes" ];
        fallback = true;
        http-connections = 50;
        warn-dirty = false;
        log-lines = 50;
        sandbox = "relaxed";
        auto-optimise-store = true;
        trusted-users = users;
        # Every user created from a homes/<user>@<host> folder needs the daemon for its
        # home-manager activation; only the users above are trusted.
        # niks3-auto-upload runs as a systemd DynamicUser named after its unit and
        # registers a GC root through the daemon for every path it uploads. Without
        # this it logs "Not queueing path: cannot retain it" ("cannot open connection
        # to remote store 'daemon': ... Connection reset by peer") and uploads nothing.
        # It is allowed, not trusted.
        allowed-users = users
          ++ builtins.attrNames (config.snowfallorg.users or { })
          ++ optional config.fmf.services.nix.niks3-auto-upload.enable "niks3-auto-upload";
      } // (lib.optionalAttrs (builtins.pathExists "/var/lib/nixos/netrc") {
        # Only reference the netrc file if it actually exists on this
        # machine. `extra-sandbox-paths` in particular is not tolerant of
        # missing paths - Nix hard-fails *every* sandboxed build/eval if any
        # listed path doesn't exist, which previously broke deployments on
        # any system where vault-agent/copyNETRC hadn't populated this file
        # yet (e.g. a freshly installed host).
        netrc-file = "/var/lib/nixos/netrc";
        extra-sandbox-paths = [ "/var/lib/nixos/netrc" ];
      }) // {

        substituters =
          # [ cfg.default-substituter.url ]
          # ++
          mapAttrsToList (name: _value: name) cfg.extra-substituters;
        trusted-public-keys =
          # [ cfg.default-substituter.key ]
          # ++
          mapAttrsToList (_name: value: value.key) cfg.extra-substituters;
      } // (lib.optionalAttrs config.fmf.tools.direnv.enable {
        keep-outputs = true;
        keep-derivations = true;
      });

      gc = {
        automatic = true;
        dates = "weekly";
        options = "--delete-older-than 30d";
      };

      # flake-utils-plus
      generateRegistryFromInputs = true;
      generateNixPathFromInputs = true;
      linkInputs = true;
    };
    fmf.services.identity.vault-agent.services.copyNETRC = {
      settings = {
        vault.address = cfg.vault-address;
        auto_auth = {
          method = [{
            type = "approle";
            config = {
              role_id_file_path = cfg.role-id;
              secret_id_file_path = cfg.secret-id;
              remove_secret_id_file_after_reading = false;
            };
          }];
        };
      };
      secrets = {
        file = {
          files = {
            "netrc" = {
              text = ''
                {{ with secret "${cfg.vault-path}" }}{{ if eq "${cfg.kvVersion}" "v1" }}{{ .Data.netrc }}{{ else }}{{ .Data.data.netrc }}{{ end }}{{ end }} '';
              permissions = "0600";
              change-action = "restart";
            };
          };
        };
      };
    };
  };
}
