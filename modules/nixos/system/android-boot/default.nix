{ config
, lib
, pkgs
, ...
}:
let
  cfg = config.fmf.system.android-boot;

  # One script builds the boot image for both the first fastboot flash
  # (system.build.androidBootImage) and every later `nixos-rebuild switch`
  # (the install hook), so both paths produce identical images.
  mkBootImage = pkgs.writeShellApplication {
    name = "fmf-mk-android-bootimg";
    runtimeInputs = [ pkgs.android-tools pkgs.gzip pkgs.coreutils ];
    text = ''
      if [ "$#" -ne 2 ]; then
        echo "usage: fmf-mk-android-bootimg <system-toplevel> <output-boot.img>" >&2
        exit 2
      fi
      toplevel=$1
      out=$2
      dtb="$toplevel/dtbs/${config.hardware.deviceTree.name}"
      if [ ! -f "$dtb" ]; then
        echo "error: device tree $dtb not found; check hardware.deviceTree.name" >&2
        exit 1
      fi

      # Header v2 has 512 + 1024 bytes for the command line; mkbootimg splits it.
      cmdline="init=$toplevel/init $(cat "$toplevel/kernel-params")"
      if [ "''${#cmdline}" -gt 1535 ]; then
        echo "error: kernel command line is ''${#cmdline} bytes; the boot image allows 1535" >&2
        exit 1
      fi

      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      # Android bootloaders take a gzip-compressed arm64 Image.
      gzip -9n < "$toplevel/kernel" > "$work/kernel.gz"

      mkbootimg \
        --header_version ${toString cfg.headerVersion} \
        --kernel "$work/kernel.gz" \
        --ramdisk "$toplevel/initrd" \
        --dtb "$dtb" \
        --cmdline "$cmdline" \
        --base ${cfg.offsets.base} \
        --kernel_offset ${cfg.offsets.kernel} \
        --ramdisk_offset ${cfg.offsets.ramdisk} \
        --tags_offset ${cfg.offsets.tags} \
        --dtb_offset ${cfg.offsets.dtb} \
        --pagesize ${toString cfg.pageSize} \
        ${lib.escapeShellArgs cfg.extraArgs} \
        --output "$out"
    '';
  };

  # Called by switch-to-configuration (`nixos-rebuild switch` or `boot`) with the
  # new system's toplevel. Writes the image to the boot partition of the slot
  # that the bootloader booted. It never changes the active slot.
  installHook = pkgs.writeShellApplication {
    name = "fmf-install-android-bootimg";
    runtimeInputs = [ mkBootImage pkgs.util-linux pkgs.coreutils pkgs.gnused ];
    text = ''
      toplevel=$1

      # Qualcomm ABL keeps each slot's state in GPT attribute bits 48-55 of its boot
      # partition; bit 50 is "active". Read-only: sfdisk --part-attrs only prints them.
      slot_from_partition_table() {
        active=()
        for s in a b; do
          part=$(readlink -f "/dev/disk/by-partlabel/${cfg.partitionLabel}_$s")
          if [ ! -b "$part" ]; then
            echo "error: ${cfg.partitionLabel}_$s does not exist" >&2
            exit 1
          fi
          disk="/dev/$(lsblk -no PKNAME "$part")"
          number=$(cat "/sys/class/block/$(basename "$part")/partition")
          bits=$(sfdisk --part-attrs "$disk" "$number" | sed -n 's/.*GUID://p')
          echo "${cfg.partitionLabel}_$s ($part): GPT attribute bits [$bits]" >&2
          case ",$bits," in
            *,50,*) active+=("_$s") ;;
          esac
        done
        if [ "''${#active[@]}" -ne 1 ]; then
          echo "error: expected exactly one active slot (GPT bit 50), found ''${#active[@]}: ''${active[*]}" >&2
          exit 1
        fi
        echo "''${active[0]}"
      }

      suffix=$(sed -n 's/.*androidboot\.slot_suffix=\([^ ]*\).*/\1/p' /proc/cmdline)
      ${lib.optionalString cfg.slotFromPartitionTable ''
        if [ -z "$suffix" ]; then
          suffix=$(slot_from_partition_table)
          echo "androidboot.slot_suffix is not in /proc/cmdline; active slot from the partition table: $suffix" >&2
        fi
      ''}
      if [ -z "$suffix" ]; then
        echo "error: androidboot.slot_suffix is not in /proc/cmdline." >&2
        echo "This hook supports only A/B devices started by their Android bootloader." >&2
        echo "On a Qualcomm device whose bootloader omits it, set fmf.system.android-boot.slotFromPartitionTable." >&2
        exit 1
      fi
      partition="/dev/disk/by-partlabel/${cfg.partitionLabel}$suffix"
      if [ ! -b "$partition" ]; then
        echo "error: boot partition $partition does not exist" >&2
        exit 1
      fi

      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      fmf-mk-android-bootimg "$toplevel" "$work/boot.img"

      image_size=$(stat -c %s "$work/boot.img")
      partition_size=$(blockdev --getsize64 "$partition")
      if [ "$image_size" -gt "$partition_size" ]; then
        echo "error: boot image ($image_size bytes) is larger than $partition ($partition_size bytes)" >&2
        exit 1
      fi

      dd if="$work/boot.img" of="$partition" bs=1M conv=fsync status=none
      echo "Installed boot image for $toplevel on $partition"
    '';
  };
in
{
  options.fmf.system.android-boot = {
    enable = lib.mkEnableOption ''
      booting NixOS from an Android boot image (boot.img) on an A/B device with an
      unlocked Android bootloader. `nixos-rebuild switch` and `boot` write the new
      image to the boot partition of the running slot'';

    headerVersion = lib.mkOption {
      type = lib.types.ints.between 0 2;
      example = 2;
      description = "Boot image header version that the device bootloader expects.";
    };

    pageSize = lib.mkOption {
      type = lib.types.ints.positive;
      example = 4096;
      description = "Flash page size of the boot image (mkbootimg --pagesize).";
    };

    offsets = lib.mapAttrs
      (name: _: lib.mkOption {
        type = lib.types.str;
        example = "0x00000000";
        description = "Boot image ${name} address or offset, as passed to mkbootimg.";
      })
      { base = null; kernel = null; ramdisk = null; tags = null; dtb = null; };

    extraArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "--os_version" "99.87.36" "--os_patch_level" "2099-12-31" ];
      description = "Extra mkbootimg arguments.";
    };

    slotFromPartitionTable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        When the kernel command line has no `androidboot.slot_suffix` (some bootloaders,
        for example the Fairphone 6's, never pass it), find the active slot from the
        "active" GPT attribute (bit 50) of `<partitionLabel>_a` and `_b`. This is the
        Qualcomm ABL convention; enable it only on Qualcomm devices. The hook stops if
        neither or both slots are marked active. It only reads the attributes.
      '';
    };

    partitionLabel = lib.mkOption {
      type = lib.types.str;
      default = "boot";
      description = "GPT label of the boot partition without the slot suffix (`_a` or `_b`).";
    };

    # Read by the `phone-install` command (packages/scripts/phone-install) from the
    # install bundle (system.build.installBundle in fmf.system.mobile-root).
    install = {
      products = lib.mkOption {
        type = lib.types.nonEmptyListOf lib.types.str;
        example = [ "FP6" ];
        description = "Accepted values of `fastboot getvar product`. The installer refuses any other device.";
      };
      requiredPartitions = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "boot_a" "boot_b" "userdata" "modemst1" "modemst2" "fsg" "persist" ];
        description = ''
          Partitions that must exist (`fastboot getvar partition-size:<name>`) before the installer
          writes anything. Use it to confirm the expected partition layout, including the
          calibration and modem partitions that the installer must not touch.
        '';
      };
      erase = lib.mkOption {
        type = lib.types.listOf (lib.types.enum [ "dtbo" "vbmeta" ]);
        default = [ ];
        example = [ "dtbo" ];
        description = ''
          Android OS partitions to erase in the active slot (`<name>_<slot>`) during installation,
          for example `dtbo`, whose overlays do not match a mainline device tree. Only these
          slotted OS partitions, which a stock factory image restores, are allowed.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = config.hardware.deviceTree.name != null;
      message = "fmf.system.android-boot needs hardware.deviceTree.name (for example \"qcom/<board>.dtb\").";
    }];

    hardware.deviceTree.enable = true;
    boot.loader.external = {
      enable = true;
      installHook = lib.getExe installHook;
    };
    environment.systemPackages = [ mkBootImage ];

    # Boot image for the first `fastboot flash boot`. Use the image that comes
    # from the same configuration as the root filesystem.
    system.build.androidBootImage = pkgs.runCommand "android-boot.img" { } ''
      ${lib.getExe mkBootImage} ${config.system.build.toplevel} $out
    '';
  };
}
