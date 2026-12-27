# Signs the app with the permanent key. Android installs an update only if it has the same key as the installed app.
# UNSIGNED_APK is set by default.nix.
if [ $# -ne 2 ]; then
  echo "usage: dement-street-wallpaper KEYSTORE OUTPUT.apk" >&2
  exit 1
fi
apksigner sign --ks "$1" --v4-signing-enabled false --out "$2" "$UNSIGNED_APK"
apksigner verify --print-certs "$2"
echo "signed: $2"
