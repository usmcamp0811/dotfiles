# Example nix-android phone: apps and settings for a phone that already runs Android (for example
# /e/OS with a locked bootloader). Guide: docs/NIX-ANDROID.md in FMF.
#
# This directory is copied by `nix flake init -t <fmf>#nix-android-phone`. In a flake that uses
# FMF's mkNixAndroidConfigurations, the directory name is the output name:
# androidConfigurations.example-eos-phone. The lock beside this file (apps.lock.json) pins every
# downloaded APK by hash and signer. Refresh it with:
#   android-rebuild update --flake .#example-eos-phone --lock systems/android/example-eos-phone/apps.lock.json
# Review and apply (read every plan line before you confirm):
#   android-rebuild plan   --flake .#example-eos-phone --serial <SERIAL>
#   android-rebuild switch --flake .#example-eos-phone --serial <SERIAL>
{
  # Real phones are arm64-v8a (the default). The lock must be resolved for the same ABI.
  device.abi = "arm64-v8a";

  apps = {
    # Main F-Droid repository: signed index, hash-locked, installed without user interaction.
    fdroid.packages = ["org.fdroid.fdroid"];

    # Third-party F-Droid repository: the FMF module adds FUTO's repository (URL and fingerprint)
    # and the keyboard package. See modules/nix-android/futo-keyboard/README.md.
    # A repository without a module is declared directly:
    #   fdroid.repos.<name> = { url = "https://..."; fingerprint = "<64 hex>"; packages = [ ... ]; };

    # Official upstream APK: the developer's GitHub releases. The first lock records the signer; a
    # later update refuses a different signer unless you allow the rotation explicitly.
    release."dev.imranr.obtainium.fdroid".github = "ImranR98/Obtainium";

    # Attended installation: proprietary apps from the Google Play catalogue. On /e/OS, App Lounge
    # installs them; the user signs in and confirms. nix-android only checks that they are present
    # and stops switch until they are. `android-rebuild assist` opens the next missing one.
    play = ["com.spotify.music"];

    # Apps that a person installs from another source (vendor download, private beta):
    # attended = [ "com.example.private-beta" ];

    # "none" (default) leaves undeclared apps alone. "report" also leaves them alone but lists them
    # in every plan, which shows drift. "uninstall" removes them: FMF's android-rebuild refuses it
    # unless switch is run with --allow-uninstall.
    cleanup = "report";
  };

  fmf.apps.futo-keyboard = {
    enable = true;
    defaultInputMethod = true;
    voiceInput = false;
  };

  android = {
    darkMode = true;

    # Runtime permissions, per app. Only permissions the app requests can be granted.
    permissions."org.fdroid.fdroid".grant = ["android.permission.POST_NOTIFICATIONS"];

    # Let an app run in the background without battery-optimization delays (here: Obtainium's
    # update checks; in practice messaging and VPN apps). List each app; never exempt everything.
    # The exemption is not removed when the entry is deleted: use `unexempt` to remove it.
    batteryOptimization.exempt = ["dev.imranr.obtainium.fdroid"];

    # Raw Android settings (global, secure, system). Keys depend on the Android version: check each
    # key with `adb shell settings get system <key>` first.
    settings.system.screen_off_timeout = 60000;
  };
}
