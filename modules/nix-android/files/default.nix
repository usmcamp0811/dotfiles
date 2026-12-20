# Files copied to the phone's shared storage by FMF's android-rebuild. See README.md.
{lib, ...}: {
  options.fmf.files = lib.mkOption {
    type = lib.types.listOf (lib.types.submodule {
      options = {
        source = lib.mkOption {
          type = lib.types.path;
          description = "File to copy, normally a path in the flake (for example ./wallpapers/home.jpg).";
        };
        target = lib.mkOption {
          # Shared storage only. No path segment starts with ".", so ".." cannot occur.
          type = lib.types.strMatching "/sdcard/([A-Za-z0-9_-][A-Za-z0-9._-]*/)*[A-Za-z0-9_-][A-Za-z0-9._-]*";
          description = "Destination on the phone, under /sdcard/ (letters, digits, '.', '_', '-' and '/').";
          example = "/sdcard/Pictures/Wallpapers/home.jpg";
        };
      };
    });
    default = [];
    description = ''
      Files that `android-rebuild switch` and `bootstrap` copy to the phone, after the plan is
      confirmed and before nix-android applies it. A file is copied when it is missing on the phone
      or its SHA-256 differs; nothing is ever deleted. `plan` lists the files it would copy.
    '';
  };
}
