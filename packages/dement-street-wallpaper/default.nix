# The Dement Street live wallpaper for Android, and the command that signs it. README.md has the release steps.
{
  aapt,
  apksigner,
  fetchurl,
  jdk17_headless,
  lib,
  python3,
  runCommand,
  writeShellApplication,
  zip,
  ...
}: let
  # AOSP as one jar, from the Robolectric project (Apache 2.0): Google's SDK and its licence are not necessary.
  android = fetchurl {
    url = "https://repo1.maven.org/maven2/org/robolectric/android-all/15-robolectric-14663667/android-all-15-robolectric-14663667.jar";
    hash = "sha256-kKrtOx88u7derSTSpYQfMt25foS3E1+N/k6kldBqJrs=";
  };
  r8 = fetchurl {
    url = "https://dl.google.com/dl/android/maven2/com/android/tools/r8/9.6.3/r8-9.6.3.jar";
    hash = "sha256-G2oa4uCIx4ISVsceHl33sNCx5O05e+3neb/hFnVIlaw=";
  };
  website = ../websites/dement-street-traffic/src/dement_street_traffic;

  unsigned =
    runCommand "dement-street-unsigned.apk" {
      nativeBuildInputs = [aapt jdk17_headless python3 zip];
    } ''
      mkdir assets classes dex
      python3 -I ${website}/wallpaper.py ${website}/site/weather.html > assets/street.html
      # Android's app info shows for example 1.6-3f9a2c1. The second part changes with everything that is in the app.
      id=$(cat assets/street.html ${./java}/*.java $(find ${./res} -type f | sort) | sha256sum | cut -c1-7)
      sed "s/android:versionName=\"[^\"]*/&-$id/" ${./AndroidManifest.xml} > AndroidManifest.xml
      aapt2 compile --dir ${./res} -o res.zip
      aapt2 link -I ${android} --manifest AndroidManifest.xml -A assets -o app.apk res.zip
      # The Android jar has no java.lang and so on: those come from the JDK.
      javac -nowarn -source 8 -target 8 -classpath ${android} -d classes ${./java}/*.java
      java -cp ${r8} com.android.tools.r8.D8 --min-api 33 --lib ${jdk17_headless.home} --lib ${android} \
        --output dex $(find classes -name '*.class')
      (cd dex && zip -q ../app.apk classes.dex)
      # Android refuses the app if resources.arsc is compressed or not aligned to 4 bytes.
      python3 -I ${./check-alignment.py} app.apk
      cp app.apk $out
    '';
in
  writeShellApplication {
    name = "dement-street-wallpaper";
    runtimeInputs = [apksigner];
    runtimeEnv.UNSIGNED_APK = unsigned;
    text = builtins.readFile ./sign.sh;
    meta = {
      description = "Sign the Dement Street live wallpaper for Android";
      mainProgram = "dement-street-wallpaper";
      platforms = lib.platforms.linux;
    };
  }
