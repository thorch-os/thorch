#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
deploy="${root}/packages/thorch-bsp/payload/usr/bin/thorch-bls-deploy"
check_boot="${root}/packages/thorch-bsp/payload/usr/bin/thorch-check-boot"
cmdline="${root}/packages/thorch-bsp/payload/usr/lib/thorch/kernel-cmdline"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

[[ -x "${deploy}" ]] || fail "thorch-bls-deploy is not executable"
[[ -x "${check_boot}" ]] || fail "thorch-check-boot is not executable"

src="${tmp}/src"
boot="${tmp}/boot"
install -d "${src}/usr/lib/thorch/kernel/dtbs" "${boot}/boot/grub" "${boot}/dtbs" "${boot}/openabl"
cp -f "${cmdline}" "${src}/usr/lib/thorch/kernel-cmdline"
printf 'kernel-v1\n' > "${src}/usr/lib/thorch/kernel/Image"
printf '7.3.5-thorch1\n' > "${src}/usr/lib/thorch/kernel/kernelrelease"
printf 'AYN Thor DTB' > "${src}/usr/lib/thorch/kernel/dtbs/qcs8550-ayn-thor.dtb"
printf 'stale-dtb' > "${boot}/dtbs/stale-other.dtb"
printf 'legacy-grub' > "${boot}/boot/grub/grub.cfg"
printf 'openabl' > "${boot}/openabl/abl_signed-SM8550.elf"

partuuid="11111111-2222-3333-4444-555555555555"

BOOT_DIR="${boot}" \
SRCROOT="${src}" \
THORCH_BLS_REQUIRE_MOUNT=0 \
ROOT_PARTUUID="${partuuid}" \
ROOT_FSTYPE=btrfs \
ROOT_FLAGS=rw,noatime,compress=zstd:1 \
  "${deploy}" >/dev/null

[[ -f "${boot}/Image" ]] || fail "thorch-bls-deploy did not deploy /Image"
[[ ! -e "${boot}/Image.bak" ]] || fail "unexpected Image.bak on initial deploy"
[[ -f "${boot}/dtbs/qcs8550-ayn-thor.dtb" ]] || fail "missing deployed Thor DTB"
[[ ! -e "${boot}/dtbs/stale-other.dtb" ]] || fail "stale DTB was not pruned"
[[ ! -d "${boot}/boot/grub" ]] || fail "legacy /boot/grub directory was not removed"
grep -Fxq 'default thorch.conf' "${boot}/loader/loader.conf" ||
  fail "loader.conf does not default to thorch.conf"
grep -q "root=PARTUUID=${partuuid}" "${boot}/loader/entries/thorch.conf" ||
  fail "BLS entry did not rewrite root=PARTUUID"
grep -q 'rootfstype=btrfs' "${boot}/loader/entries/thorch.conf" ||
  fail "BLS entry missing rootfstype=btrfs"
grep -q 'rootflags=compress=zstd:1' "${boot}/loader/entries/thorch.conf" ||
  fail "BLS entry did not strip VFS-only flags to rootflags=compress=zstd:1"
if grep -Eq 'rootflags=[^ ]*(noatime|relatime|rw|ro)' "${boot}/loader/entries/thorch.conf"; then
  fail "BLS entry still passes VFS-only flags in rootflags="
fi
[[ ! -e "${boot}/loader/entries/thorch-previous.conf" ]] ||
  fail "thorch-previous.conf created without Image.bak"

BOOT_DIR="${boot}" \
ROOT_DIR="${src}" \
ROOT_PARTUUID="${partuuid}" \
THORCH_CHECK_BOOT_ALLOW_UNMOUNTED=1 \
  "${check_boot}" >/dev/null

# Second deploy with updated Image and fstab-driven ext4 (without env ROOT_FSTYPE/ROOT_FLAGS)
# must rotate Image -> Image.bak, detect ext4 from fstab, and omit empty rootflags=.
install -d "${src}/etc"
cat > "${src}/etc/fstab" <<EOF
PARTUUID=${partuuid} / ext4 rw,relatime 0 1
EOF
printf 'kernel-v2\n' > "${src}/usr/lib/thorch/kernel/Image"
printf '7.3.5-thorch2\n' > "${src}/usr/lib/thorch/kernel/kernelrelease"
BOOT_DIR="${boot}" \
SRCROOT="${src}" \
THORCH_BLS_REQUIRE_MOUNT=0 \
ROOT_PARTUUID="${partuuid}" \
  "${deploy}" >/dev/null

[[ "$(< "${boot}/Image.bak")" == "kernel-v1" ]] ||
  fail "previous kernel was not rotated to Image.bak"
[[ "$(< "${boot}/Image")" == "kernel-v2" ]] ||
  fail "new kernel did not replace /Image"
grep -Eq '^linux[[:space:]]+/Image\.bak$' "${boot}/loader/entries/thorch-previous.conf" ||
  fail "thorch-previous.conf does not point at /Image.bak"
grep -q 'rootfstype=ext4' "${boot}/loader/entries/thorch.conf" ||
  fail "thorch-bls-deploy did not preserve ext4 rootfstype from fstab"
if grep -q 'rootflags=' "${boot}/loader/entries/thorch.conf"; then
  fail "thorch-bls-deploy left stale rootflags= on ext4 root"
fi

# VFS-only flags in rootflags= must be rejected by thorch-check-boot.
sed -E 's/(^options[[:space:]]+.*)/\1 rootflags=noatime,compress=zstd:1/' "${boot}/loader/entries/thorch.conf" > "${tmp}/bad-thorch.conf"
mv "${tmp}/bad-thorch.conf" "${boot}/loader/entries/thorch.conf"
if BOOT_DIR="${boot}" ROOT_DIR="${src}" ROOT_PARTUUID="${partuuid}" THORCH_CHECK_BOOT_ALLOW_UNMOUNTED=1 \
    "${check_boot}" >/dev/null 2>&1; then
  fail "thorch-check-boot accepted rootflags=noatime,compress=zstd:1"
fi

# Missing OpenABL payload or wrong PARTUUID must fail thorch-check-boot.
if BOOT_DIR="${boot}" ROOT_DIR="${src}" ROOT_PARTUUID="deadbeef" THORCH_CHECK_BOOT_ALLOW_UNMOUNTED=1 \
    "${check_boot}" >/dev/null 2>&1; then
  fail "thorch-check-boot accepted a mismatched ROOT_PARTUUID"
fi

rm -f "${boot}/openabl/abl_signed-SM8550.elf"
if BOOT_DIR="${boot}" ROOT_DIR="${src}" ROOT_PARTUUID="${partuuid}" THORCH_CHECK_BOOT_ALLOW_UNMOUNTED=1 \
    "${check_boot}" >/dev/null 2>&1; then
  fail "thorch-check-boot accepted a boot dir missing abl_signed-SM8550.elf"
fi

printf 'ok\n'
