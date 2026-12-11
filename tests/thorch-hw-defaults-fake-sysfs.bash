#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="${root}/packages/thorch-bsp/payload/usr/bin/thorch-hw-defaults"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

mkdir -p \
  "${tmp}/sys/class/devfreq/gpu0" \
  "${tmp}/sys/devices/system/cpu/cpufreq" \
  "${tmp}/sys/devices/system/cpu/cpufreq/policy0" \
  "${tmp}/sys/devices/system/cpu/cpufreq/policy4" \
  "${tmp}/sys/devices/system/cpu/cpufreq/policy7" \
  "${tmp}/sys/devices/system/cpu/cpu0/cpuidle/state1"

printf '0\n' > "${tmp}/sys/devices/system/cpu/cpufreq/boost"
printf '0\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy0/boost"
printf '0\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy4/boost"
printf '0\n' > "${tmp}/sys/devices/system/cpu/cpu0/cpuidle/state1/disable"
ln -s /dev/full "${tmp}/sys/devices/system/cpu/cpufreq/policy7/boost"
printf 'schedutil\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy0/scaling_governor"
printf 'performance schedutil powersave\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy0/scaling_available_governors"
printf 'schedutil\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy4/scaling_governor"
printf 'performance schedutil powersave\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy4/scaling_available_governors"
printf 'schedutil\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_governor"
printf 'performance schedutil powersave\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_available_governors"
printf '1900800\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq"
printf '2016000\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq"
printf '2304000\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq"
printf '2419200 2803200\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy4/scaling_available_frequencies"
printf '2841600\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy4/scaling_boost_frequencies"
printf '2995200\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq"
printf '3187200\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy7/cpuinfo_max_freq"
printf 'simple_ondemand\n' > "${tmp}/sys/class/devfreq/gpu0/governor"
printf 'performance simple_ondemand powersave userspace\n' > "${tmp}/sys/class/devfreq/gpu0/available_governors"

THORCH_HW_DEFAULTS_SYSFS_ROOT="${tmp}/sys" THORCH_CPU_BOOST=1 THORCH_CPU_GOVERNOR=performance THORCH_GPU_GOVERNOR=performance "${script}" apply

[[ "$(cat "${tmp}/sys/devices/system/cpu/cpu0/cpuidle/state1/disable")" == "1" ]] || fail "ROCKNIX CPU0 idle workaround was not applied"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/boost")" == "1" ]] || fail "global boost was not enabled"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy4/boost")" == "1" ]] || fail "policy4 boost was not enabled"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy0/boost")" == "0" ]] || fail "policy0 without boost frequencies should be left alone"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq")" == "2016000" ]] || fail "policy0 max freq was not raised"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq")" == "2841600" ]] || fail "policy4 boost max freq was not raised"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq")" == "3187200" ]] || fail "policy7 prime max freq was not raised"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy0/scaling_governor")" == "performance" ]] || fail "policy0 governor was not set"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy4/scaling_governor")" == "performance" ]] || fail "policy4 governor was not set"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_governor")" == "performance" ]] || fail "policy7 governor was not set"
[[ "$(cat "${tmp}/sys/class/devfreq/gpu0/governor")" == "performance" ]] || fail "gpu governor was not set"

printf '0\n' > "${tmp}/sys/devices/system/cpu/cpufreq/boost"
printf '0\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy0/boost"
printf '0\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy4/boost"
printf '2995200\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq"

THORCH_HW_DEFAULTS_SYSFS_ROOT="${tmp}/sys" THORCH_CPU_BOOST=0 "${script}" apply

[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/boost")" == "0" ]] || fail "global boost was not disabled"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy4/boost")" == "0" ]] || fail "policy4 boost was not disabled"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq")" == "2995200" ]] || fail "boost-disabled apply should not raise max freq"

THORCH_HW_DEFAULTS_SYSFS_ROOT="${tmp}/sys" THORCH_CPU_BOOST=0 THORCH_DISABLE_CPU0_IDLE_STATE1=0 "${script}" apply
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpu0/cpuidle/state1/disable")" == "0" ]] || fail "CPU0 idle workaround override did not re-enable the state"

rm -f "${tmp}/sys/devices/system/cpu/cpufreq/policy7/boost"
status_output="$(THORCH_HW_DEFAULTS_SYSFS_ROOT="${tmp}/sys" THORCH_CPU_BOOST=0 "${script}" status)"
grep -q 'cpu0/cpuidle/state1/disable=0' <<< "${status_output}" || fail "status did not report CPU0 idle workaround state"
grep -q 'policy4/boost=0' <<< "${status_output}" || fail "status did not report current boost-capable policy state"
grep -q 'policy0/scaling_governor=performance' <<< "${status_output}" || fail "status did not report cpu governor state"
grep -q 'gpu0/governor=simple_ondemand' <<< "${status_output}" || fail "default GPU governor was not simple_ondemand"

printf '124800000 220000000 295000000 348000000 401000000 475000000 550000000 615000000 680000000\n' > "${tmp}/sys/class/devfreq/gpu0/available_frequencies"
printf '124800000\n' > "${tmp}/sys/class/devfreq/gpu0/min_freq"
printf '680000000\n' > "${tmp}/sys/class/devfreq/gpu0/max_freq"
printf '595200 1843200 2092800 2476800 2956800\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_available_frequencies"
printf '3187200\n' > "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_boost_frequencies"

THORCH_HW_DEFAULTS_SYSFS_ROOT="${tmp}/sys" THORCH_CPU_BOOST=1 THORCH_CPU_UNDERCLOCK=small THORCH_GPU_MIN_MHZ=220 THORCH_GPU_MAX_MHZ=550 "${script}" apply
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq")" == "2419200" ]] || fail "small underclock did not snap policy4 max freq"
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq")" == "2476800" ]] || fail "small underclock did not set policy7 max freq to 2476800"
[[ "$(cat "${tmp}/sys/class/devfreq/gpu0/min_freq")" == "220000000" ]] || fail "gpu min_freq was not raised to 220 MHz"
[[ "$(cat "${tmp}/sys/class/devfreq/gpu0/max_freq")" == "550000000" ]] || fail "gpu max_freq was not capped to 550 MHz"

THORCH_HW_DEFAULTS_SYSFS_ROOT="${tmp}/sys" THORCH_CPU_BOOST=1 THORCH_CPU_UNDERCLOCK=custom THORCH_CPU_MAX_POLICY0=1555200 THORCH_CPU_MAX_POLICY3=2803200 THORCH_CPU_MAX_POLICY7=3187200 THORCH_GPU_MIN_MHZ=680 THORCH_GPU_MAX_MHZ=680 "${script}" apply
[[ "$(cat "${tmp}/sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq")" == "3187200" ]] || fail "custom policy7 max freq did not allow boost OPP"
[[ "$(cat "${tmp}/sys/class/devfreq/gpu0/min_freq")" == "680000000" ]] || fail "gpu min_freq was not locked to 680 MHz"
[[ "$(cat "${tmp}/sys/class/devfreq/gpu0/max_freq")" == "680000000" ]] || fail "gpu max_freq was not set to 680 MHz"

printf 'ok\n'
