{ config
, lib
, pkgs
, ...
}:
let
  cfg = config.fmf.system.mobile-root;
  # Snowfall's module wrapper passes only the standard arguments, so read
  # extendModules from the module system instead of the argument list.
  inherit (config._module.args) extendModules;
  luks = cfg.encryption == "luks";
  mapperDevice = "/dev/mapper/${cfg.luks.name}";
  registrationFile = "/nix-path-registration";
in
{
  options.fmf.system.mobile-root = {
    enable = lib.mkEnableOption ''
      a phone root filesystem: ext4 on one partition (normally Android's `userdata`),
      optionally inside LUKS2 that is unlocked with the unl0kr on-screen keyboard'';

    device = lib.mkOption {
      type = lib.types.str;
      default = "/dev/disk/by-partlabel/userdata";
      description = "Partition that holds the root filesystem or its LUKS2 container.";
    };

    encryption = lib.mkOption {
      type = lib.types.enum [ "none" "luks" ];
      description = ''
        Installation profile. `"luks"` is the production profile: ext4 inside LUKS2,
        unlocked in stage 1 with unl0kr. `"none"` is the bring-up profile: plain ext4
        for hardware validation only. The bring-up build of any configuration is also
        available as `system.build.bringUp`.
      '';
    };

    luks.name = lib.mkOption {
      type = lib.types.str;
      default = "cryptroot";
      description = "Device-mapper name of the opened LUKS2 container.";
    };
  };

  config = lib.mkIf cfg.enable {
    fileSystems."/" = {
      device = if luks then mapperDevice else cfg.device;
      fsType = "ext4";
      # The installed image is only as large as its contents. Grow ext4 to the end
      # of the partition (or of the LUKS2 data segment, which fills the partition).
      autoResize = true;
    };

    boot.initrd.luks.devices = lib.mkIf luks {
      ${cfg.luks.name} = {
        inherit (cfg) device;
        allowDiscards = true;
      };
    };
    # Touch unlock. unl0kr also reads hardware keyboards that the initrd can drive.
    boot.initrd.unl0kr.enable = luks;

    # Refuse to activate a configuration whose root layout differs from the
    # running one: the next boot would not find its root filesystem.
    system.preSwitchChecks.fmfMobileRootLayout = ''
      root_source=$(${lib.getExe' pkgs.util-linux "findmnt"} -no SOURCE /)
      ${if luks then ''
        if [ "$root_source" != "${mapperDevice}" ]; then
          echo "error: this configuration expects / on ${mapperDevice} (LUKS2), but / is $root_source." >&2
          echo "Reinstall with the production images instead of switching (see fmf docs/MOBILE.md)." >&2
          exit 1
        fi
      '' else ''
        if [ "$(readlink -f "$root_source")" != "$(readlink -f "${cfg.device}")" ]; then
          echo "error: this configuration expects unencrypted / on ${cfg.device}, but / is $root_source." >&2
          exit 1
        fi
      ''}
    '';

    # Root filesystem image for the first install. It holds the system closure
    # and nothing secret. The installation procedure adds the LUKS2 container
    # and any local secret files outside the Nix store.
    system.build.rootfsImage = pkgs.callPackage "${pkgs.path}/nixos/lib/make-ext4-fs.nix" {
      storePaths = [ config.system.build.toplevel ];
      volumeLabel = "nixos";
    };

    # Everything the `phone-install` command (packages/scripts/phone-install) needs: the boot
    # image, the root image and install.json, which describes the device and the profile.
    # The boot image is also the recovery image (`fastboot boot boot.img`).
    system.build.installBundle =
      let
        boot = config.fmf.system.android-boot;
        plan = {
          formatVersion = 1;
          host = config.networking.hostName;
          profile = cfg.encryption;
          products = boot.install.products;
          requiredPartitions = boot.install.requiredPartitions;
          erase = boot.install.erase;
          bootPartition = boot.partitionLabel;
          userdataPartition = lib.removePrefix "/dev/disk/by-partlabel/" cfg.device;
          luksSectorSize = 4096;
          # Written into the image on the installing computer, never into the store.
          hashedPasswordFile = config.fmf.user.hashedPasswordFile;
          system = config.system.build.toplevel;
        };
      in
      pkgs.runCommand "${config.networking.hostName}-install-${cfg.encryption}" { } ''
        mkdir $out
        ln -s ${config.system.build.androidBootImage} $out/boot.img
        ln -s ${config.system.build.rootfsImage} $out/rootfs.img
        cp ${pkgs.writeText "install.json" (builtins.toJSON plan)} $out/install.json
      '';

    assertions = [{
      assertion = config.fmf.system.android-boot.enable;
      message = "fmf.system.mobile-root needs fmf.system.android-boot (the install bundle contains its boot image).";
    }
    {
      assertion = lib.hasPrefix "/dev/disk/by-partlabel/" cfg.device;
      message = "fmf.system.mobile-root.device must be a /dev/disk/by-partlabel/ path; the installer flashes that partition by name.";
    }];

    # The same configuration with the bring-up (unencrypted) profile.
    system.build.bringUp = (extendModules {
      modules = [{ fmf.system.mobile-root.encryption = lib.mkForce "none"; }];
    }).config.system.build;

    # First boot of an installed image: register the store paths that the image
    # contains, then create the system profile so nixos-rebuild works.
    # Same steps as nixpkgs' sd-image module.
    systemd.services.fmf-register-nix-paths = {
      description = "Register the Nix store paths of the installed image";
      unitConfig = {
        DefaultDependencies = false;
        ConditionPathExists = registrationFile;
      };
      wantedBy = [ "sysinit.target" ];
      before = [ "sysinit.target" "shutdown.target" "nix-daemon.socket" "nix-daemon.service" ];
      after = [ "local-fs.target" ];
      conflicts = [ "shutdown.target" ];
      restartIfChanged = false;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        ${lib.getExe' config.nix.package.out "nix-store"} --load-db < ${registrationFile}
        touch /etc/NIXOS
        ${lib.getExe' config.nix.package.out "nix-env"} -p /nix/var/nix/profiles/system --set /run/current-system
        rm -f ${registrationFile}
      '';
    };
  };
}
