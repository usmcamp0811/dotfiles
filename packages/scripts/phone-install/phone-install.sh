# phone-install: install NixOS on an Android-bootloader phone over USB from an install bundle
# (system.build.installBundle of fmf.system.mobile-root). See README.md next to this file.
#
# It only writes these partitions: boot_<active slot>, userdata, and the slotted OS partitions in
# install.json "erase" (dtbo, vbmeta). It never changes the active slot and never locks the
# bootloader. Modem, calibration (persist, modemst*, fsg, fsc) and firmware partitions are not
# touched.

usage() {
  cat <<'EOF'
Usage: phone-install BUNDLE [--serial SERIAL] [--workdir DIR] [--check]

  BUNDLE         Install bundle directory (boot.img, rootfs.img, install.json).
  --serial S     Use the fastboot/adb device with this serial number.
  --workdir DIR  Directory for the temporary userdata image. Needs free space for the root
                 image plus 32 MiB. Default: $TMPDIR or /var/tmp.
  --check        Run every check against the connected phone, print the plan, write nothing.

The phone must be in fastboot mode (bootloader), or booted into Android with USB debugging on
(the command then offers to reboot it into fastboot mode).
EOF
}

die() { echo "error: $*" >&2; exit 1; }
info() { echo "==> $*"; }

bundle=""
serial=""
workdir="${TMPDIR:-/var/tmp}"
check_only=false
while [ "$#" -gt 0 ]; do
  case "$1" in
    --serial) serial=${2:?}; shift 2 ;;
    --workdir) workdir=${2:?}; shift 2 ;;
    --check) check_only=true; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) usage >&2; exit 2 ;;
    *) [ -z "$bundle" ] || { usage >&2; exit 2; }; bundle=$1; shift ;;
  esac
done
[ -n "$bundle" ] || { usage >&2; exit 2; }

plan="$bundle/install.json"
[ -f "$plan" ] && [ -f "$bundle/boot.img" ] && [ -f "$bundle/rootfs.img" ] ||
  die "$bundle is not an install bundle (boot.img, rootfs.img and install.json are required)"
[ "$(jq -r .formatVersion "$plan")" = 1 ] || die "unsupported install.json formatVersion"

host=$(jq -r .host "$plan")
profile=$(jq -r .profile "$plan")
boot_label=$(jq -r .bootPartition "$plan")
userdata_label=$(jq -r .userdataPartition "$plan")
sector_size=$(jq -r .luksSectorSize "$plan")
password_file=$(jq -r '.hashedPasswordFile // empty' "$plan")
mapfile -t products < <(jq -r '.products[]' "$plan")
mapfile -t required < <(jq -r '.requiredPartitions[]' "$plan")
mapfile -t erase < <(jq -r '.erase[]' "$plan")
case "$profile" in luks|none) ;; *) die "unknown profile '$profile' in install.json" ;; esac

boot_size=$(stat -L -c %s "$bundle/boot.img")
rootfs_size=$(stat -L -c %s "$bundle/rootfs.img")
userdata_size=$rootfs_size
[ "$profile" = luks ] && userdata_size=$((rootfs_size + 32 * 1024 * 1024))

info "Host $host, profile $profile ($([ "$profile" = luks ] && echo "LUKS2 production" || echo "UNENCRYPTED bring-up"))"
info "System $(jq -r .system "$plan")"

# ---- Find the phone ---------------------------------------------------------------------------

fastboot_serials() { fastboot devices | awk '$2 == "fastboot" { print $1 }'; }
adb_serials() { adb devices | awk 'NR > 1 && $2 == "device" { print $1 }'; }

mapfile -t fb < <(fastboot_serials)
if [ "${#fb[@]}" -eq 0 ]; then
  mapfile -t ad < <(adb_serials)
  [ -z "$serial" ] || mapfile -t ad < <(printf '%s\n' "${ad[@]}" | grep -Fx "$serial" || true)
  [ "${#ad[@]}" -gt 0 ] || die "no phone found in fastboot mode or with USB debugging. Check the cable, then enter fastboot mode (see the host's guide)."
  [ "${#ad[@]}" -eq 1 ] || die "more than one Android device is connected; use --serial"
  a=${ad[0]}
  info "Android device $a: model '$(adb -s "$a" shell getprop ro.product.model | tr -d '\r')'," \
    "flash.locked=$(adb -s "$a" shell getprop ro.boot.flash.locked | tr -d '\r')," \
    "verifiedbootstate=$(adb -s "$a" shell getprop ro.boot.verifiedbootstate | tr -d '\r')"
  read -rp "Reboot it into fastboot mode now? [y/N] " answer
  [ "$answer" = y ] || [ "$answer" = Y ] || die "stopped; nothing was changed"
  adb -s "$a" reboot bootloader
  info "Waiting up to 90 s for fastboot mode"
  for _ in $(seq 90); do
    mapfile -t fb < <(fastboot_serials)
    [ "${#fb[@]}" -gt 0 ] && break
    sleep 1
  done
fi
[ -z "$serial" ] || mapfile -t fb < <(printf '%s\n' "${fb[@]}" | grep -Fx "$serial" || true)
[ "${#fb[@]}" -gt 0 ] || die "no phone in fastboot mode"
[ "${#fb[@]}" -eq 1 ] || die "more than one phone is in fastboot mode; use --serial"
serial=${fb[0]}

# Prints the value, or nothing when the bootloader does not know the variable (fastboot then fails).
getvar() { { fastboot -s "$serial" getvar "$1" 2>&1 || true; } | sed -n "s/^$1: *//p" | sed -n 1p; }

# ---- Checks (read-only) -----------------------------------------------------------------------

[ "$(getvar is-userspace)" != yes ] ||
  die "the phone is in fastbootd (userspace). Run 'fastboot -s $serial reboot bootloader' and start again."

product=$(getvar product)
printf '%s\n' "${products[@]}" | grep -Fxq "$product" ||
  die "fastboot reports product '$product'; this bundle is for: ${products[*]}"
info "Device $serial: product $product, bootloader $(getvar version-bootloader)"

[ "$(getvar unlocked)" = yes ] ||
  die "the bootloader is locked. Unlock it with the vendor's procedure first (this erases the phone)."

slot=$(getvar current-slot)
case "$slot" in a|b|_a|_b) slot=${slot#_} ;; *) die "cannot read the active slot (current-slot: '$slot'); only A/B phones are supported" ;; esac

partition_size() { local v; v=$(getvar "partition-size:$1"); [ -n "$v" ] && echo $((v)); }
for p in "${required[@]}" "${boot_label}_$slot" "$userdata_label"; do
  partition_size "$p" >/dev/null || die "partition $p not found; the partition layout is not the expected one"
done
[ "$boot_size" -le "$(partition_size "${boot_label}_$slot")" ] ||
  die "boot.img ($boot_size bytes) does not fit in ${boot_label}_$slot"
[ "$userdata_size" -le "$(partition_size "$userdata_label")" ] ||
  die "the userdata image ($userdata_size bytes) does not fit in $userdata_label"
info "Partition layout checked: ${required[*]} ${boot_label}_$slot $userdata_label"

# Keep a record of the phone's partitions and versions before anything changes.
record_dir="${XDG_STATE_HOME:-$HOME/.local/state}/phone-install"
mkdir -p "$record_dir"
record="$record_dir/$serial-$(date +%Y%m%d-%H%M%S).txt"
fastboot -s "$serial" getvar all >"$record" 2>&1 || true
info "Saved 'fastboot getvar all' to $record"

cat <<EOF

The installer will now:
  1. Create the userdata image in $workdir ($profile profile)$([ "$profile" = luks ] && echo ", asking for a new LUKS2 passphrase")
     and write the login password hash to ${password_file:-"(no hashedPasswordFile set: no password)"}.
  2. Flash boot.img to ${boot_label}_$slot (the active slot).
  3. ERASE AND OVERWRITE $userdata_label (all data on it is lost).
$(for e in "${erase[@]}"; do echo "  4. Erase ${e}_$slot."; done)
It does not change the active slot, lock the bootloader, or touch any other partition.
EOF
[ "$profile" = none ] && echo "WARNING: the bring-up profile stores all data unencrypted."

if $check_only; then info "--check: all checks passed; nothing was written"; exit 0; fi

read -rp "Type 'erase $serial' to continue: " answer
[ "$answer" = "erase $serial" ] || die "not confirmed; nothing was changed"

# ---- Build the userdata image (root needed for cryptsetup and mount) --------------------------

command -v sudo >/dev/null || die "sudo is required to create and mount the image"
as_root() { sudo env "PATH=$PATH" "$@"; }

work=$(mktemp -d -p "$workdir" phone-install.XXXXXX)
mapper="phone-install-$$"
mnt="$work/mnt"
cleanup() {
  set +e
  mountpoint -q "$mnt" && as_root umount "$mnt"
  [ -e "/dev/mapper/$mapper" ] && as_root cryptsetup close "$mapper"
  rm -rf "$work"
}
trap cleanup EXIT
mkdir "$mnt"
img="$work/userdata.img"

avail=$(df -B1 --output=avail "$work" | tail -n1)
[ "$avail" -gt "$userdata_size" ] || die "not enough space in $workdir ($avail bytes free, $userdata_size needed)"

if [ "$profile" = luks ]; then
  truncate -s "$userdata_size" "$img"
  info "Choose the LUKS2 passphrase. It is the only way to unlock the phone; there is no recovery key."
  as_root cryptsetup luksFormat --type luks2 --sector-size "$sector_size" "$img"
  as_root cryptsetup open "$img" "$mapper"
  as_root dd if="$bundle/rootfs.img" of="/dev/mapper/$mapper" bs=4M conv=fsync status=progress
  as_root mount "/dev/mapper/$mapper" "$mnt"
else
  cp --sparse=always "$bundle/rootfs.img" "$img"
  chmod u+w "$img"
  as_root mount -o loop "$img" "$mnt"
fi

if [ -n "$password_file" ]; then
  info "Choose the login password for the phone (login, lock screen, sudo)"
  hash=$(openssl passwd -6)
  as_root install -d -m 0700 "$mnt$(dirname "$password_file")"
  printf '%s\n' "$hash" | as_root install -m 0600 /dev/stdin "$mnt$password_file"
  unset hash
fi
as_root umount "$mnt"
[ "$profile" = luks ] && as_root cryptsetup close "$mapper"

# ---- Flash ------------------------------------------------------------------------------------

info "Flashing ${boot_label}_$slot"
fastboot -s "$serial" flash "${boot_label}_$slot" "$bundle/boot.img"
info "Flashing $userdata_label (large images are sent in sparse parts)"
fastboot -s "$serial" flash "$userdata_label" "$img"
for e in "${erase[@]}"; do
  info "Erasing ${e}_$slot"
  fastboot -s "$serial" erase "${e}_$slot"
done

info "Installation finished. The bootloader stays unlocked."
read -rp "Reboot the phone now? [Y/n] " answer
if [ "$answer" != n ] && [ "$answer" != N ]; then fastboot -s "$serial" reboot; fi
