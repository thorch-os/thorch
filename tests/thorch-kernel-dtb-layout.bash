#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
syncer="${root}/scripts/sync-rocknix-sources.sh"
builder="${root}/scripts/build-thorch-kernel.sh"
validator="${root}/scripts/check-thorch-image.sh"
bls_deploy="${root}/packages/thorch-bsp/payload/usr/bin/thorch-bls-deploy"
boot_check="${root}/packages/thorch-bsp/payload/usr/bin/thorch-check-boot"
cmdline="${root}/packages/thorch-bsp/payload/usr/lib/thorch/kernel-cmdline"
kernel_pkgbuild="${root}/packages/linux-thorch/PKGBUILD"
openabl_pkgbuild="${root}/packages/thorch-openabl/PKGBUILD"
manifest_cli="${root}/scripts/package-manifest.py"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

[[ -x "${syncer}" ]] || fail "missing executable scripts/sync-rocknix-sources.sh"
[[ ! -e "${root}/scripts/sync-rocknix-kernel.sh" ]] ||
  fail "legacy scripts/sync-rocknix-kernel.sh still present"
[[ ! -e "${root}/scripts/import-rocknix-kernel.sh" ]] ||
  fail "legacy scripts/import-rocknix-kernel.sh still present"
[[ ! -e "${root}/packages/thorch-bsp/payload/usr/lib/thorch/boot_image.py" ]] ||
  fail "legacy Android boot_image.py helper still present"
[[ ! -e "${root}/packages/thorch-bsp/payload/usr/bin/thorch-rebuild-abl-kernel" ]] ||
  fail "legacy thorch-rebuild-abl-kernel helper still present"

grep -q 'find "${dts_abs}/qcom"' "${builder}" ||
  fail "kernel builder does not derive its DTB manifest from ROCKNIX overlays"
grep -q 'DTC_FLAGS=-@ Image "${dtb_targets\[@\]}" modules' "${builder}" ||
  fail "kernel builder does not build Image, overlay DTBs, and modules"
grep -q 'install -Dm644 "${image}" "${dest_abs}/Image"' "${builder}" ||
  fail "kernel builder does not stage raw Image into kernel-out"
grep -q 'rsync -a "${modules_stage}/usr/lib/modules/${kernver}/" "${dest_abs}/modroot/usr/lib/modules/${kernver}/"' "${builder}" ||
  fail "kernel builder does not stage modules into kernel-out"

grep -q 'kernel_dir="${pkgdir}/usr/lib/thorch/kernel"' "${kernel_pkgbuild}" ||
  fail "linux-thorch does not install Image and DTBs under /usr/lib/thorch/kernel"
grep -q 'THORCH_KERNEL_OUT_DIR' "${kernel_pkgbuild}" ||
  fail "linux-thorch does not package from THORCH_KERNEL_OUT_DIR"

[[ -f "${openabl_pkgbuild}" ]] || fail "thorch-openabl PKGBUILD is missing"
grep -q 'openabl-v${pkgver}.tar.gz' "${openabl_pkgbuild}" ||
  fail "thorch-openabl does not pull OpenABL upstream tarball"

grep -q 'allow_mismatched_32bit_el0' "${cmdline}" ||
  fail "kernel cmdline drops asymmetric 32-bit EL0 support"
grep -q 'mem_sleep_default=s2idle' "${cmdline}" ||
  fail "kernel cmdline drops s2idle sleep default"

for target in "${bls_deploy}" "${boot_check}" "${validator}"; do
  grep -q 'qcs8550-ayn-thor.dtb' "${target}" ||
    fail "$(basename "${target}") does not enforce the Thor DTB"
done
grep -q 'allow_mismatched_32bit_el0' "${validator}" ||
  fail "image validator does not verify asymmetric 32-bit EL0 cmdline flag"

kernel_order="$(python3 "${manifest_cli}" --repo "${root}" profile build | grep -n '^linux-thorch$' | cut -d: -f1)"
openabl_order="$(python3 "${manifest_cli}" --repo "${root}" profile build | grep -n '^thorch-openabl$' | cut -d: -f1)"
bsp_order="$(python3 "${manifest_cli}" --repo "${root}" profile build | grep -n '^thorch-bsp$' | cut -d: -f1)"
[[ -n "${kernel_order}" && -n "${openabl_order}" && -n "${bsp_order}" ]] ||
  fail "core boot packages missing from manifest"
(( openabl_order < bsp_order )) ||
  fail "thorch-openabl is not ordered before thorch-bsp"

printf 'thorch OpenABL + BLS kernel and DTB layout checks passed\n'
