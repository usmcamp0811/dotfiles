# Intel N100 4-LAN Router Hardware Configuration
{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}: {
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  # Intel N100 (Alder Lake-N) CPU
  boot.kernelModules = ["kvm-intel"];
  boot.extraModulePackages = [];

  # Bootloader configuration - using systemd-boot for UEFI
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # The initrd is systemd-based (the only kind since NixOS 26.11), for better USB device handling.

  # LUKS configuration for full disk encryption with USB keyfile
  boot.initrd.luks.devices."crypted" = {
    device = "/dev/disk/by-partlabel/disk-main-luks";
    keyFile = "/usbkey/persist.key";
    keyFileSize = 4096;  # 4KB key size
    allowDiscards = true;
    # fallbackToPassword is automatic with systemd stage 1
  };

  # Mount USB key in initrd using systemd fstab
  boot.initrd.systemd.contents."/etc/fstab".text = ''
    UUID=cea8f5b6-d40e-4043-b23d-c6326dab421b /usbkey ext4 ro 0 0
  '';

  # Create the mountpoint directory in initrd
  boot.initrd.systemd.emergencyAccess = true;  # Allow shell access if something fails

  # Ensure USB and filesystem modules are available in initrd
  boot.initrd.availableKernelModules = ["xhci_pci" "ahci" "nvme" "usbhid" "usb_storage" "sd_mod" "uas"];
  boot.initrd.kernelModules = ["ext4" "btrfs"];

  # All filesystems are defined in disko.nix
  # disko handles: /, /boot, /nix, /persist, and swap


  # Intel N100 specific optimizations
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

  # Enable firmware for network cards
  hardware.enableRedistributableFirmware = true;

  # Power management for efficiency
  powerManagement.cpuFreqGovernor = lib.mkDefault "powersave";

  # Network interface naming - Intel I226-V NICs
  # The N100 4-LAN typically has 4x Intel I226-V 2.5GbE NICs
  # Using predictable interface names
  boot.kernelParams = [
    "net.ifnames=1"
  ];

  # System architecture
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
