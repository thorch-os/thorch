#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fragment="${root}/packages/linux-thorch/thorch-kernel.config"
build_script="${root}/scripts/build-thorch-kernel.sh"
common_dts_patch="${root}/packages/linux-thorch/dts-patches/0001-arm64-dts-qcom-qcs8550-ayn-common-s2idle-dp-uhs.patch"
thor_dts_patch="${root}/packages/linux-thorch/dts-patches/0002-arm64-dts-qcom-qcs8550-ayn-thor-hardware-fixes.patch"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

[[ -f "${fragment}" ]] || fail "missing ${fragment}"
[[ ! -e "${root}/packages/linux-thorch/waydroid-kernel.config" ]] ||
  fail "legacy waydroid-kernel.config still present"

for symbol in \
  EFI_STUB \
  FW_LOADER_COMPRESS \
  FW_LOADER_COMPRESS_ZSTD \
  BTRFS_FS \
  ZRAM_DEF_COMP_ZSTD \
  UNICODE \
  DEBUG_INFO_BTF \
  SCHED_CLASS_EXT \
  ANDROID_BINDER_IPC \
  FTRACE \
  FUNCTION_TRACER \
  DYNAMIC_FTRACE \
  KPROBES \
  KPROBE_EVENTS \
  UPROBE_EVENTS \
  PERF_EVENTS \
  BPF_EVENTS \
  CPU_FREQ_DEFAULT_GOV_SCHEDUTIL; do
  grep -qx "CONFIG_${symbol}=y" "${fragment}" ||
    fail "kernel fragment does not enable CONFIG_${symbol}"
done
grep -qx '# CONFIG_DEBUG_INFO_REDUCED is not set' "${fragment}" ||
  fail "kernel fragment leaves reduced debug info enabled"
grep -qx '# CONFIG_CPU_FREQ_DEFAULT_GOV_PERFORMANCE is not set' "${fragment}" ||
  fail "kernel fragment leaves the performance governor as the default"
grep -qx 'CONFIG_EROFS_FS=m' "${fragment}" ||
  fail "kernel fragment does not enable CONFIG_EROFS_FS=m"
grep -qx 'CONFIG_HID_STEAM=m' "${fragment}" ||
  fail "kernel fragment does not enable CONFIG_HID_STEAM=m"
grep -qx 'CONFIG_STEAM_FF=y' "${fragment}" ||
  fail "kernel fragment does not enable CONFIG_STEAM_FF=y"

grep -q 'require_cmd .*pahole' "${build_script}" ||
  fail "kernel builder does not require pahole for BTF generation"
grep -q 'kernel patch or DTS inputs changed; rerun without --no-fetch' "${build_script}" ||
  fail "incremental kernel builds do not reject stale removed patches"
grep -q 'patch_input_digest="$(kernel_input_digest)"' "${build_script}" ||
  fail "kernel builder does not fingerprint its patch and DTS inputs"

! grep -q 'CONFIG_MMC_SDHCI_MSM_DOWNSTREAM' "${fragment}" ||
  fail "kernel fragment still enables the downstream SDHCI driver"
! grep -q 'max-sd-hs-hz = <37500000>;' "${build_script}" ||
  fail "kernel builder still enforces legacy 37.5 MHz SD clock cap"

grep -Fq -- '-	sdhci-caps-mask = <0x3 0x0>;' "${common_dts_patch}" ||
  fail "AYN common DTS patch does not re-enable UHS-I SDR104"
grep -Fq 'link-frequencies =' "${common_dts_patch}" ||
  fail "AYN common DTS patch does not enable HBR3 DP link frequencies"

grep -Fq 'axis-range = <1024>;' "${thor_dts_patch}" ||
  fail "Thor DTS patch does not override rsinput stick range to 1024 counts"
grep -Fq 'qcom,vmax-mv = <1300>;' "${thor_dts_patch}" ||
  fail "Thor DTS patch does not configure 1300 mV LRA haptics"
grep -Fq 'hall_lid_n' "${thor_dts_patch}" ||
  fail "Thor DTS patch does not configure Hall lid pull-up pinctrl"
grep -Fq 'pocknix,brightness-gamma-milli = <2700>;' "${thor_dts_patch}" ||
  fail "Thor DTS patch does not calibrate lower panel brightness gamma"

grep -Fq '! grep -Fq '\''sdhci-caps-mask'\'' "${thor_ayn_dts}"' "${build_script}" ||
  fail "kernel builder does not assert UHS SDR104 enablement on final DTS"
grep -Fq 'axis-range = <1024>;' "${build_script}" ||
  fail "kernel builder does not validate Thor stick range override on final DTS"

printf 'thorch Linux 7.3 kernel, LAVD, UHS SD, and Thor DTS checks passed\n'
