#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${script_dir}/lib/common.sh"
load_thorch_config

usage() {
  cat >&2 <<'EOF'
usage: scripts/sync-rocknix-sources.sh [--ref <commit-or-branch>] [--dest <dir>]

Synchronizes selected public ROCKNIX SM8550 kernel recipes, patchsets, DTS
overlays, InputPlumber maps, and MangoHud configs/patches into
vendor/rocknix-sm8550.
EOF
}

ref="${ROCKNIX_REF}"
dest="${THORCH_ROCKNIX_DIR}"

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --ref)
      ref="${2:-}"
      [[ -n "${ref}" ]] || die "--ref requires a value"
      shift 2
      ;;
    --dest)
      dest="${2:-}"
      [[ -n "${dest}" ]] || die "--dest requires a value"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage
      die "unknown argument: $1"
      ;;
  esac
done

require_cmd git rsync install

root="$(repo_root)"
if [[ "${dest}" == /* ]]; then
  dest_abs="$(abspath "${dest}")"
else
  dest_abs="$(abspath "${root}/${dest}")"
fi
tmpdir="$(mktemp -d)"
cleanup() {
  rm -rf "${tmpdir}"
}
trap cleanup EXIT

log "fetching ROCKNIX distribution ref ${ref}"
clone_url="${ROCKNIX_REPO%.git}.git"
git clone --depth 1 --filter=blob:none --sparse "${clone_url}" "${tmpdir}/distribution"
cd "${tmpdir}/distribution"
sparse_paths=(
  packages/linux/patches/default
  projects/ROCKNIX/devices/SM8550/filesystem/usr/share/inputplumber
  projects/ROCKNIX/devices/SM8550/linux
  projects/ROCKNIX/devices/SM8550/patches
  projects/ROCKNIX/packages/linux/patches/mainline
  projects/ROCKNIX/packages/linux/patches/7.3
  projects/ROCKNIX/packages/apps/mangohud/config
  projects/ROCKNIX/packages/apps/mangohud/patches/SM8550
  projects/ROCKNIX/packages/apps/mangohud/patches/common
  projects/ROCKNIX/packages/apps/mangohud/patches/qualcomm
)
git sparse-checkout set "${sparse_paths[@]}"

if ! git checkout "${ref}" >/dev/null 2>&1; then
  git fetch --depth 1 origin "${ref}"
  git checkout FETCH_HEAD
fi

resolved_ref="$(git rev-parse HEAD)"
rocknix_root="projects/ROCKNIX"
src="${rocknix_root}/devices/SM8550"

sync_required_dir() {
  local from="$1" to="$2"
  [[ -d "${from}" ]] || die "required ROCKNIX path missing: ${from}"
  rm -rf "${to}"
  install -d "$(dirname "${to}")"
  rsync -a "${from}/" "${to}/"
}

sync_optional_dir() {
  local from="$1" to="$2"
  rm -rf "${to}"
  if [[ ! -d "${from}" ]]; then
    warn "optional ROCKNIX path missing, cleared local copy: ${from}"
    return 0
  fi
  install -d "$(dirname "${to}")"
  rsync -a "${from}/" "${to}/"
}

install -d "${dest_abs}"
sync_optional_dir "${src}/filesystem/usr/share/inputplumber" "${dest_abs}/inputplumber"
sync_required_dir "${src}/linux" "${dest_abs}/linux"
sync_required_dir "${src}/patches" "${dest_abs}/patches"
sync_required_dir "${rocknix_root}/packages/linux/patches/mainline" "${dest_abs}/packages/linux/patches/mainline"
sync_required_dir "${rocknix_root}/packages/linux/patches/7.3" "${dest_abs}/packages/linux/patches/7.3"
sync_required_dir "packages/linux/patches/default" "${dest_abs}/packages/linux/patches/default"
sync_required_dir "${rocknix_root}/packages/apps/mangohud/config" "${dest_abs}/packages/apps/mangohud/config"
sync_required_dir "${rocknix_root}/packages/apps/mangohud/patches/SM8550" "${dest_abs}/packages/apps/mangohud/patches/SM8550"
sync_required_dir "${rocknix_root}/packages/apps/mangohud/patches/common" "${dest_abs}/packages/apps/mangohud/patches/common"
sync_required_dir "${rocknix_root}/packages/apps/mangohud/patches/qualcomm" "${dest_abs}/packages/apps/mangohud/patches/qualcomm"

# Remove ROCKNIX blanket IPCC wake-disable patch (replaced by Thorch's s2ram-only mask
# so charger plug-in wakes/charges in s2idle) and ROCKNIX-specific perf rust triple hack.
rm -f \
  "${dest_abs}/patches/linux/0502-wakeup-qcom-ipcc-remove-IRQF-NO-SUSPEND.patch" \
  "${dest_abs}/packages/linux/patches/7.3/9999-fix-rust-build-error.patch" \
  "${dest_abs}/packages/linux/patches/7.3/9998-silence-initramfs-unpack-warn.patch" \
  "${dest_abs}/packages/linux/patches/default/9900-i915-10bit-hack.patch"

{
  printf 'ROCKNIX_REPO=%s\n' "${ROCKNIX_REPO}"
  printf 'REQUESTED_REF=%s\n' "${ref}"
  printf 'RESOLVED_REF=%s\n' "${resolved_ref}"
  date -u '+SYNCED_AT=%Y-%m-%dT%H:%M:%SZ'
} > "${dest_abs}/SOURCE_PROVENANCE"
chmod 0644 "${dest_abs}/SOURCE_PROVENANCE"

log "ROCKNIX SM8550 sources synced to ${dest_abs}"
