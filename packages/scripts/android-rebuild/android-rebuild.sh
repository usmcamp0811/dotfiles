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
# switch also offers to uninstall the apps the plan reports as undeclared: you choose which (or
# none); they are uninstalled only after the switch succeeds.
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
  switch lists installed apps that are not in the configuration and asks which to uninstall
  (numbers, "all", or none); they are uninstalled after the switch succeeds.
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
    printf 'copy     %s -> %s\n' "$(basename "${entry#*$'\t'}")" "${entry#*$'\t'}"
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
# The plan is also kept in a file: its "undeclared third-party package" notes are what switch
# offers to uninstall below.
plan_log=$(mktemp)
trap 'rm -f "$plan_log"' EXIT
status=0
"$upstream" plan "${args[@]}" 2>&1 | tee "$plan_log" || status=$?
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

# switch: offer to uninstall the apps the plan reported as undeclared (apps.cleanup = "report").
# Only the apps you select, only after the switch succeeds. Nothing is offered if upstream's note
# format changes, so nothing is removed by mistake.
remove=()
if [ "$cmd" = switch ]; then
  mapfile -t undeclared < <(sed -n 's/^note: undeclared third-party package: \([A-Za-z0-9_.]*\) .*/\1/p' "$plan_log" | awk '!seen[$0]++')
  if [ "${#undeclared[@]}" -gt 0 ]; then
    {
      echo
      echo "Installed apps that are not in the configuration:"
      for i in "${!undeclared[@]}"; do printf '  %d) %s\n' "$((i + 1))" "${undeclared[$i]}"; done
    } >/dev/tty
    while true; do
      printf 'Uninstall which (and delete their data)? Numbers such as "1 3", "all", or Enter for none: ' >/dev/tty
      answer=
      read -r answer </dev/tty || answer=
      remove=()
      case $answer in
      "" | none) break ;;
      all) remove=("${undeclared[@]}"); break ;;
      esac
      valid=1
      for n in $answer; do
        if [[ $n =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le "${#undeclared[@]}" ]; then
          remove+=("${undeclared[$((n - 1))]}")
        else
          valid=0
        fi
      done
      [ "$valid" -eq 0 ] || break
      echo "Enter numbers from 1 to ${#undeclared[@]}, \"all\", or nothing." >/dev/tty
    done
    if [ "${#remove[@]}" -gt 0 ]; then
      printf 'Uninstall %s after the switch? Their app data is deleted. Type yes to confirm: ' "${remove[*]}" >/dev/tty
      reply=
      read -r reply </dev/tty || reply=
      if [ "$reply" != yes ]; then
        echo "android-rebuild (FMF): no app will be uninstalled." >&2
        remove=()
      fi
    fi
  fi
fi

for entry in ${pending[@]+"${pending[@]}"}; do
  source=${entry%%$'\t'*}
  target=${entry#*$'\t'}
  echo "copying $(basename "$target") -> $target" >&2
  "$adb" -s "$serial" shell mkdir -p "$(dirname "$target")" </dev/null
  "$adb" -s "$serial" push "$source" "$target" </dev/null >/dev/null
done

[ "${#remove[@]}" -gt 0 ] || exec "$upstream" "$cmd" "${args[@]}"

# Uninstall only after the switch succeeded (upstream also runs its own cleanup last).
"$upstream" "$cmd" "${args[@]}" || exit $?
failed=0
for pkg in "${remove[@]}"; do
  echo "uninstalling $pkg..." >&2
  "$adb" -s "$serial" uninstall --user 0 "$pkg" </dev/null >/dev/null || {
    echo "android-rebuild (FMF): could not uninstall $pkg" >&2
    failed=1
  }
done
exit "$failed"
