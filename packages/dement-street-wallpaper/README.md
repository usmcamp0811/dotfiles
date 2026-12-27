# Dement Street live wallpaper

An Android live wallpaper that shows the moving street of [weather.dementstreet.com](https://weather.dementstreet.com), in the
weather there now. People get it from [dementstreet.com/wallpaper](https://dementstreet.com/wallpaper). It needs Android 13.

<img src="../websites/dement-street-traffic/src/dement_street_traffic/site/img/dement-street-day.png" width="220" alt="The wallpaper by day: a person walks a dog on the road, a car comes from behind, with houses, the Huntsville skyline and the sun"> <img src="../websites/dement-street-traffic/src/dement_street_traffic/site/img/dement-street-night.png" width="220" alt="The same street on a cold night: the person has a coat, a hat and a scarf, and the moon, stars and the space station are in the sky">

The street by day and on a cold night. On the phone it moves:

- People, dogs, bicycles and cars go past. The sky and the clothes follow the weather: umbrellas in the rain, and hats and
  scarves in the cold. Around Christmas, some people wear a Santa hat.
- Cars, pickups, and now and then a truck at work drive past: the mail, a parcel van, or by day the trash truck.
- Some people carry groceries home from Star Market. The store is to the left, so only people who walk to the right have bags.
- The sun and the moon are where they really are over Huntsville, with the real sunset and the real phase of the moon.
- The International Space Station crosses the sky while people in Huntsville can see it.

## How it works

- `wallpaper.py` of the [website](../websites/dement-street-traffic/README.md) makes a page with only the drawing. The app has that
  page inside. It asks Open-Meteo for the weather every 15 minutes, and wheretheiss.at for the orbit of the space station at
  most twice a day.
- `java/StreetWallpaper.java`: a wallpaper has a surface but no views. So a WebView shows the page on a virtual display, and
  that display draws on the surface. Everything stops when the wallpaper is not visible.
- `java/Choose.java`: the app icon opens Android's own preview, which has the button to set the wallpaper.
- `default.nix` builds the app without Gradle and without Google's SDK, against Robolectric's build of AOSP (Apache 2.0).

## Release a version

Commit and push the change, and deploy the website. There is no separate step for the app: the deploy builds it, signs it with
the permanent key and puts it on the website. The host's configuration does this and has the key, not this repository.

Android shows the version in **App info**, for example `1.6-3f9a2c1`. The build adds the part after `-`: a checksum of the drawing and
the code, which changes when the app changes. It is not a commit. To see the version on the website:

```bash
curl -so /tmp/dement-street.apk https://dementstreet.com/wallpaper/dement-street.apk
nix shell nixpkgs#aapt -c aapt2 dump badging /tmp/dement-street.apk | head -1
```

Increase `versionCode` and `versionName` in `AndroidManifest.xml` when people must be able to see that they have a new version.
Never decrease `versionCode`: Android refuses to install a lower one over a higher one.

The key must stay the same. Without it, nobody can update an installed app: people must remove it and install a new one.

To try a change on your own phone first, sign it with a key of your own. Remove the app from the phone before and after,
because the key is different:

```bash
# Run in the root of this repository, with the phone connected
nix shell nixpkgs#jdk_headless nixpkgs#android-tools
printf 'testing' > /tmp/test-password
keytool -genkeypair -keystore /tmp/test.jks -storepass testing -alias test -keyalg RSA -dname CN=test
nix run .#dement-street-wallpaper -- /tmp/test.jks /tmp/test-password /tmp/dement-street.apk
adb install /tmp/dement-street.apk
```

## Troubleshooting

| Symptom | Cause |
| --- | --- |
| The build stops with `weather.html changed` | `wallpaper.py` did not find a part of the page. Compare its search texts with `weather.html`. |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | The installed app has a different key. Remove it first. |
| The wallpaper is blank | `adb logcat -s DementStreet` shows the messages of the page. |
