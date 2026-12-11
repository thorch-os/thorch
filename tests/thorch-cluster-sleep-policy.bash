#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
sleep_conf="${root}/packages/thorch-bsp/payload/etc/systemd/sleep.conf.d/50-thorch-native-suspend.conf"
cmdline_file="${root}/packages/thorch-bsp/payload/usr/lib/thorch/kernel-cmdline"
image_checker="${root}/scripts/check-thorch-image.sh"
usb_rule="${root}/packages/thorch-bsp/payload/usr/lib/udev/rules.d/99-thorch-sm8550-usb-autosuspend.rules"
sleep_hooks="${root}/packages/thorch-bsp/payload/usr/lib/systemd/system-sleep"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

grep -qx 'MemorySleepMode=s2idle' "${sleep_conf}" ||
  fail "systemd does not select s2idle"
grep -q 'mem_sleep_default=s2idle' "${cmdline_file}" ||
  fail "kernel cmdline does not default to s2idle"
! grep -q 'mem_sleep_default=deep' "${cmdline_file}" ||
  fail "kernel cmdline still defaults to deep suspend"
grep -q "mem_sleep_default=s2idle" "${image_checker}" ||
  fail "raw image validation does not enforce the s2idle kernel default"

[[ -x "${sleep_hooks}/thorch-cpuidle-state1" ]] ||
  fail "BSP is missing executable thorch-cpuidle-state1 sleep hook"
[[ -x "${sleep_hooks}/thorch-usb-role" ]] ||
  fail "BSP is missing executable thorch-usb-role sleep hook"
for legacy in thorch-powerkey-wake-guard thorch-rgb thorch-sleep-powersave thorch-usb-role-suspend; do
  [[ ! -e "${sleep_hooks}/${legacy}" ]] ||
    fail "legacy sleep hook still present: ${legacy}"
done

grep -q 'KERNEL=="\*\.usb"' "${usb_rule}" &&
  grep -q 'DRIVERS=="dwc3-qcom"' "${usb_rule}" ||
  fail "USB autosuspend rule does not target the SM8550 DWC3 controller"
grep -q 'ATTR{power/control}="auto"' "${usb_rule}" ||
  fail "USB autosuspend rule does not enable runtime PM"

printf 'thorch cluster sleep policy checks passed\n'
