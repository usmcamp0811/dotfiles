# Behavior test for FMF's android-rebuild wrapper (packages/scripts/android-rebuild).
# Usage: test-android-rebuild.sh WRAPPER [UPSTREAM]
#   WRAPPER   the wrapper built against a stub upstream that logs its arguments
#   UPSTREAM  the real pinned upstream android-rebuild; omitted where upstream has no CLI
# No phone, adb or network is used: upstream is a stub, and `nix` is a stub on PATH that prints
# the configuration's apps.cleanup value.
set -euo pipefail

wrapper=$1
upstream=${2:-}
work=$PWD
export STUB_LOG=$work/upstream.log
mkdir -p "$work/bin"
{
  # The build sandbox has no /usr/bin/env.
  printf '#!%s\n' "$(command -v bash)"
  # shellcheck disable=SC2016
  # `nix build ...fmfFiles` prints the path of a JSON file; `nix eval ...cleanup` prints the value.
  # shellcheck disable=SC2016
  printf '%s\n' 'case "$*" in *fmfFiles*) echo "${STUB_FILES:-[]}" >"$STUB_LOG.files"; echo "$STUB_LOG.files" ;; *) echo "${STUB_CLEANUP:-none}" ;; esac'
} >"$work/bin/nix"
chmod +x "$work/bin/nix"
export PATH=$work/bin:$PATH

fail() {
  echo "FAIL: $*" >&2
  echo "--- stderr:" >&2
  cat "$work/err" >&2 || true
  echo "--- upstream calls:" >&2
  cat "$STUB_LOG" >&2 || true
  exit 1
}

# run EXPECTED_STATUS ARGS... runs the wrapper with a fresh upstream log.
run() {
  local expected=$1 status=0
  shift
  : >"$STUB_LOG"
  "$wrapper" "$@" >"$work/out" 2>"$work/err" </dev/null || status=$?
  [ "$status" -eq "$expected" ] || fail "android-rebuild $* exited $status, expected $expected"
}
stderr_has() { grep -Fq -- "$1" "$work/err" || fail "stderr lacks: $1"; }
upstream_not_called() { [ ! -s "$STUB_LOG" ] || fail "upstream was called"; }
upstream_called_with() {
  printf '%s\n' "$@" >"$work/expected"
  grep -v '^ANDROID_SERIAL=' "$STUB_LOG" | diff -u "$work/expected" - || fail "upstream arguments differ"
}

# Device commands need --serial on the command line; ANDROID_SERIAL does not count.
for verb in plan switch status assist bootstrap import; do
  run 2 "$verb" --flake '.#phone'
  stderr_has "$verb needs --serial SERIAL"
  upstream_not_called
done
ANDROID_SERIAL=FROM-ENV run 2 plan --flake '.#phone'
stderr_has "needs --serial SERIAL"
upstream_not_called

# Read-only commands pass through unchanged, and ANDROID_SERIAL is removed.
ANDROID_SERIAL=FROM-ENV run 0 plan --flake '.#phone' --serial SERIAL-A
upstream_called_with plan --flake '.#phone' --serial SERIAL-A
grep -qx 'ANDROID_SERIAL=unset' "$STUB_LOG" || fail "ANDROID_SERIAL reached upstream"
run 0 status --flake '.#phone' --serial SERIAL-A
upstream_called_with status --flake '.#phone' --serial SERIAL-A
run 0 generations --flake '.#phone'
upstream_called_with generations --flake '.#phone'

# update needs an explicit lock path.
run 2 update --flake '.#phone'
stderr_has "update needs --lock PATH"
upstream_not_called
run 0 update --flake '.#phone' --lock systems/android/phone/apps.lock.json
upstream_called_with update --flake '.#phone' --lock systems/android/phone/apps.lock.json

# --allow-uninstall belongs to switch and bootstrap only.
run 2 plan --flake '.#phone' --serial SERIAL-A --allow-uninstall
stderr_has "--allow-uninstall is only valid"
upstream_not_called

# switch and bootstrap need an explicit configuration name.
for verb in switch bootstrap; do
  run 2 "$verb" --serial SERIAL-A
  stderr_has "needs --flake REF#NAME"
  run 2 "$verb" --flake . --serial SERIAL-A
  stderr_has "needs --flake REF#NAME"
  upstream_not_called
done

# Destructive cleanup is refused before anything runs unless --allow-uninstall is given.
STUB_CLEANUP=uninstall run 2 switch --flake '.#phone' --serial SERIAL-A
stderr_has "--allow-uninstall"
upstream_not_called

# Without a terminal, switch and bootstrap stop after the read-only plan.
for verb in switch bootstrap; do
  run 2 "$verb" --flake '.#phone' --serial SERIAL-A
  stderr_has "no terminal is available"
  upstream_called_with plan --flake '.#phone' --serial SERIAL-A
done
STUB_CLEANUP=uninstall run 2 switch --flake '.#phone' --serial SERIAL-A --allow-uninstall
upstream_called_with plan --flake '.#phone' --serial SERIAL-A

# A plan error stops; a plan blocked on attended apps stops switch (bootstrap continues to confirm).
STUB_PLAN_STATUS=1 run 1 switch --flake '.#phone' --serial SERIAL-A
upstream_called_with plan --flake '.#phone' --serial SERIAL-A
STUB_PLAN_STATUS=4 run 4 switch --flake '.#phone' --serial SERIAL-A
upstream_called_with plan --flake '.#phone' --serial SERIAL-A
STUB_PLAN_STATUS=4 run 2 bootstrap --flake '.#phone' --serial SERIAL-A
stderr_has "no terminal is available"

# With a terminal: anything but "yes" changes nothing; "yes" applies with the original arguments
# (--allow-uninstall is FMF's flag and is not passed on).
if script -qec true /dev/null >/dev/null 2>&1; then
  : >"$STUB_LOG"
  status=0
  printf 'no\n' | script -qec "$wrapper switch --flake .#phone --serial SERIAL-A" /dev/null >"$work/err" 2>&1 || status=$?
  [ "$status" -eq 2 ] || fail "unconfirmed switch exited $status"
  upstream_called_with plan --flake '.#phone' --serial SERIAL-A
  : >"$STUB_LOG"
  printf 'yes\n' | STUB_CLEANUP=uninstall script -qec "$wrapper switch --flake .#phone --serial SERIAL-A --allow-uninstall" /dev/null >"$work/err" 2>&1 \
    || fail "confirmed switch failed"
  upstream_called_with plan --flake '.#phone' --serial SERIAL-A switch --flake '.#phone' --serial SERIAL-A
else
  echo "note: no pseudo-terminal available; the confirmation path was not exercised" >&2
fi

# fmf.files: the wrapper's adb is a fake phone whose shared storage is $FAKE_PHONE (see default.nix).
export FAKE_PHONE=$work/phone
mkdir -p "$FAKE_PHONE" "$work/src"
echo "wallpaper v1" >"$work/src/home.jpg"
export STUB_FILES='[{"source":"'"$work"'/src/home.jpg","target":"/sdcard/Pictures/Wallpapers/home.jpg"}]'
on_phone=$FAKE_PHONE/sdcard/Pictures/Wallpapers/home.jpg

# plan lists a missing file and copies nothing.
run 0 plan --flake '.#phone' --serial SERIAL-A
grep -Fqx "copy     home.jpg -> /sdcard/Pictures/Wallpapers/home.jpg" "$work/out" || fail "plan does not list the file"
[ ! -e "$on_phone" ] || fail "plan copied a file"
# Without confirmation, switch copies nothing.
run 2 switch --flake '.#phone' --serial SERIAL-A
[ ! -e "$on_phone" ] || fail "an unconfirmed switch copied a file"
if script -qec true /dev/null >/dev/null 2>&1; then
  printf 'no\n' | script -qec "$wrapper switch --flake .#phone --serial SERIAL-A" /dev/null >/dev/null 2>&1 || true
  [ ! -e "$on_phone" ] || fail "a refused switch copied a file"
  # Confirmed: the file is copied before upstream's switch runs.
  : >"$STUB_LOG"
  printf 'yes\n' | script -qec "$wrapper switch --flake .#phone --serial SERIAL-A" /dev/null >"$work/err" 2>&1 \
    || fail "confirmed switch with files failed"
  cmp -s "$work/src/home.jpg" "$on_phone" || fail "the file was not copied"
  grep -qx switch "$STUB_LOG" || fail "upstream switch did not run after the copy"
  # In sync: plan lists nothing.
  run 0 plan --flake '.#phone' --serial SERIAL-A
  ! grep -q "^copy " "$work/out" || fail "plan lists a file that is already on the phone"
  # Changed in the flake: listed again.
  echo "wallpaper v2" >"$work/src/home.jpg"
  run 0 plan --flake '.#phone' --serial SERIAL-A
  grep -q "^copy     home.jpg" "$work/out" || fail "plan does not list a changed file"
fi
unset STUB_FILES

# switch offers to uninstall the apps the plan reports as undeclared.
# answer INPUT: run a confirmed switch, typing INPUT at the prompts; prints what was uninstalled.
answer() {
  rm -f "$FAKE_PHONE/uninstalled"
  : >"$STUB_LOG"
  printf '%b' "$1" | script -qec "$wrapper switch --flake .#phone --serial SERIAL-A" /dev/null >"$work/err" 2>&1 || true
  sort "$FAKE_PHONE/uninstalled" 2>/dev/null | paste -sd' ' -
}
if script -qec true /dev/null >/dev/null 2>&1; then
  export STUB_UNDECLARED="org.example.one org.example.two org.example.three"
  [ "$(answer 'yes\n\n')" = "" ] || fail "Enter (none) uninstalled something"
  grep -qx switch "$STUB_LOG" || fail "the switch did not run when no app was chosen"
  [ "$(answer 'yes\n1 3\nyes\n')" = "org.example.one org.example.three" ] || fail "'1 3' did not uninstall exactly apps 1 and 3"
  [ "$(answer 'yes\nall\nyes\n')" = "org.example.one org.example.three org.example.two" ] || fail "'all' did not uninstall every listed app"
  [ "$(answer 'yes\nall\nno\n')" = "" ] || fail "an unconfirmed removal uninstalled something"
  [ "$(answer 'yes\n9\n2\nyes\n')" = "org.example.two" ] || fail "an invalid number was not asked again"
  grep -Fq "Enter numbers from 1 to 3" "$work/err" || fail "no hint after an invalid number"
  [ "$(STUB_SWITCH_STATUS=1 answer 'yes\nall\nyes\n')" = "" ] || fail "apps were uninstalled after a failed switch"
  [ "$(answer 'no\nall\nyes\n')" = "" ] || fail "a refused plan uninstalled something"
  unset STUB_UNDECLARED
  [ "$(answer 'yes\n')" = "" ] || fail "uninstalled without any undeclared app"
fi

# Help shows upstream's usage and the FMF policy.
run 0 --help
grep -Fq "FMF policy" "$work/out" || fail "--help lacks the FMF policy"

# The real upstream CLI also refuses device commands without a serial, before any evaluation.
if [ -n "$upstream" ]; then
  for verb in plan switch status assist bootstrap import; do
    status=0
    env -u ANDROID_SERIAL "$upstream" "$verb" >"$work/out" 2>"$work/err" </dev/null || status=$?
    [ "$status" -eq 2 ] || fail "upstream $verb without a serial exited $status, expected 2"
    stderr_has "requires --serial"
  done
fi

echo "android-rebuild policy: all cases passed"
