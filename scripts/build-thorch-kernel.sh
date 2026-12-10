#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${script_dir}/lib/common.sh"
load_thorch_config

usage() {
  cat >&2 <<'EOF'
usage: scripts/build-thorch-kernel.sh [options]

Builds Linux 7.3.5 for AYN Thor (QCS8550/SM8550) using ROCKNIX SM8550 patches,
Thorch kernel and DTS patches, and packages/linux-thorch/thorch-kernel.config,
writing Image, dtbs/*.dtb, modules, kernelrelease, and PROVENANCE directly to
build/kernel-out (or THORCH_KERNEL_OUT_DIR).

Options:
  --ref <ref>               Kernel tag/version. Default: THORCH_KERNEL_REF (v7.3.5).
  --tarball-url <url>       Kernel source tarball URL.
  --tarball-sha256 <sha>    Expected sha256 for the tarball.
  --source-dir <dir>        Kernel source checkout dir. Default: build/kernel-src.
  --build-dir <dir>         Out-of-tree Kbuild dir. Default: build/kernel-build.
  --config <file>           Base defconfig. Default: ROCKNIX linux.aarch64.conf.
  --fragment <file>         Thorch config fragment. Default: packages/linux-thorch/thorch-kernel.config.
  --dest <dir>              Kernel output directory. Default: build/kernel-out.
  --jobs <n>                Parallel make jobs. Default: nproc.
  --cross-compile <prefix>  Cross compiler prefix. Default: aarch64-linux-gnu- on non-arm64.
  --no-fetch                Reuse existing kernel source directory without re-extracting.
  --reuse-build-dir         Reuse build/kernel-build for incremental rebuilds.
  --skip-kernel-patches     Assume source directory already has patches applied (still refreshes DTS).
  --print-input-digest      Print the kernel patch/DTS/config digest and exit.
EOF
}

path_abs() {
  local path="$1"
  if [[ "${path}" == /* ]]; then
    abspath "${path}"
  else
    abspath "${root}/${path}"
  fi
}

root="$(repo_root)"
linux_pkgbuild="${root}/packages/linux-thorch/PKGBUILD"
expected_kernel_release="$(linux_thorch_expected_kernel_release "${linux_pkgbuild}")"
default_ref="${THORCH_KERNEL_REF:-v7.3.5}"
source_ref="${default_ref}"
tarball_url="${THORCH_KERNEL_TARBALL_URL:-}"
tarball_url_explicit=0
tarball_sha256="${THORCH_KERNEL_TARBALL_SHA256:-}"
source_dir="${THORCH_KERNEL_SOURCE_DIR:-${THORCH_BUILD_DIR}/kernel-src}"
build_dir="${THORCH_KERNEL_BUILD_DIR:-${THORCH_BUILD_DIR}/kernel-build}"
base_config="${THORCH_KERNEL_CONFIG:-${THORCH_ROCKNIX_DIR}/linux/linux.aarch64.conf}"
fragment="${THORCH_KERNEL_CONFIG_FRAGMENT:-packages/linux-thorch/thorch-kernel.config}"
read -r -a patch_dirs <<< "${THORCH_KERNEL_PATCH_DIRS:-${THORCH_ROCKNIX_DIR}/packages/linux/patches/mainline ${THORCH_ROCKNIX_DIR}/packages/linux/patches/7.3 ${THORCH_ROCKNIX_DIR}/packages/linux/patches/default ${THORCH_ROCKNIX_DIR}/patches/linux packages/linux-thorch/patches}"
dts_dir="${THORCH_KERNEL_DTS_DIR:-${THORCH_ROCKNIX_DIR}/linux/dts}"
read -r -a dts_patch_dirs <<< "${THORCH_KERNEL_DTS_PATCH_DIRS:-packages/linux-thorch/dts-patches}"
dest="${THORCH_KERNEL_OUT_DIR:-${THORCH_BUILD_DIR}/kernel-out}"
jobs="${THORCH_KERNEL_JOBS:-$(nproc)}"
if [[ -n "${THORCH_KERNEL_CROSS_COMPILE+x}" ]]; then
  cross_compile="${THORCH_KERNEL_CROSS_COMPILE}"
elif [[ "$(uname -m)" == "aarch64" || "$(uname -m)" == "arm64" ]]; then
  cross_compile=""
else
  cross_compile="aarch64-linux-gnu-"
fi
fetch=1
reuse_build_dir="${THORCH_KERNEL_REUSE_BUILD_DIR:-0}"
skip_kernel_patches=0
print_input_digest=0

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --ref)
      source_ref="${2:-}"
      [[ -n "${source_ref}" ]] || die "--ref requires a value"
      shift 2
      ;;
    --tarball-url)
      tarball_url="${2:-}"
      tarball_url_explicit=1
      shift 2
      ;;
    --tarball-sha256)
      tarball_sha256="${2:-}"
      [[ -n "${tarball_sha256}" ]] || die "--tarball-sha256 requires a value"
      shift 2
      ;;
    --source-dir)
      source_dir="${2:-}"
      [[ -n "${source_dir}" ]] || die "--source-dir requires a value"
      shift 2
      ;;
    --build-dir)
      build_dir="${2:-}"
      [[ -n "${build_dir}" ]] || die "--build-dir requires a value"
      shift 2
      ;;
    --config)
      base_config="${2:-}"
      [[ -n "${base_config}" ]] || die "--config requires a value"
      shift 2
      ;;
    --fragment)
      fragment="${2:-}"
      [[ -n "${fragment}" ]] || die "--fragment requires a value"
      shift 2
      ;;
    --dest)
      dest="${2:-}"
      [[ -n "${dest}" ]] || die "--dest requires a value"
      shift 2
      ;;
    --jobs)
      jobs="${2:-}"
      [[ "${jobs}" =~ ^[0-9]+$ && "${jobs}" -gt 0 ]] || die "--jobs must be a positive integer"
      shift 2
      ;;
    --cross-compile)
      cross_compile="${2:-}"
      [[ -n "${cross_compile}" ]] || die "--cross-compile requires a value"
      shift 2
      ;;
    --no-fetch)
      fetch=0
      shift
      ;;
    --reuse-build-dir|--incremental)
      reuse_build_dir=1
      shift
      ;;
    --skip-kernel-patches)
      skip_kernel_patches=1
      shift
      ;;
    --print-input-digest)
      print_input_digest=1
      shift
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

source_version="${source_ref#v}"
[[ "${expected_kernel_release}" == "${source_version}"-thorch* ]] ||
  die "linux-thorch expects ${expected_kernel_release}, but kernel ref resolves to ${source_version}"
kernel_localversion="${expected_kernel_release#"${source_version}"}"
source_major="${source_version%%.*}"
if [[ "${tarball_url_explicit}" -eq 0 && ( -z "${tarball_url}" || "${source_ref}" != "${default_ref}" ) ]]; then
  tarball_url="https://www.kernel.org/pub/linux/kernel/v${source_major}.x/linux-${source_version}.tar.xz"
fi

case "${reuse_build_dir}" in
  0|1) ;;
  *) die "THORCH_KERNEL_REUSE_BUILD_DIR must be 0 or 1" ;;
esac

source_abs="$(path_abs "${source_dir}")"
build_abs="$(path_abs "${build_dir}")"
config_abs="$(path_abs "${base_config}")"
fragment_abs="$(path_abs "${fragment}")"
dts_abs="$(path_abs "${dts_dir}")"
dest_abs="$(path_abs "${dest}")"
rocknix_abs="$(path_abs "${THORCH_ROCKNIX_DIR}")"

ensure_rocknix_sources() {
  local prov="${rocknix_abs}/SOURCE_PROVENANCE" resolved_ref=""
  if [[ -f "${prov}" ]]; then
    resolved_ref="$(awk -F= '$1 == "RESOLVED_REF" {print substr($0, index($0, "=") + 1); exit}' "${prov}" 2>/dev/null || true)"
  fi
  if [[ -d "${rocknix_abs}" && -f "${prov}" && "${resolved_ref}" == "${ROCKNIX_REF}" ]]; then
    return 0
  fi
  log "syncing ROCKNIX SM8550 sources (${ROCKNIX_REF})"
  "${script_dir}/sync-rocknix-sources.sh" --ref "${ROCKNIX_REF}" --dest "${THORCH_ROCKNIX_DIR}"
}

kernel_input_digest() {
  local input_dir input_abs input_file

  {
    printf 'source-ref=%s\n' "${source_ref}"
    printf 'base-config='
    [[ -f "${config_abs}" ]] && sha256sum "${config_abs}" || printf 'missing\n'
    printf 'fragment='
    [[ -f "${fragment_abs}" ]] && sha256sum "${fragment_abs}" || printf 'missing\n'
    for input_dir in "${patch_dirs[@]}" "${dts_patch_dirs[@]}"; do
      [[ -n "${input_dir}" ]] || continue
      input_abs="$(path_abs "${input_dir}")"
      printf 'patch-dir=%s\n' "${input_abs}"
      [[ -d "${input_abs}" ]] || continue
      while IFS= read -r input_file; do
        printf 'patch-file=%s\n' "${input_file}"
        sha256sum "${input_file}"
      done < <(find "${input_abs}" -maxdepth 1 -type f -name '*.patch' | LC_ALL=C sort)
    done

    printf 'dts-dir=%s\n' "${dts_abs}"
    if [[ -d "${dts_abs}" ]]; then
      while IFS= read -r input_file; do
        printf 'dts-file=%s\n' "${input_file}"
        sha256sum "${input_file}"
      done < <(find "${dts_abs}" -type f | LC_ALL=C sort)
    fi
  } | sha256sum | awk '{print $1}'
}

if [[ "${print_input_digest}" -eq 1 ]]; then
  kernel_input_digest
  exit 0
fi

ensure_rocknix_sources
require_cmd curl depmod git install make pahole rsync sha256sum tar xz "${cross_compile}gcc"

[[ -f "${config_abs}" ]] || die "missing base kernel config: ${config_abs}"
[[ -f "${fragment_abs}" ]] || die "missing Thorch kernel config fragment: ${fragment_abs}"
[[ -d "${dts_abs}" ]] || die "missing ROCKNIX DTS overlay directory: ${dts_abs}"

if [[ "${fetch}" -eq 1 ]]; then
  cache_dir="$(path_abs "${THORCH_BUILD_DIR}/cache/kernel")"
  tarball_name="${tarball_url%%\?*}"
  tarball_name="${tarball_name##*/}"
  [[ -n "${tarball_name}" ]] || die "could not determine tarball filename from ${tarball_url}"
  tarball_path="${cache_dir}/${tarball_name}"

  install -d "${cache_dir}"
  if [[ -f "${tarball_path}" ]] && tar -tf "${tarball_path}" >/dev/null 2>&1; then
    log "using cached kernel tarball ${tarball_name}"
  else
    log "downloading kernel tarball ${tarball_name}"
    curl -fL --continue-at - -o "${tarball_path}" "${tarball_url}"
  fi
  if [[ -n "${tarball_sha256}" ]]; then
    printf '%s  %s\n' "${tarball_sha256}" "${tarball_path}" | sha256sum -c -
  fi

  case "${source_abs}" in
    "${root}/${THORCH_BUILD_DIR}/"*) rm -rf "${source_abs}" ;;
    *) [[ ! -e "${source_abs}" ]] || die "refusing to overwrite custom kernel source path: ${source_abs}" ;;
  esac
  install -d "${source_abs}"
  log "extracting ${tarball_name}"
  tar -xf "${tarball_path}" --strip-components=1 -C "${source_abs}"
  git -C "${source_abs}" init -q
  git -C "${source_abs}" config user.name "$(git -C "${root}" config --get user.name || printf 'jaewun')"
  git -C "${source_abs}" config user.email "$(git -C "${root}" config --get user.email || printf 'jaewun@users.noreply.github.com')"
fi

[[ -d "${source_abs}/.git" ]] || die "missing kernel source directory: ${source_abs}"

apply_patch_file() {
  local patch_file="$1" strict="${2:-1}"
  local rel="${patch_file#"${root}/"}"

  if git -C "${source_abs}" apply --check --whitespace=nowarn "${patch_file}" >/dev/null 2>&1; then
    log "applying patch ${rel}"
    git -C "${source_abs}" apply --whitespace=nowarn "${patch_file}"
  elif git -C "${source_abs}" apply --reverse --check --whitespace=nowarn "${patch_file}" >/dev/null 2>&1; then
    warn "patch already applied, skipping: ${rel}"
  elif [[ "${strict}" -eq 0 ]] && patch -d "${source_abs}" -p1 --dry-run --forward --batch < "${patch_file}" >/dev/null 2>&1; then
    log "applying ROCKNIX patch (offset/fuzz) ${rel}"
    patch -d "${source_abs}" -p1 --forward --batch < "${patch_file}" >/dev/null
  elif [[ "${strict}" -eq 0 ]] && patch -d "${source_abs}" -p1 --dry-run --reverse --batch < "${patch_file}" >/dev/null 2>&1; then
    warn "ROCKNIX patch already applied, skipping: ${rel}"
  else
    local strict_note=""
    [[ "${strict}" -eq 1 ]] && strict_note=" (zero-fuzz required)"
    die "patch does not apply cleanly${strict_note}: ${patch_file}"
  fi
}

apply_patch_dir() {
  local patch_dir="$1" patch_abs patch_file strict=1

  patch_abs="$(path_abs "${patch_dir}")"
  if [[ "${patch_dir}" == "${THORCH_ROCKNIX_DIR}"* || "${patch_abs}" == *"/${THORCH_ROCKNIX_DIR}/"* ]]; then
    strict=0
  fi
  if [[ ! -d "${patch_abs}" ]]; then
    warn "patch directory missing, skipping: ${patch_abs}"
    return 0
  fi
  while IFS= read -r patch_file; do
    apply_patch_file "${patch_file}" "${strict}"
  done < <(find "${patch_abs}" -maxdepth 1 -type f -name '*.patch' | LC_ALL=C sort)
}

patch_marker="${source_abs}/.thorch-patches-applied"
patch_input_digest="$(kernel_input_digest)"
if [[ "${skip_kernel_patches}" -eq 1 ]]; then
  log "skipping kernel patch application for existing source checkout"
elif [[ "${fetch}" -eq 0 && -f "${patch_marker}" ]]; then
  stored_patch_input_digest="$(cat "${patch_marker}")"
  [[ "${stored_patch_input_digest}" == "${patch_input_digest}" ]] ||
    die "kernel patch or DTS inputs changed; rerun without --no-fetch for a clean tree"
  log "using already-patched kernel source tree"
else
  log "applying ROCKNIX + Thorch kernel patches"
  for patch_dir in "${patch_dirs[@]}"; do
    [[ -n "${patch_dir}" ]] || continue
    apply_patch_dir "${patch_dir}"
  done
  if [[ -n "$(git -C "${source_abs}" status --porcelain)" ]]; then
    git -C "${source_abs}" add -A
    git -C "${source_abs}" commit -q -m "rocknix and thorch patches"
  fi
fi

log "copying ROCKNIX SM8550 DTS overlays"
rsync -a "${dts_abs}/" "${source_abs}/arch/arm64/boot/dts/"

log "applying Thorch DTS patches"
for patch_dir in "${dts_patch_dirs[@]}"; do
  [[ -n "${patch_dir}" ]] || continue
  apply_patch_dir "${patch_dir}"
done

# Validate critical Thor devicetree expectations after patching.
thor_ayn_dts="${source_abs}/arch/arm64/boot/dts/qcom/qcs8550-ayn-common.dtsi"
thor_board_dts="${source_abs}/arch/arm64/boot/dts/qcom/qcs8550-ayn-thor.dts"
[[ -f "${thor_ayn_dts}" ]] || die "missing final AYN common DTS: ${thor_ayn_dts}"
[[ -f "${thor_board_dts}" ]] || die "missing final Thor DTS: ${thor_board_dts}"
! grep -Fq 'sdhci-caps-mask' "${thor_ayn_dts}" ||
  die "final AYN common DTS still masks UHS-I capabilities"
grep -Fq 'axis-range = <1024>;' "${thor_board_dts}" ||
  die "final Thor DTS does not set axis-range = <1024>"
! grep -Fq 'touchscreen-swapped-x-y' "${thor_board_dts}" ||
  die "final Thor DTS still sets touchscreen-swapped-x-y"
grep -Fq 'qcom,vmax-mv = <1300>;' "${thor_board_dts}" ||
  die "final Thor DTS does not configure 1300 mV LRA haptics"
grep -Fq 'hall_lid_n:' "${thor_board_dts}" ||
  die "final Thor DTS is missing hall_lid_n pull-up pinctrl"

if [[ "${skip_kernel_patches}" -eq 0 ]]; then
  printf '%s\n' "${patch_input_digest}" > "${patch_marker}"
fi

if [[ "${reuse_build_dir}" -eq 1 && -f "${build_abs}/.config" ]]; then
  log "reusing kernel build directory at ${build_abs}"
else
  rm -rf "${build_abs}"
  install -d "${build_abs}"
  install -Dm644 "${config_abs}" "${build_abs}/.config"
fi

apply_config_line() {
  local line="$1" key value symbol string

  if [[ "${line}" =~ ^[[:space:]]*#[[:space:]]CONFIG_([A-Za-z0-9_]+)[[:space:]]is[[:space:]]not[[:space:]]set[[:space:]]*$ ]]; then
    bash "${source_abs}/scripts/config" --file "${build_abs}/.config" --disable "${BASH_REMATCH[1]}"
    return 0
  fi

  line="${line%%#*}"
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  [[ -n "${line}" ]] || return 0
  [[ "${line}" == CONFIG_*=* ]] || return 0

  key="${line%%=*}"
  value="${line#*=}"
  symbol="${key#CONFIG_}"
  case "${value}" in
    y) bash "${source_abs}/scripts/config" --file "${build_abs}/.config" --enable "${symbol}" ;;
    m) bash "${source_abs}/scripts/config" --file "${build_abs}/.config" --module "${symbol}" ;;
    n) bash "${source_abs}/scripts/config" --file "${build_abs}/.config" --disable "${symbol}" ;;
    \"*\")
      string="${value:1:${#value}-2}"
      bash "${source_abs}/scripts/config" --file "${build_abs}/.config" --set-str "${symbol}" "${string}"
      ;;
    *) bash "${source_abs}/scripts/config" --file "${build_abs}/.config" --set-val "${symbol}" "${value}" ;;
  esac
}

log "applying Thorch kernel config fragment"
while IFS= read -r line || [[ -n "${line}" ]]; do
  apply_config_line "${line}"
done < "${fragment_abs}"
apply_config_line 'CONFIG_INITRAMFS_SOURCE=""'
apply_config_line 'CONFIG_DEFAULT_HOSTNAME="Thorch"'
apply_config_line "CONFIG_LOCALVERSION=\"${kernel_localversion}\""
apply_config_line "CONFIG_LOCALVERSION_AUTO=n"

make_args=(
  -C "${source_abs}"
  O="${build_abs}"
  ARCH=arm64
  CROSS_COMPILE="${cross_compile}"
  LOCALVERSION=
)

log "resolving kernel config"
make "${make_args[@]}" olddefconfig

required_y=(
  EFI_STUB
  FW_LOADER_COMPRESS
  FW_LOADER_COMPRESS_ZSTD
  QCOM_QSEECOM
  QCOM_QSEECOM_UEFISECAPP
  BTRFS_FS
  EXT4_FS
  VFAT_FS
  ZSTD_DECOMPRESS
  CRYPTO_CRC32C
  SCSI_UFS_QCOM
  PHY_QCOM_QMP_UFS
  MMC_SDHCI_MSM
  ZRAM
  ZRAM_DEF_COMP_ZSTD
  ANDROID_BINDER_IPC
  ANDROID_BINDERFS
  SCHED_CLASS_EXT
  DEBUG_INFO_BTF
  FUNCTION_TRACER
  DYNAMIC_FTRACE
  KALLSYMS_ALL
  UNICODE
  CPU_FREQ_DEFAULT_GOV_SCHEDUTIL
)
for symbol in "${required_y[@]}"; do
  grep -q "^CONFIG_${symbol}=y$" "${build_abs}/.config" ||
    die "kernel config: CONFIG_${symbol} did not resolve to y"
done

required_m=(
  HID_STEAM
)
for symbol in "${required_m[@]}"; do
  grep -q "^CONFIG_${symbol}=m$" "${build_abs}/.config" ||
    die "kernel config: CONFIG_${symbol} did not resolve to m"
done

mapfile -t dtb_targets < <(
  find "${dts_abs}/qcom" -maxdepth 1 -name 'qcs8550-*.dts' \
  | LC_ALL=C sort | sed 's|.*/qcom/||; s|\.dts$|.dtb|; s|^|qcom/|'
)
[[ "${#dtb_targets[@]}" -gt 0 ]] || die "no ROCKNIX qcs8550 DTS files found in ${dts_abs}/qcom/"

log "building Linux ${expected_kernel_release}, ${#dtb_targets[@]} SM8550 DTBs, and modules"
make "${make_args[@]}" -j"${jobs}" DTC_FLAGS=-@ Image "${dtb_targets[@]}" modules
kernver="$(make "${make_args[@]}" -s kernelrelease)"
[[ -n "${kernver}" ]] || die "unable to determine built kernel release"
[[ "${kernver}" == "${expected_kernel_release}" ]] ||
  die "built kernel release is ${kernver}, expected ${expected_kernel_release}"

image="${build_abs}/arch/arm64/boot/Image"
[[ -f "${image}" ]] || die "kernel build did not produce ${image}"
dtb_paths=()
for dtb_target in "${dtb_targets[@]}"; do
  dtb_path="${build_abs}/arch/arm64/boot/dts/${dtb_target}"
  [[ -f "${dtb_path}" ]] || die "kernel build did not produce ${dtb_path}"
  dtb_paths+=("${dtb_path}")
done

modules_stage="${build_abs}/modules-stage"
rm -rf "${modules_stage}"
install -d "${modules_stage}/usr"
log "installing modules for ${kernver}"
make "${make_args[@]}" INSTALL_MOD_PATH="${modules_stage}/usr" INSTALL_MOD_STRIP=1 DEPMOD=/bin/true modules_install
depmod -b "${modules_stage}/usr" "${kernver}"
[[ -d "${modules_stage}/usr/lib/modules/${kernver}" ]] ||
  die "modules_install did not produce usr/lib/modules/${kernver}"

log "staging kernel outputs into ${dest_abs}"
rm -rf "${dest_abs}"
install -d "${dest_abs}/dtbs" "${dest_abs}/modroot/usr/lib/modules"
install -Dm644 "${image}" "${dest_abs}/Image"
for dtb_file in "${dtb_paths[@]}"; do
  install -Dm644 "${dtb_file}" "${dest_abs}/dtbs/$(basename "${dtb_file}")"
done
rsync -a "${modules_stage}/usr/lib/modules/${kernver}/" "${dest_abs}/modroot/usr/lib/modules/${kernver}/"
printf '%s\n' "${kernver}" > "${dest_abs}/kernelrelease"

{
  printf 'THORCH_KERNEL_SOURCE=source-built\n'
  printf 'THORCH_KERNEL_REF=%s\n' "${source_ref}"
  printf 'THORCH_KERNEL_RELEASE=%s\n' "${kernver}"
  printf 'THORCH_KERNEL_PATCH_INPUT_DIGEST=%s\n' "${patch_input_digest}"
  date -u '+THORCH_KERNEL_BUILT_AT=%Y-%m-%dT%H:%M:%SZ'
} > "${dest_abs}/PROVENANCE"

log "Thorch kernel artifacts ready in ${dest_abs} (${kernver})"
