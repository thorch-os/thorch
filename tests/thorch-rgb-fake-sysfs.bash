#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="${root}/packages/thorch-bsp/payload/usr/bin/thorch-rgb"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

run_rgb() {
  THORCH_HARDWARE_CONFIG="${tmp}/hardware.conf" \
  THORCH_RGB_SYSFS_ROOT="${tmp}/sys" \
  THORCH_RGB_SKIP_SYSTEMD=1 \
    "${script}" "$@"
}

make_leds() {
  local side color zone dir

  for side in l r; do
    for color in r g b; do
      for zone in 1 2 3 4; do
        dir="${tmp}/sys/class/leds/${side}:${color}${zone}"
        mkdir -p "${dir}"
        printf '0\n' > "${dir}/brightness"
        printf '255\n' > "${dir}/max_brightness"
      done
    done
  done
}

make_multicolor_leds() {
  local side zone dir

  for side in l r; do
    for zone in 1 2 3 4; do
      dir="${tmp}/sys/class/leds/rgb:${side}${zone}"
      mkdir -p "${dir}"
      printf '0\n' > "${dir}/brightness"
      printf '255\n' > "${dir}/max_brightness"
      printf 'red green blue\n' > "${dir}/multi_index"
      printf '0 0 0\n' > "${dir}/multi_intensity"
      printf 'none\n' > "${dir}/trigger"
    done
  done
}

make_battery() {
  local capacity="$1" status="$2" dir

  dir="${tmp}/sys/class/power_supply/battery"
  mkdir -p "${dir}"
  printf '%s\n' "${capacity}" > "${dir}/capacity"
  printf '%s\n' "${status}" > "${dir}/status"
}

assert_file_value() {
  local path="$1" expected="$2" actual

  actual="$(< "${path}")"
  [[ "${actual}" == "${expected}" ]] || fail "${path} expected ${expected}, got ${actual}"
}

assert_channel() {
  local color="$1" expected="$2" path

  shopt -s nullglob
  for path in "${tmp}/sys/class/leds"/[lr]:"${color}"[0-9]*/brightness; do
    assert_file_value "${path}" "${expected}"
  done
  shopt -u nullglob
}

make_leds
make_battery 60 Discharging
cat > "${tmp}/hardware.conf" <<'EOF'
THORCH_RGB_MODE=battery
THORCH_RGB_BRIGHTNESS=255
THORCH_RGB_STATIC_R=0
THORCH_RGB_STATIC_G=128
THORCH_RGB_STATIC_B=255
THORCH_RGB_POLL_SECONDS=15
EOF

status_output="$(run_rgb status)"
grep -q '^backend: raw-htr3212$' <<< "${status_output}" || fail "status did not detect raw HTR3212 LEDs"

run_rgb set 255 64 0
assert_channel r 255
assert_channel g 64
assert_channel b 0
grep -qx 'THORCH_RGB_MODE=battery' "${tmp}/hardware.conf" || fail "set should not rewrite config"

run_rgb off
assert_channel r 0
assert_channel g 0
assert_channel b 0
grep -qx 'THORCH_RGB_MODE=battery' "${tmp}/hardware.conf" || fail "off should not rewrite config"

run_rgb battery
assert_channel r 0
assert_channel g 153
assert_channel b 0

run_rgb apply 1 2 3
assert_channel r 1
assert_channel g 2
assert_channel b 3

printf '8\n' > "${tmp}/sys/class/power_supply/battery/capacity"
printf 'Discharging\n' > "${tmp}/sys/class/power_supply/battery/status"
run_rgb apply-config
assert_channel r 255
assert_channel g 0
assert_channel b 0

if run_rgb set 300 0 0 >/dev/null 2>&1; then
  fail "invalid RGB value unexpectedly succeeded"
fi

run_rgb gradient 0 90 255 255 0 0
assert_file_value "${tmp}/sys/class/leds/l:r1/brightness" 0
assert_file_value "${tmp}/sys/class/leds/l:g1/brightness" 90
assert_file_value "${tmp}/sys/class/leds/l:b1/brightness" 255
assert_file_value "${tmp}/sys/class/leds/l:r2/brightness" 85
assert_file_value "${tmp}/sys/class/leds/l:g2/brightness" 60
assert_file_value "${tmp}/sys/class/leds/l:b2/brightness" 170
assert_file_value "${tmp}/sys/class/leds/r:r3/brightness" 170
assert_file_value "${tmp}/sys/class/leds/r:g3/brightness" 30
assert_file_value "${tmp}/sys/class/leds/r:b3/brightness" 85
assert_file_value "${tmp}/sys/class/leds/r:r4/brightness" 255
assert_file_value "${tmp}/sys/class/leds/r:g4/brightness" 0
assert_file_value "${tmp}/sys/class/leds/r:b4/brightness" 0

cat > "${tmp}/hardware.conf" <<'EOF'
THORCH_RGB_MODE=gradient
THORCH_RGB_BRIGHTNESS=255
THORCH_RGB_STATIC_R=0
THORCH_RGB_STATIC_G=90
THORCH_RGB_STATIC_B=255
THORCH_RGB_GRADIENT_R2=255
THORCH_RGB_GRADIENT_G2=0
THORCH_RGB_GRADIENT_B2=0
THORCH_RGB_POLL_SECONDS=15
EOF
run_rgb apply-config
assert_file_value "${tmp}/sys/class/leds/l:r4/brightness" 255
assert_file_value "${tmp}/sys/class/leds/l:b1/brightness" 255
run_rgb is-mode gradient

for eff in breathing rainbow wave spiral; do
  cat > "${tmp}/hardware.conf" <<EOF
THORCH_RGB_MODE=effect
THORCH_RGB_BRIGHTNESS=255
THORCH_RGB_STATIC_R=0
THORCH_RGB_STATIC_G=128
THORCH_RGB_STATIC_B=255
THORCH_RGB_GRADIENT_R2=255
THORCH_RGB_GRADIENT_G2=0
THORCH_RGB_GRADIENT_B2=128
THORCH_RGB_EFFECT=${eff}
THORCH_RGB_EFFECT_SPEED=8
THORCH_RGB_EFFECT_FPS=15
EOF
  run_rgb is-mode effect
  run_rgb effect --loop --frames 2
done

if run_rgb effect invalid >/dev/null 2>&1; then
  fail "invalid RGB effect unexpectedly succeeded"
fi

rm -rf "${tmp}/sys/class/leds"
make_multicolor_leds
mc_status="$(run_rgb status)"
grep -q '^backend: multicolor$' <<< "${mc_status}" || fail "status did not detect multicolor LEDs"
run_rgb gradient 0 90 255 255 0 0
assert_file_value "${tmp}/sys/class/leds/rgb:l1/multi_intensity" "0 90 255"
assert_file_value "${tmp}/sys/class/leds/rgb:l2/multi_intensity" "85 60 170"
assert_file_value "${tmp}/sys/class/leds/rgb:r4/multi_intensity" "255 0 0"
assert_file_value "${tmp}/sys/class/leds/rgb:r4/brightness" 255
run_rgb effect rainbow 6
[[ "$(< "${tmp}/sys/class/leds/rgb:l1/multi_intensity")" != "$(< "${tmp}/sys/class/leds/rgb:l4/multi_intensity")" ]] ||
  fail "rainbow effect did not differentiate multicolor zones"
run_rgb effect --loop --frames 2

rm -rf "${tmp}/sys/class/leds"
if run_rgb set 1 2 3 >/dev/null 2>&1; then
  fail "missing LED sysfs unexpectedly succeeded"
fi

printf 'thorch-rgb fake sysfs tests passed\n'
