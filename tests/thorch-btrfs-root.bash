#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="${root}/config/thorch.conf"
makefile="${root}/Makefile"
dockerfile="${root}/Dockerfile"
image_builder="${root}/scripts/build-image.sh"
installer="${root}/packages/thorch-installer/payload/usr/bin/thorch-install-internal"
expand_root="${root}/packages/thorch-installer/payload/usr/bin/thorch-expand-root"
cmdline_file="${root}/packages/thorch-bsp/payload/usr/lib/thorch/kernel-cmdline"
bls_deploy="${root}/packages/thorch-bsp/payload/usr/bin/thorch-bls-deploy"
kernel_config="${root}/packages/linux-thorch/thorch-kernel.config"
nightly="${root}/.github/workflows/nightly.yml"
build_docs="${root}/docs/build.md"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

grep -q 'THORCH_ROOT_FSTYPE="${THORCH_ROOT_FSTYPE:-btrfs}"' "${config}" ||
  fail "config does not define btrfs as the default root filesystem"

grep -q 'THORCH_BTRFS_MOUNT_OPTIONS="${THORCH_BTRFS_MOUNT_OPTIONS:-rw,noatime,compress=zstd:1}"' "${config}" ||
  fail "config does not define default btrfs mount options"

grep -q 'THORCH_ROOT_FSTYPE' "${makefile}" ||
  fail "Makefile does not preserve THORCH_ROOT_FSTYPE through sudo/Docker"

grep -q 'btrfs-progs' "${dockerfile}" ||
  fail "Docker builder image does not install btrfs-progs"

grep -q 'mkfs.btrfs' "${image_builder}" ||
  fail "image builder does not create btrfs root filesystems"

grep -q 'btrfs subvolume create "${populate_mount}/${subvol}"' "${image_builder}" ||
  fail "image builder does not create btrfs subvolumes (@, @home, @snapshots, ...)"

grep -q 'btrfs subvolume set-default "${root_subvol_id}" "${populate_mount}"' "${image_builder}" ||
  fail "image builder does not set @ as the default btrfs subvolume"

grep -q '"${rootfs_dir}/" "${populate_mount}/@/"' "${image_builder}" ||
  fail "image builder does not populate btrfs @ subvolume through the kernel mount path"

! grep -q -- '--compress zstd:1' "${image_builder}" ||
  fail "image builder still uses corruptible offline btrfs rootdir compression"

! grep -q -- '--rootdir "${rootfs_dir}"' "${image_builder}" ||
  fail "image builder still uses the corruptible offline btrfs population path"

grep -q 'btrfs inspect-internal min-dev-size' "${image_builder}" ||
  fail "auto-sized btrfs images are not shrunk after mounted population"

grep -q -- '--byte-count "${root_bytes}"' "${image_builder}" ||
  fail "fixed-size btrfs images do not constrain mkfs.btrfs to the reserved root partition size"

grep -q 'resize_btrfs_image_to_max' "${image_builder}" ||
  fail "auto-sized btrfs images are not resized to the configured headroom"

grep -q 'verify_btrfs_image_readable' "${image_builder}" ||
  fail "image builder does not force-read populated btrfs data"

grep -q 'mount -o loop,ro,subvolid=5' "${image_builder}" ||
  fail "btrfs readability verification does not mount subvolid=5 to inspect all subvolumes"

grep -q 'subvol=@home' "${image_builder}" ||
  fail "image builder does not mount @home subvolume in fstab"

grep -q 'subvol=@snapshots' "${image_builder}" ||
  fail "image builder does not mount @snapshots subvolume in fstab"

grep -q 'subvol=@var-lib-flatpak' "${image_builder}" ||
  fail "image builder does not mount @var-lib-flatpak subvolume in fstab"

grep -q 'btrfs subvolume set-default' "${installer}" ||
  fail "internal installer does not set @ as the default btrfs subvolume"

grep -q 'subvol=@home' "${installer}" ||
  fail "internal installer does not configure @home subvolume in fstab"

grep -q 'subvol=\*|subvolid=\*' "${bls_deploy}" ||
  fail "thorch-bls-deploy does not strip pinned subvol=/subvolid= from kernel rootflags"

grep -q 'ROOT_FSTYPE="${root_fstype}"' "${image_builder}" ||
  fail "image builder does not pass rootfstype through to thorch-bls-deploy"
grep -q 'thorch-bls-deploy' "${image_builder}" ||
  fail "image builder does not deploy BLS entries via thorch-bls-deploy"

grep -qx 'CONFIG_BTRFS_FS=y' "${kernel_config}" ||
  fail "Thor kernel config does not build Btrfs in (=y)"
grep -q 'rootfstype=btrfs' "${cmdline_file}" ||
  fail "default kernel cmdline does not specify rootfstype=btrfs"
grep -q 'rootflags=compress=zstd:1' "${cmdline_file}" ||
  fail "default kernel cmdline does not enable compress=zstd:1"
grep -q 'ROOT_FSTYPE=' "${bls_deploy}" ||
  fail "thorch-bls-deploy does not honor ROOT_FSTYPE overrides"

grep -q 'supported_root_fstype()' "${installer}" ||
  fail "internal installer does not validate supported root filesystems"

grep -q 'mkfs.btrfs' "${installer}" ||
  fail "internal installer cannot format btrfs roots"

grep -q 'ROOT_FSTYPE="${root_fstype}"' "${installer}" ||
  fail "internal installer does not deploy BLS with the selected rootfstype"

grep -q 'btrfs filesystem resize max /' "${expand_root}" ||
  fail "root expander does not grow btrfs roots online"

grep -A8 'root_fstype:' "${nightly}" | grep -q 'default: "btrfs"' ||
  fail "nightly workflow does not default to btrfs"

grep -q "THORCH_ROOT_FSTYPE: \${{ inputs.root_fstype || 'btrfs' }}" "${nightly}" ||
  fail "scheduled nightly workflow does not fall back to btrfs"

grep -q 'btrfs' "${build_docs}" ||
  fail "build docs do not document btrfs as the default root filesystem"

printf 'thorch btrfs root checks passed\n'
