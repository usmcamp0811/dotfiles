# Dement Street live wallpaper

An Android live wallpaper that shows the moving street of [weather.dementstreet.com](https://weather.dementstreet.com), in the
weather there now. People get it from [dementstreet.com/wallpaper](https://dementstreet.com/wallpaper). It needs Android 13.

<img src="../dement-street-traffic/src/dement_street_traffic/site/img/dement-street-day.png" width="220" alt="The wallpaper by day: a person walks a dog on the road, a car comes from behind, with houses and the Huntsville skyline"> <img src="../dement-street-traffic/src/dement_street_traffic/site/img/dement-street-night.png" width="220" alt="The same street at night, with a dark purple sky and lit windows">

The street by day and at night. On the phone it moves: people, bicycles and cars go past, and the sky and the clothes follow the
weather.

## How it works

- `wallpaper.py` of the [website](../dement-street-traffic/README.md) makes a page with only the drawing. The app has that
  page inside, and asks Open-Meteo for the weather every 15 minutes.
- `java/StreetWallpaper.java`: a wallpaper has a surface but no views. So a WebView shows the page on a virtual display, and
  that display draws on the surface. Everything stops when the wallpaper is not visible.
- `java/Choose.java`: the app icon opens Android's own preview, which has the button to set the wallpaper.
- `default.nix` builds the app without Gradle and without Google's SDK, against Robolectric's build of AOSP (Apache 2.0).

## Release a version

You need the keystore `dement-street.jks` and its password. They are not in this repository. Without them, nobody can update an
installed app: people must remove it and install a new one.

1. Increase `versionCode` and `versionName` in `AndroidManifest.xml`. Commit and push.
2. Build and sign it. The command asks for the password:

   ```bash
   # Run in the root of this repository, on the computer that has the keystore
   mkdir -p packages/dement-street-traffic/src/dement_street_traffic/site/app
   nix run .#dement-street-wallpaper -- ~/keys/dement-street.jks \
     packages/dement-street-traffic/src/dement_street_traffic/site/app/dement-street.apk
   ```

   The last line starts with `signed:`. The SHA-256 digest of the certificate must be the same for every version.
3. Install it on a phone with `adb install -r <file>`, and look at it.
4. Commit and push the signed app. The website has it after the next deploy.

## Troubleshooting

| Symptom | Cause |
| --- | --- |
| The build stops with `weather.html changed` | `wallpaper.py` did not find a part of the page. Compare its search texts with `weather.html`. |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | The installed app has a different key. Remove it first. |
| The wallpaper is blank | `adb logcat -s DementStreet` shows the messages of the page. |
