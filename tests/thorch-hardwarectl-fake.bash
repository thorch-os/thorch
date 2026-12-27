#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="${root}/packages/thorch-bsp/payload/usr/bin/thorch-hardwarectl"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

cat > "${tmp}/hardware.conf" <<'EOF'
THORCH_CPU_BOOST=1
THORCH_DISABLE_CPU0_IDLE_STATE1=0
THORCH_CPU_GOVERNOR=performance
THORCH_GPU_GOVERNOR=performance
THORCH_FAN_PROFILE=moderate
THORCH_FAN_SENSOR_MODE=max
THORCH_RGB_MODE=battery
THORCH_RGB_BRIGHTNESS=255
THORCH_RGB_STATIC_R=0
THORCH_RGB_STATIC_G=128
THORCH_RGB_STATIC_B=255
EOF

cat > "${tmp}/hw-defaults" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'hw-defaults %s boost=%s idle=%s cpu=%s gpu=%s\n' "$*" "${THORCH_CPU_BOOST:-unset}" "${THORCH_DISABLE_CPU0_IDLE_STATE1:-unset}" "${THORCH_CPU_GOVERNOR:-unset}" "${THORCH_GPU_GOVERNOR:-unset}" >> "${THORCH_TEST_LOG:?}"
EOF

cat > "${tmp}/systemctl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'systemctl %s\n' "$*" >> "${THORCH_TEST_LOG:?}"
state="${THORCH_TEST_SYSTEMCTL_STATE:?}"
service="${!#}"
case "${1:-}" in
  is-enabled)
    [[ -e "${state}/${service}" ]]
    ;;
  enable)
    : > "${state}/${service}"
    ;;
  disable)
    rm -f -- "${state}/${service}"
    ;;
esac
EOF

cat > "${tmp}/rgb" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'rgb %s\n' "$*" >> "${THORCH_TEST_LOG:?}"
EOF

cat > "${tmp}/fancontrol" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'fancontrol %s\n' "$*" >> "${THORCH_TEST_LOG:?}"
EOF

chmod 755 "${tmp}/hw-defaults" "${tmp}/systemctl" "${tmp}/rgb" "${tmp}/fancontrol"
log="${tmp}/actions.log"
mkdir -p "${tmp}/systemctl-state"
: > "${tmp}/systemctl-state/thorch-lavd.service"

run_ctl() {
  THORCH_HARDWARE_CONFIG="${tmp}/hardware.conf" \
  THORCH_HARDWARE_DEFAULTS="${tmp}/hw-defaults" \
  THORCH_HARDWARE_SYSTEMCTL="${tmp}/systemctl" \
  THORCH_HARDWARE_RGB="${tmp}/rgb" \
  THORCH_HARDWARE_FANCONTROL="${tmp}/fancontrol" \
  THORCH_HARDWARE_SKIP_PKEXEC=1 \
  THORCH_TEST_SYSTEMCTL_STATE="${tmp}/systemctl-state" \
  THORCH_TEST_LOG="${log}" \
    "${script}" "$@"
}

run_ctl set scheduler regular
[[ ! -e "${tmp}/systemctl-state/thorch-lavd.service" ]] || fail "regular scheduler did not disable LAVD"
grep -qx 'systemctl disable --now thorch-lavd.service' "${log}" || fail "regular scheduler did not stop and disable LAVD"

: > "${log}"
run_ctl set scheduler lavd
[[ -e "${tmp}/systemctl-state/thorch-lavd.service" ]] || fail "LAVD scheduler did not enable its service"
grep -qx 'systemctl enable --now thorch-lavd.service' "${log}" || fail "LAVD scheduler did not start and enable its service"

: > "${log}"
run_ctl set cpu-boost off
grep -qx 'THORCH_CPU_BOOST=0' "${tmp}/hardware.conf" || fail "cpu boost was not updated"
grep -qx 'hw-defaults apply boost=0 idle=0 cpu=performance gpu=performance' "${log}" || fail "cpu boost did not apply hardware defaults with saved config"

: > "${log}"
run_ctl set governors schedutil simple_ondemand
grep -qx 'THORCH_CPU_GOVERNOR=schedutil' "${tmp}/hardware.conf" || fail "cpu governor was not updated"
grep -qx 'THORCH_GPU_GOVERNOR=simple_ondemand' "${tmp}/hardware.conf" || fail "gpu governor was not updated"
grep -qx 'hw-defaults apply boost=0 idle=0 cpu=schedutil gpu=simple_ondemand' "${log}" || fail "governors did not apply hardware defaults with saved config"

: > "${log}"
run_ctl set cpu-governor powersave
grep -qx 'THORCH_CPU_GOVERNOR=powersave' "${tmp}/hardware.conf" || fail "cpu governor was not updated by single-governor setter"
grep -qx 'hw-defaults apply boost=0 idle=0 cpu=powersave gpu=simple_ondemand' "${log}" || fail "cpu governor setter did not apply hardware defaults with saved config"

: > "${log}"
run_ctl set gpu-governor auto
grep -qx 'THORCH_GPU_GOVERNOR=auto' "${tmp}/hardware.conf" || fail "gpu governor was not updated by single-governor setter"
grep -qx 'hw-defaults apply boost=0 idle=0 cpu=powersave gpu=auto' "${log}" || fail "gpu governor setter did not apply hardware defaults with saved config"

: > "${log}"
run_ctl set fan-profile aggressive
grep -qx 'THORCH_FAN_PROFILE=aggressive' "${tmp}/hardware.conf" || fail "fan profile was not updated"
grep -qx 'systemctl try-restart thorch-fancontrol.service' "${log}" || fail "fan profile did not restart fancontrol"

: > "${log}"
run_ctl set fan-state quiet average
grep -qx 'THORCH_FAN_PROFILE=quiet' "${tmp}/hardware.conf" || fail "fan state did not update profile"
grep -qx 'THORCH_FAN_SENSOR_MODE=average' "${tmp}/hardware.conf" || fail "fan state did not update sensor mode"
grep -qx 'systemctl try-restart thorch-fancontrol.service' "${log}" || fail "fan state did not restart fancontrol"

: > "${log}"
run_ctl set rgb-state static 200 1 2 3
grep -qx 'THORCH_RGB_MODE=static' "${tmp}/hardware.conf" || fail "rgb mode was not switched to static"
grep -qx 'THORCH_RGB_BRIGHTNESS=200' "${tmp}/hardware.conf" || fail "rgb brightness was not updated"
grep -qx 'THORCH_RGB_STATIC_R=1' "${tmp}/hardware.conf" || fail "static red was not updated"
grep -qx 'THORCH_RGB_STATIC_G=2' "${tmp}/hardware.conf" || fail "static green was not updated"
grep -qx 'THORCH_RGB_STATIC_B=3' "${tmp}/hardware.conf" || fail "static blue was not updated"
grep -qx 'rgb set 1 2 3' "${log}" || fail "rgb static apply did not run"

status_output="$(run_ctl status)"
grep -q '^scheduler: lavd$' <<< "${status_output}" || fail "status did not report scheduler selection"
grep -q '^cpu_boost: 0$' <<< "${status_output}" || fail "status did not report cpu boost"
grep -q '^disable_cpu0_idle_state1: 0$' <<< "${status_output}" || fail "status did not report CPU0 idle workaround"
grep -q '^cpu_governor: powersave$' <<< "${status_output}" || fail "status did not report cpu governor"
grep -q '^gpu_governor: auto$' <<< "${status_output}" || fail "status did not report gpu governor"
grep -q '^fan_profile: quiet$' <<< "${status_output}" || fail "status did not report fan profile"
grep -q '^rgb_mode: static$' <<< "${status_output}" || fail "status did not report rgb mode"

status_json="$(run_ctl status-json)"
python - "${status_json}" <<'PY'
import json
import sys

data = json.loads(sys.argv[1])
assert data["scheduler"] == "lavd"
assert data["cpu_boost_enabled"] is False
assert data["disable_cpu0_idle_state1"] == "0"
assert data["cpu_governor"] == "powersave"
assert data["gpu_governor"] == "auto"
assert data["fan_profile"] == "quiet"
assert data["fan_sensor_mode"] == "average"
assert data["rgb_mode"] == "static"
assert data["rgb_brightness"] == 200
assert data["rgb_static"] == [1, 2, 3]
assert data["rgb_static_hex"] == "#010203"
PY

default_config="${tmp}/default-hardware.conf"
: > "${default_config}"
default_status="$(THORCH_HARDWARE_CONFIG="${default_config}" "${script}" status)"
grep -q '^gpu_governor: simple_ondemand$' <<< "${default_status}" ||
  fail "hardware control default GPU governor was not simple_ondemand"

override_status="$(
  THORCH_HARDWARE_CONFIG="${default_config}" \
  THORCH_HARDWARE_SCHEDULER=regular \
    "${script}" status
)"
grep -q '^scheduler: regular$' <<< "${override_status}" ||
  fail "hardware control scheduler override was ignored"

: > "${log}"
run_ctl set profile eco
grep -qx 'THORCH_PERF_PROFILE=eco' "${tmp}/hardware.conf" || fail "eco profile not saved"
grep -qx 'THORCH_CPU_UNDERCLOCK=large' "${tmp}/hardware.conf" || fail "eco profile did not set large underclock"
grep -qx 'THORCH_GPU_MAX_MHZ=550' "${tmp}/hardware.conf" || fail "eco profile did not cap GPU at 550 MHz"
grep -qx 'THORCH_FAN_PROFILE=quiet' "${tmp}/hardware.conf" || fail "eco profile did not select quiet fan"
grep -qx 'systemctl try-restart thorch-fancontrol.service' "${log}" || fail "profile switch did not refresh fancontrol"

: > "${log}"
run_ctl set profile max
grep -qx 'THORCH_PERF_PROFILE=max' "${tmp}/hardware.conf" || fail "max profile not saved"
grep -qx 'THORCH_CPU_UNDERCLOCK=none' "${tmp}/hardware.conf" || fail "max profile did not clear underclock"
grep -qx 'THORCH_CPU_GOVERNOR=performance' "${tmp}/hardware.conf" || fail "max profile did not set performance CPU governor"
grep -qx 'THORCH_GPU_MIN_MHZ=680' "${tmp}/hardware.conf" || fail "max profile did not lock GPU min clock to 680 MHz"

run_ctl set cpu-clocks 1555200 2323200 2956800
grep -qx 'THORCH_CPU_UNDERCLOCK=custom' "${tmp}/hardware.conf" || fail "cpu-clocks did not set custom underclock"
grep -qx 'THORCH_CPU_MAX_POLICY7=2956800' "${tmp}/hardware.conf" || fail "cpu-clocks did not persist policy7 cap"
run_ctl set gpu-clocks 295 615
grep -qx 'THORCH_GPU_MIN_MHZ=295' "${tmp}/hardware.conf" || fail "gpu-clocks did not persist min MHz"
grep -qx 'THORCH_GPU_MAX_MHZ=615' "${tmp}/hardware.conf" || fail "gpu-clocks did not persist max MHz"

profile_json="$(run_ctl status-json)"
python - "${profile_json}" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["perf_profile"] == "custom"
assert d["cpu_underclock"] == "custom"
assert d["cpu_max_policy7"] == 2956800
assert d["gpu_min_mhz"] == 295
assert d["gpu_max_mhz"] == 615
assert 3187200 in d["cpu_available_khz"]["policy7"]
assert 680 in d["gpu_available_mhz"]
assert d["haptics_clicks"] == "1"
assert d["haptics_clicks_enabled"] is True
assert d["haptics_strength"] == "medium"
PY

run_ctl set haptics-clicks off
grep -qx 'THORCH_HAPTICS_CLICKS=0' "${tmp}/hardware.conf" || fail "haptics-clicks off did not persist"
run_ctl set haptics-strength strong
grep -qx 'THORCH_HAPTICS_STRENGTH=strong' "${tmp}/hardware.conf" || fail "haptics-strength strong did not persist"
run_ctl set haptics-state on light
grep -qx 'THORCH_HAPTICS_CLICKS=1' "${tmp}/hardware.conf" || fail "haptics-state on did not persist"
grep -qx 'THORCH_HAPTICS_STRENGTH=light' "${tmp}/hardware.conf" || fail "haptics-state light did not persist"

haptics_status="$(run_ctl status)"
grep -q '^haptics_clicks: 1$' <<< "${haptics_status}" || fail "status did not report haptics_clicks"
grep -q '^haptics_strength: light$' <<< "${haptics_status}" || fail "status did not report haptics_strength"

haptics_json="$(run_ctl status-json)"
python - "${haptics_json}" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["haptics_clicks"] == "1"
assert d["haptics_clicks_enabled"] is True
assert d["haptics_strength"] == "light"
PY

: > "${log}"
run_ctl set rgb-gradient 10 20 30 200 100 50
grep -qx 'THORCH_RGB_MODE=gradient' "${tmp}/hardware.conf" || fail "rgb-gradient did not switch mode"
grep -qx 'THORCH_RGB_STATIC_R=10' "${tmp}/hardware.conf" || fail "rgb-gradient did not persist R1"
grep -qx 'THORCH_RGB_GRADIENT_R2=200' "${tmp}/hardware.conf" || fail "rgb-gradient did not persist R2"
grep -qx 'rgb gradient 10 20 30 200 100 50' "${log}" || fail "rgb-gradient did not call thorch-rgb gradient"

: > "${log}"
run_ctl set rgb-effect rainbow 8
grep -qx 'THORCH_RGB_MODE=effect' "${tmp}/hardware.conf" || fail "rgb-effect did not switch mode"
grep -qx 'THORCH_RGB_EFFECT=rainbow' "${tmp}/hardware.conf" || fail "rgb-effect did not persist effect name"
grep -qx 'THORCH_RGB_EFFECT_SPEED=8' "${tmp}/hardware.conf" || fail "rgb-effect did not persist effect speed"
grep -qx 'rgb effect rainbow 8' "${log}" || fail "rgb-effect did not call thorch-rgb effect"

: > "${log}"
run_ctl set rgb-mode gradient
grep -qx 'rgb gradient 10 20 30 200 100 50' "${log}" || fail "rgb-mode gradient did not apply gradient"

: > "${log}"
run_ctl set rgb-mode effect
grep -qx 'rgb effect rainbow 8' "${log}" || fail "rgb-mode effect did not apply effect"

if run_ctl set rgb-effect invalid >/dev/null 2>&1; then
  fail "invalid rgb-effect unexpectedly succeeded"
fi

if run_ctl set rgb-effect rainbow 0 >/dev/null 2>&1; then
  fail "zero rgb-effect speed unexpectedly succeeded"
fi

if run_ctl set rgb-effect rainbow 11 >/dev/null 2>&1; then
  fail "out-of-range rgb-effect speed unexpectedly succeeded"
fi

if run_ctl set rgb-effect rainbow 09999 >/dev/null 2>&1; then
  fail "leading-zero out-of-range rgb-effect speed unexpectedly succeeded"
fi

if run_ctl set rgb-gradient 0999 0 0 0377 0 0 >/dev/null 2>&1; then
  fail "leading-zero out-of-range rgb-gradient unexpectedly succeeded"
fi

: > "${log}"
run_ctl set rgb-gradient 000 090 255 255 000 008
grep -qx 'THORCH_RGB_STATIC_R=0' "${tmp}/hardware.conf" || fail "rgb-gradient did not canonicalize R1"
grep -qx 'THORCH_RGB_STATIC_G=90' "${tmp}/hardware.conf" || fail "rgb-gradient did not canonicalize G1"
grep -qx 'THORCH_RGB_GRADIENT_B2=8' "${tmp}/hardware.conf" || fail "rgb-gradient did not canonicalize B2"
grep -qx 'rgb gradient 0 90 255 255 0 8' "${log}" || fail "rgb-gradient did not pass canonicalized values"

: > "${log}"
run_ctl set rgb-brightness 128
grep -qx 'THORCH_RGB_MODE=gradient' "${tmp}/hardware.conf" || fail "rgb-brightness did not preserve gradient mode"
grep -qx 'THORCH_RGB_BRIGHTNESS=128' "${tmp}/hardware.conf" || fail "rgb-brightness did not persist 128"

: > "${log}"
run_ctl set rgb-effect wave
grep -qx 'THORCH_RGB_MODE=effect' "${tmp}/hardware.conf" || fail "rgb-effect without speed did not switch mode"
grep -qx 'THORCH_RGB_EFFECT=wave' "${tmp}/hardware.conf" || fail "rgb-effect without speed did not persist effect"
grep -qx 'THORCH_RGB_EFFECT_SPEED=8' "${tmp}/hardware.conf" || fail "rgb-effect without speed did not preserve existing speed"
grep -qx 'rgb effect wave 8' "${log}" || fail "rgb-effect without speed did not apply existing speed"

: > "${log}"
run_ctl set rgb-gradient 10 20 30 200 100 50
run_ctl set rgb-effect rainbow 08
grep -qx 'THORCH_RGB_EFFECT_SPEED=8' "${tmp}/hardware.conf" || fail "rgb-effect did not canonicalize leading-zero speed"

# The long rgb-state form saves every lighting value in one call
: > "${log}"
run_ctl set rgb-state gradient 64 1 2 3 4 5 6 spiral 07
for expected in MODE=gradient BRIGHTNESS=64 STATIC_R=1 STATIC_G=2 STATIC_B=3 \
  GRADIENT_R2=4 GRADIENT_G2=5 GRADIENT_B2=6 EFFECT=spiral EFFECT_SPEED=7; do
  grep -qx "THORCH_RGB_${expected}" "${tmp}/hardware.conf" || fail "long rgb-state did not persist ${expected}"
done
grep -qx 'rgb gradient 1 2 3 4 5 6' "${log}" || fail "long rgb-state did not apply the gradient"

# The short form keeps the saved gradient and effect
run_ctl set rgb-state effect 64 1 2 3
grep -qx 'THORCH_RGB_GRADIENT_R2=4' "${tmp}/hardware.conf" || fail "short rgb-state changed the gradient"
grep -qx 'rgb effect spiral 7' "${log}" || fail "short rgb-state did not keep the saved effect"

cp "${tmp}/hardware.conf" "${tmp}/before-invalid.conf"
for invalid in "256 5 6 spiral 7" "4 5 6 strobe 7" "4 5 6 spiral 11" "4 5 6 spiral" "4 5 6"; do
  read -r -a invalid_args <<< "${invalid}"
  if run_ctl set rgb-state effect 64 1 2 3 "${invalid_args[@]}" >/dev/null 2>&1; then
    fail "invalid rgb-state (${invalid}) unexpectedly succeeded"
  fi
done
cmp -s "${tmp}/before-invalid.conf" "${tmp}/hardware.conf" || fail "invalid rgb-state modified the config"

run_ctl set rgb-gradient 10 20 30 200 100 50
run_ctl set rgb-effect rainbow 8

rgb_status="$(run_ctl status)"
grep -q '^rgb_mode: effect$' <<< "${rgb_status}" || fail "status did not report effect rgb_mode"
grep -q '^rgb_gradient_to: 200 100 50$' <<< "${rgb_status}" || fail "status did not report rgb_gradient_to"
grep -q '^rgb_effect: rainbow$' <<< "${rgb_status}" || fail "status did not report rgb_effect"
grep -q '^rgb_effect_speed: 8$' <<< "${rgb_status}" || fail "status did not report rgb_effect_speed"

rgb_json="$(run_ctl status-json)"
python - "${rgb_json}" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["rgb_mode"] == "effect"
assert d["rgb_enabled"] is True
assert d["rgb_gradient_to"] == [200, 100, 50]
assert d["rgb_gradient_to_hex"] == "#C86432"
assert d["rgb_effect"] == "rainbow"
assert d["rgb_effect_speed"] == 8
assert d["rgb_effect_fps"] == 15
PY

bad_rgb_cfg="${tmp}/bad-rgb.conf"
cat > "${bad_rgb_cfg}" <<'EOF'
THORCH_RGB_MODE=bogus
THORCH_RGB_STATIC_R=0999
THORCH_RGB_GRADIENT_R2=notanint
THORCH_RGB_GRADIENT_G2=0377
THORCH_RGB_EFFECT=bogus
THORCH_RGB_EFFECT_SPEED=09999
THORCH_RGB_EFFECT_FPS=099999
EOF
bad_rgb_err="${tmp}/bad-rgb.stderr"
bad_rgb_json="$(THORCH_HARDWARE_CONFIG="${bad_rgb_cfg}" THORCH_HARDWARE_SCHEDULER=regular "${script}" status-json 2>"${bad_rgb_err}")"
[[ ! -s "${bad_rgb_err}" ]] || fail "malformed leading-zero config emitted stderr: $(cat "${bad_rgb_err}")"
python - "${bad_rgb_json}" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["rgb_mode"] == "battery"
assert d["rgb_static"] == [0, 128, 255]
assert d["rgb_gradient_to"] == [255, 0, 128]
assert d["rgb_gradient_to_hex"] == "#FF0080"
assert d["rgb_effect"] == "breathing"
assert d["rgb_effect_speed"] == 5
assert d["rgb_effect_fps"] == 15
PY

printf 'ok\n'
