# Signs the app with the permanent key from Vault, then commits and pushes it. README.md has the release steps.
# UNSIGNED_APK is set by default.nix.
stop() {
  echo "Stopped, nothing is pushed: $1" >&2
  exit 1
}
from_vault() { vault kv get -mount=secret/campground -field="$1" dement-street/signing-key; }
certificate() { apksigner verify --print-certs "$1" | grep -m1 -o 'SHA-256 digest: .*'; }
version_code() { aapt2 dump badging "$1" | grep -m1 -o "versionCode='[0-9]*'" | tr -dc 0-9; }

cd "$(git rev-parse --show-toplevel)"
app=packages/dement-street-traffic/src/dement_street_traffic/site/app/dement-street.apk
[ -f "$app" ] || stop "run this in the dotfiles repository"

# The app was built from the files here, so they must be the pushed ones.
git fetch -q origin nixos
[ -z "$(git status --porcelain -- packages)" ] || stop "packages/ has changes that are not committed"
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/nixos)" ] || stop "this checkout is not the same as origin/nixos: pull or push first"
[ "$(version_code "$UNSIGNED_APK")" -gt "$(version_code "$app")" ] ||
  stop "version code $(version_code "$app") is already signed: increase versionCode and versionName in AndroidManifest.xml"

work=$(mktemp -d) # only this user can read it
trap 'rm -rf "$work"' EXIT
from_vault keystore_base64 | base64 -d >"$work/key.jks" || stop "no key from Vault. Run 'vault login'"
from_vault password | apksigner sign --ks "$work/key.jks" --v4-signing-enabled false --out "$work/app.apk" "$UNSIGNED_APK" ||
  stop "the app is not signed"
# Android installs an update only if it has the same key as the installed app.
[ "$(certificate "$work/app.apk")" = "$(certificate "$app")" ] || stop "the key is not the key of the last version"

cp "$work/app.apk" "$app"
git commit -q -m "dement-street-wallpaper: signed app, version code $(version_code "$app")" -- "$app"
git push -q origin HEAD:nixos || {
  echo "The signed app is committed but not pushed. Run: git pull --rebase && git push origin HEAD:nixos" >&2
  exit 1
}
echo "Signed and pushed: $(git log -1 --format='%h %s')"
