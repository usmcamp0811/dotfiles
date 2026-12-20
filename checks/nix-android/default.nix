# nix-android integration (docs/NIX-ANDROID.md): discovery, modules, safe defaults, lock validation
# and the android-rebuild safety policy. Needs no phone, adb or network.
#   nix build .#checks.x86_64-linux.nix-android
{
  inputs,
  lib,
  pkgs,
  ...
}: let
  inherit (pkgs.stdenv.hostPlatform) system;
  inherit (inputs.self) androidConfigurations robotnixConfigurations nixosConfigurations;
  example = androidConfigurations.example-eos-phone;
  exampleLock = inputs.self.outPath + "/systems/android/example-eos-phone/apps.lock.json";

  # A nix-android device built like mkNixAndroidConfigurations builds one, with FMF's modules.
  device = modules: lockFile:
    inputs.nix-android.lib.mkDevice {
      system = "x86_64-linux";
      modules = builtins.attrValues inputs.self.nixAndroidModules ++ [{device.name = "check";}] ++ modules;
      inherit lockFile;
    };
  emptyLock = builtins.toFile "empty-apps.lock.json" (builtins.toJSON {
    abi = "arm64-v8a";
    lockedAt = 0;
    packages = {};
  });
  # The example lock with one package's entry changed.
  alteredLock = package: attrs: let
    lock = lib.importJSON exampleLock;
  in
    builtins.toFile "altered-apps.lock.json" (builtins.toJSON (lock
      // {
        packages = lock.packages // {${package} = lock.packages.${package} // attrs;};
      }));
  # Instantiating the manifest runs every evaluation-time check, including lock validation.
  evaluates = d: (builtins.tryEval (builtins.seq d.manifest.drvPath true)).success;

  defaults = (device [] emptyLock).config;
  keyboardOn =
    (device [
        {
          fmf.apps.futo-keyboard = {
            enable = true;
            defaultInputMethod = true;
            voiceInput = false;
          };
        }
      ]
      emptyLock)
    .config;
  # fmf.files accepts /sdcard/ paths of safe characters only.
  filesAccepted = target:
    (builtins.tryEval (builtins.deepSeq
      (device [
          {
            fmf.files = [
              {
                source = ./default.nix;
                inherit target;
              }
            ];
          }
        ]
        emptyLock).config.fmf.files
      true))
    .success;
  keyboardVoice =
    (device [
        {
          fmf.apps.futo-keyboard = {
            enable = true;
            voiceInput = true;
          };
        }
      ]
      emptyLock).config;
  futo = "org.futo.inputmethod.latin";

  # The FMF wrapper built against a stub upstream that records how it was called.
  stubUpstream = pkgs.writeShellScriptBin "android-rebuild" ''
    printf 'ANDROID_SERIAL=%s\n' "''${ANDROID_SERIAL-unset}" >>"$STUB_LOG"
    printf '%s\n' "$@" >>"$STUB_LOG"
    if [ "$1" = plan ]; then
      for p in ''${STUB_UNDECLARED:-}; do echo "note: undeclared third-party package: $p (apps.cleanup = \"report\")" >&2; done
      exit "''${STUB_PLAN_STATUS:-0}"
    fi
    if [ "$1" = switch ]; then exit "''${STUB_SWITCH_STATUS:-0}"; fi
  '';
  # A fake phone for fmf.files: shared storage is the directory $FAKE_PHONE.
  fakeAdb = pkgs.writeShellScript "adb" ''
    shift 2 # -s SERIAL
    case "$1 $2" in
    "shell sha256sum") [ -f "$FAKE_PHONE$3" ] && ${pkgs.coreutils}/bin/sha256sum "$FAKE_PHONE$3" ;;
    "shell mkdir") ${pkgs.coreutils}/bin/mkdir -p "$FAKE_PHONE$4" ;;
    push*) ${pkgs.coreutils}/bin/cp "$2" "$FAKE_PHONE$3" ;;
    "uninstall --user") echo "$4" >>"$FAKE_PHONE/uninstalled" ;;
    *) echo "fake adb: unexpected: $*" >&2; exit 1 ;;
    esac
  '';
  wrapper = pkgs.callPackage (inputs.self.outPath + "/packages/scripts/android-rebuild") {
    inherit inputs;
    adb = fakeAdb;
    upstream = stubUpstream;
  };
  # Upstream exports its CLI for x86_64-linux and aarch64-darwin only.
  upstream = inputs.nix-android.packages.${system}.android-rebuild or null;
in
  # Assertions sit inside the build so listing checks (`nix flake show`) does not evaluate them.
  pkgs.runCommand "nix-android" {nativeBuildInputs = [pkgs.util-linux pkgs.diffutils];} (
    # Discovery: each tool finds only its own entry point, and neither is a NixOS host.
    assert lib.assertMsg (androidConfigurations ? example-eos-phone) "androidConfigurations lacks example-eos-phone";
    assert lib.assertMsg (!(androidConfigurations ? example-pixel-6-pro)) "a Robotnix device leaked into androidConfigurations";
    assert lib.assertMsg (robotnixConfigurations ? example-pixel-6-pro) "the Robotnix example is missing from robotnixConfigurations";
    assert lib.assertMsg (!(robotnixConfigurations ? example-eos-phone)) "a nix-android device leaked into robotnixConfigurations";
    assert lib.assertMsg (!(nixosConfigurations ? example-eos-phone)) "a nix-android device became a NixOS host";
    # The example evaluates, names itself after its directory and validates against its lock.
    assert example.config.device.name == "example-eos-phone";
    assert example.config.device.abi == "arm64-v8a";
    assert lib.assertMsg (evaluates example) "the example manifest does not instantiate";
    assert example.config.apps.cleanup == "report";
    assert example.config.apps.fdroid.repos.futo.packages == [futo];
    assert lib.sort lib.lessThan (builtins.attrNames example.apks) == ["dev.imranr.obtainium.fdroid" "org.fdroid.fdroid" futo];
    # Upstream's defaults are additive. A pin update that changes them must fail here.
    assert defaults.apps.cleanup == "none";
    assert defaults.apps.updaters.reown == false;
    assert defaults.android.packages.disabled == [] && defaults.android.packages.suspended == [];
    assert defaults.android.darkMode == null && defaults.android.privateDns == null;
    assert lib.all (role: role == null) (builtins.attrValues defaults.android.defaultApps);
    assert defaults.android.inputMethod.default == null && defaults.android.permissions == {};
    # FMF modules do nothing until enabled, then add exactly their declarations.
    assert defaults.apps.fdroid.repos == {};
    assert keyboardOn.apps.fdroid.repos.futo.url == "https://app.futo.org/fdroid/repo";
    assert keyboardOn.android.inputMethod.default == "${futo}/.LatinIME";
    assert keyboardOn.android.inputMethod.enabled == ["${futo}/.LatinIME"];
    assert keyboardOn.android.permissions.${futo}.revoke == ["android.permission.RECORD_AUDIO"];
    assert keyboardVoice.android.permissions.${futo}.grant == ["android.permission.RECORD_AUDIO"];
    assert keyboardVoice.android.inputMethod.default == null && !(defaults.android.permissions ? ${futo});
    assert defaults.fmf.files == [];
    assert example ? fmfFiles && lib.isDerivation example.fmfFiles;
    assert lib.assertMsg (filesAccepted "/sdcard/Pictures/Wallpapers/home.jpg") "a valid fmf.files target was rejected";
    assert lib.all (target: lib.assertMsg (!(filesAccepted target)) "fmf.files accepted ${target}") [
      "/data/local/tmp/x"
      "/sdcard/../data/x"
      "/sdcard/.hidden/x"
      "/sdcard/a b.jpg"
      "/sdcard/x;rm -rf /sdcard"
      "/sdcard/"
    ];
    # Lock validation: evaluation refuses a declared app the lock does not cover, a lock URL outside
    # the F-Droid repository, a lock without a signer, and a lock for another ABI.
    assert lib.assertMsg (!(evaluates (device [{apps.fdroid.packages = ["org.fdroid.fdroid"];}] emptyLock))) "an unlocked app was accepted";
    assert lib.assertMsg (!(evaluates (device [{apps.fdroid.packages = ["org.fdroid.fdroid"];}]
        (alteredLock "org.fdroid.fdroid" {url = "https://mirror.example.com/org.fdroid.fdroid.apk";}))))
    "a lock URL outside the repository was accepted";
    assert lib.assertMsg (!(evaluates (device [{apps.release."dev.imranr.obtainium.fdroid".github = "ImranR98/Obtainium";}]
        (alteredLock "dev.imranr.obtainium.fdroid" {signerSha256 = [];}))))
    "a lock entry without a signer was accepted";
    assert lib.assertMsg (!(evaluates (device [{device.abi = "x86_64";}] emptyLock))) "a lock for another ABI was accepted"; ''
      # Management command: the packaged wrapper runs and documents the policy.
      ${lib.optionalString (upstream != null) ''
        ${inputs.self.packages.${system}.android-rebuild}/bin/android-rebuild --help | grep -Fq "FMF policy"
      ''}
      bash ${./test-android-rebuild.sh} ${wrapper}/bin/android-rebuild ${lib.optionalString (upstream != null) "${upstream}/bin/android-rebuild"}
      touch $out
    ''
  )
