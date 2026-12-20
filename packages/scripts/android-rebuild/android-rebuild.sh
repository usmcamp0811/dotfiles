# android-rebuild (FMF): the upstream nix-android CLI with FMF's safety policy. See README.md.
#
# The command syntax is upstream's. This wrapper only refuses or confirms before it hands the
# unchanged arguments to upstream:
#   - every device command needs --serial on the command line (ANDROID_SERIAL is not accepted);
#   - switch and bootstrap need --flake REF#NAME, show the plan, and ask for "yes" on the terminal;
#   - a configuration with apps.cleanup = "uninstall" needs --allow-uninstall on switch/bootstrap;
#   - update needs --lock PATH (each device's lock is systems/android/<name>/apps.lock.json).
# It also copies the files listed in the configuration's fmf.files to the phone: plan lists the
# ones that are missing or different, and switch and bootstrap copy them after the confirmation,
# before upstream runs. Files are never deleted.
# Refusals exit 2, like upstream's refused preflight. Upstream's exit codes pass through unchanged.

# UPSTREAM is set by default.nix to the pinned upstream android-rebuild executable.
upstream=${UPSTREAM:?}
# ADB is set by default.nix to the same adb that upstream uses, so both talk to one adb server.
adb=${ADB:?}

refuse() {
  echo "android-rebuild (FMF): $*" >&2
  exit 2
}

cmd=${1:-}
case $cmd in
"" | help | -h | --help)
  "$upstream" --help
  cat <<'EOF'

FMF policy (this wrapper; see packages/scripts/android-rebuild/README.md in FMF):
  plan, switch, status, assist, bootstrap and import need --serial SERIAL on the command line.
  ANDROID_SERIAL is ignored.
  switch and bootstrap need --flake REF#NAME, print the plan and apply it only after you type yes.
  switch and bootstrap refuse apps.cleanup = "uninstall" unless --allow-uninstall is given.
  update needs --lock PATH, normally systems/android/NAME/apps.lock.json.
  Files in the configuration's fmf.files: plan lists those it would copy; switch and bootstrap
  copy them after you type yes, before the rest of the plan runs. Nothing is deleted.
EOF
  [ -n "$cmd" ] || exit 2
  exit 0
  ;;
esac
shift

args=()
serial=
flakeref=
lock_set=0
allow_uninstall=0
while [ $# -gt 0 ]; do
  case $1 in
  --serial | --flake | --lock | --release-hint | --allow-signer-rotation | --snapshot-out | --report-out | --obtainium-export | --app-manager-export)
    # A missing value is passed on as is; upstream reports it.
    [ $# -ge 2 ] || { args+=("$1"); shift; continue; }
    case $1 in
    --serial) serial=$2 ;;
    --flake) flakeref=$2 ;;
    --lock) lock_set=1 ;;
    esac
    args+=("$1" "$2")
    shift 2
    ;;
  --repo)
    # --repo URL FINGERPRINT LABEL
    [ $# -ge 4 ] || { args+=("$@"); break; }
    args+=("$1" "$2" "$3" "$4")
    shift 4
    ;;
  --allow-uninstall)
    allow_uninstall=1
    shift
    ;;
  *)
    args+=("$1")
    shift
    ;;
  esac
done

# Upstream accepts ANDROID_SERIAL instead of --serial. A variable left over in a shell must not
# choose which phone is read or changed, so it is removed for every command.
unset ANDROID_SERIAL

case $cmd in
plan | switch | status | assist | bootstrap | import)
  [ -n "$serial" ] || refuse "$cmd needs --serial SERIAL on the command line. List the connected devices with: adb devices"
  ;;
esac

if [ "$allow_uninstall" -eq 1 ] && [ "$cmd" != switch ] && [ "$cmd" != bootstrap ]; then
  refuse "--allow-uninstall is only valid with switch or bootstrap"
fi

if [ "$cmd" = update ] && [ "$lock_set" -eq 0 ]; then
  refuse "update needs --lock PATH, for example --lock systems/android/NAME/apps.lock.json (upstream would write ./apps.lock.json)"
fi

flake=${flakeref%%#*}
flake=${flake:-.}
name=${flakeref#*#}
[ -n "$flakeref" ] && [ "$name" != "$flakeref" ] || name=

# fmf.files: files the configuration copies to the phone (modules/nix-android/files). Sets
# `pending` to "source<TAB>target" for each file that is missing on the phone or differs from it.
pending=()
find_pending_files() {
  local files source target want have
  # Building fmfFiles (lib/nix-android) puts every source file into the local store.
  files=$(nix build --impure --no-link --print-out-paths "$flake#androidConfigurations.$name.fmfFiles") \
    || refuse "cannot build the fmf.files list of '$flake#androidConfigurations.$name'"
  files=$(cat "$files")
  while IFS=$'\t' read -r source target; do
    [ -n "$source" ] || continue
    want=$(sha256sum "$source" | cut -d' ' -f1)
    # Targets are /sdcard/ paths of safe characters (checked by the module's type).
    have=$("$adb" -s "$serial" shell sha256sum "$target" </dev/null 2>/dev/null | cut -d' ' -f1) || have=
    [ "$have" = "$want" ] || pending+=("$source"$'\t'"$target")
  done < <(jq -r '.[] | [.source, .target] | @tsv' <<<"$files")
}
show_pending_files() {
  local entry
  for entry in ${pending[@]+"${pending[@]}"}; do
    printf 'copy     %s -> %s\n' "$(basename "${entry%%$'\t'*}")" "${entry#*$'\t'}"
  done
}

if [ "$cmd" = plan ] && [ -n "$name" ]; then
  find_pending_files
  show_pending_files
fi

case $cmd in
switch | bootstrap) ;;
*) exec "$upstream" "$cmd" "${args[@]}" ;;
esac

# switch and bootstrap change the phone.
[ -n "$name" ] || refuse "$cmd needs --flake REF#NAME, for example --flake .#my-phone"

cleanup=$(nix eval --impure --raw "$flake#androidConfigurations.$name.config.apps.cleanup") \
  || refuse "cannot read apps.cleanup of '$flake#androidConfigurations.$name'"
if [ "$cleanup" = uninstall ] && [ "$allow_uninstall" -eq 0 ]; then
  refuse "'$name' sets apps.cleanup = \"uninstall\": $cmd would uninstall every undeclared app and its data. Review the plan, then add --allow-uninstall to $cmd to allow it."
fi

echo "android-rebuild (FMF): planning $cmd of '$name' on $serial. The phone is not changed yet." >&2
find_pending_files
show_pending_files
status=0
"$upstream" plan "${args[@]}" || status=$?
case $status in
0 | 3) ;;
4)
  # A missing attended or Play app stops switch before any write; bootstrap installs the managed
  # apps first and then waits for them.
  if [ "$cmd" = switch ]; then
    echo "android-rebuild (FMF): install the missing apps first (android-rebuild assist), then run switch again." >&2
    exit 4
  fi
  ;;
*) exit "$status" ;;
esac

if ! { true </dev/tty; } 2>/dev/null; then
  refuse "$cmd asks for confirmation on a terminal, and no terminal is available. Run it interactively."
fi
printf 'Apply this plan to %s? %s recomputes the plan and applies it. Type yes to continue: ' "$serial" "$cmd" >/dev/tty
reply=
read -r reply </dev/tty || true
[ "$reply" = yes ] || refuse "not confirmed; nothing was changed"

for entry in ${pending[@]+"${pending[@]}"}; do
  source=${entry%%$'\t'*}
  target=${entry#*$'\t'}
  echo "copying $(basename "$source") -> $target" >&2
  "$adb" -s "$serial" shell mkdir -p "$(dirname "$target")" </dev/null
  "$adb" -s "$serial" push "$source" "$target" </dev/null >/dev/null
done

exec "$upstream" "$cmd" "${args[@]}"
