# Signs the app with the permanent key. Android installs an update only if it has the same key as the installed app.
# UNSIGNED_APK is set by default.nix.
if [ $# -ne 3 ]; then
  echo "usage: dement-street-wallpaper KEYSTORE PASSWORD_FILE OUTPUT.apk" >&2
  exit 1
fi
apksigner sign --ks "$1" --ks-pass "file:$2" --v4-signing-enabled false --out "$3.new" "$UNSIGNED_APK"
apksigner verify --print-certs "$3.new"
chmod 0644 "$3.new"
mv "$3.new" "$3" # the website never sees half a file
echo "signed: $3"
