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
  local index_order="${1:-red green blue}"
  local initial_intensity="${2:-0 0 0}"
  local side zone dir

  for side in l r; do
    for zone in 1 2 3 4; do
      dir="${tmp}/sys/class/leds/rgb:${side}${zone}"
      mkdir -p "${dir}"
      printf '0\n' > "${dir}/brightness"
      printf '255\n' > "${dir}/max_brightness"
      printf '%s\n' "${index_order}" > "${dir}/multi_index"
      printf '%s\n' "${initial_intensity}" > "${dir}/multi_intensity"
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

if run_rgb set 0999 0 0 >/dev/null 2>&1; then
  fail "leading-zero out-of-range set unexpectedly succeeded"
fi

if run_rgb gradient 0999 0 0 0377 0 0 >/dev/null 2>&1; then
  fail "leading-zero out-of-range gradient unexpectedly succeeded"
fi

if run_rgb effect rainbow 09999 >/dev/null 2>&1; then
  fail "leading-zero out-of-range effect speed unexpectedly succeeded"
fi

run_rgb gradient 000 090 255 255 000 000
assert_file_value "${tmp}/sys/class/leds/l:g1/brightness" 90
assert_file_value "${tmp}/sys/class/leds/r:r4/brightness" 255

# Malformed config must fall back cleanly and never lock out off/poweroff/status.
cat > "${tmp}/hardware.conf" <<'EOF'
THORCH_RGB_MODE=bogus
THORCH_RGB_BRIGHTNESS=0999
THORCH_RGB_EFFECT=bogus
THORCH_RGB_EFFECT_SPEED=09999
THORCH_RGB_EFFECT_FPS=60
EOF
bad_status="$(run_rgb status 2>/dev/null)"
grep -q '^mode: battery$' <<< "${bad_status}" || fail "malformed config did not fall back mode to battery"
grep -q '^effect_fps: 15$' <<< "${bad_status}" || fail "malformed config did not fall back effect_fps to 15"
run_rgb off 2>/dev/null
assert_channel r 0
run_rgb poweroff 2>/dev/null
assert_channel r 0

# Half-brightness raw scaling check.
cat > "${tmp}/hardware.conf" <<'EOF'
THORCH_RGB_MODE=effect
THORCH_RGB_BRIGHTNESS=128
THORCH_RGB_STATIC_R=255
THORCH_RGB_STATIC_G=0
THORCH_RGB_STATIC_B=0
THORCH_RGB_GRADIENT_R2=255
THORCH_RGB_GRADIENT_G2=0
THORCH_RGB_GRADIENT_B2=0
THORCH_RGB_EFFECT=wave
THORCH_RGB_EFFECT_SPEED=5
THORCH_RGB_EFFECT_FPS=15
EOF
run_rgb effect --loop --frames 2
[[ "$(< "${tmp}/sys/class/leds/l:r1/brightness")" != "$(< "${tmp}/sys/class/leds/l:r3/brightness")" ]] ||
  fail "wave effect with equal colors did not modulate brightness across zones"

# Fake systemctl ordering test: validate before stopping; stop effect service before apply;
# only restart effect service when args match configured mode/effect/speed.
fake_systemctl="${tmp}/fake-systemctl"
sys_log="${tmp}/systemctl.log"
cat > "${fake_systemctl}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'systemctl %s\n' "$*" >> "${THORCH_TEST_SYSTEMCTL_LOG:?}"
EOF
chmod 755 "${fake_systemctl}"

run_rgb_sys() {
  THORCH_HARDWARE_CONFIG="${tmp}/hardware.conf" \
  THORCH_RGB_SYSFS_ROOT="${tmp}/sys" \
  THORCH_RGB_SKIP_SYSTEMD=0 \
  THORCH_RGB_SYSTEMCTL="${fake_systemctl}" \
  THORCH_TEST_SYSTEMCTL_LOG="${sys_log}" \
    "${script}" "$@"
}

: > "${sys_log}"
if run_rgb_sys gradient 999 0 0 0 0 0 >/dev/null 2>&1; then
  fail "invalid gradient unexpectedly succeeded"
fi
if run_rgb_sys effect invalid >/dev/null 2>&1; then
  fail "invalid effect unexpectedly succeeded"
fi
[[ ! -s "${sys_log}" ]] || fail "invalid args stopped services before validation: $(cat "${sys_log}")"

: > "${sys_log}"
run_rgb_sys effect wave 5
grep -qx 'systemctl stop thorch-rgb-battery.service thorch-rgb-effect.service' "${sys_log}" ||
  fail "effect did not stop both battery and effect services before applying"
grep -qx 'systemctl reset-failed thorch-rgb-effect.service' "${sys_log}" ||
  fail "configured effect did not reset failed state before restart"
grep -qx 'systemctl restart thorch-rgb-effect.service' "${sys_log}" ||
  fail "configured effect did not restart thorch-rgb-effect.service"

: > "${sys_log}"
run_rgb_sys effect rainbow 9
grep -qx 'systemctl stop thorch-rgb-battery.service thorch-rgb-effect.service' "${sys_log}" ||
  fail "override effect did not stop running services"
if grep -q 'restart thorch-rgb-effect.service' "${sys_log}"; then
  fail "non-configured CLI effect override should not restart service with stale config"
fi

# Multicolor backend with default red green blue ordering.
rm -rf "${tmp}/sys/class/leds"
make_multicolor_leds
mc_status="$(run_rgb status)"
grep -q '^backend: multicolor$' <<< "${mc_status}" || fail "status did not detect multicolor LEDs"
cat > "${tmp}/hardware.conf" <<'EOF'
THORCH_RGB_MODE=effect
THORCH_RGB_BRIGHTNESS=255
THORCH_RGB_STATIC_R=0
THORCH_RGB_STATIC_G=128
THORCH_RGB_STATIC_B=255
THORCH_RGB_GRADIENT_R2=255
THORCH_RGB_GRADIENT_G2=0
THORCH_RGB_GRADIENT_B2=128
THORCH_RGB_EFFECT=rainbow
THORCH_RGB_EFFECT_SPEED=6
THORCH_RGB_EFFECT_FPS=15
EOF
run_rgb gradient 0 90 255 255 0 0
assert_file_value "${tmp}/sys/class/leds/rgb:l1/multi_intensity" "0 90 255"
assert_file_value "${tmp}/sys/class/leds/rgb:l2/multi_intensity" "85 60 170"
assert_file_value "${tmp}/sys/class/leds/rgb:r4/multi_intensity" "255 0 0"
assert_file_value "${tmp}/sys/class/leds/rgb:r4/brightness" 255
run_rgb effect rainbow 6
[[ "$(< "${tmp}/sys/class/leds/rgb:l1/multi_intensity")" != "$(< "${tmp}/sys/class/leds/rgb:l4/multi_intensity")" ]] ||
  fail "rainbow effect did not differentiate multicolor zones"
run_rgb effect --loop --frames 2

# Real AYN Thor DTS multicolor ordering (blue green red) and initial 255 255 255 probe state.
rm -rf "${tmp}/sys/class/leds"
make_multicolor_leds "blue green red" "255 255 255"
run_rgb gradient 0 90 255 255 0 0
assert_file_value "${tmp}/sys/class/leds/rgb:l1/multi_intensity" "255 90 0"
assert_file_value "${tmp}/sys/class/leds/rgb:r4/multi_intensity" "0 0 255"
printf '0\n' > "${tmp}/sys/class/leds/rgb:l1/brightness"
printf '255 255 255\n' > "${tmp}/sys/class/leds/rgb:l1/multi_intensity"
run_rgb effect breathing 5
[[ "$(< "${tmp}/sys/class/leds/rgb:l1/multi_intensity")" != "255 255 255" ]] ||
  fail "multicolor effect left initial white multi_intensity"
assert_file_value "${tmp}/sys/class/leds/rgb:l1/brightness" 255

# Brightness=0 effect loop turns LEDs dark and exits cleanly on SIGTERM with no orphan.
cat > "${tmp}/hardware.conf" <<'EOF'
THORCH_RGB_MODE=effect
THORCH_RGB_BRIGHTNESS=0
THORCH_RGB_STATIC_R=0
THORCH_RGB_STATIC_G=128
THORCH_RGB_STATIC_B=255
THORCH_RGB_EFFECT=rainbow
THORCH_RGB_EFFECT_SPEED=5
THORCH_RGB_EFFECT_FPS=1
EOF
run_rgb effect --loop --frames 2
assert_file_value "${tmp}/sys/class/leds/rgb:l1/brightness" 0
assert_file_value "${tmp}/sys/class/leds/rgb:l1/multi_intensity" "0 0 0"

# Clean SIGTERM exit at fps=1 (must exec python3 and exit promptly without waiting 1s).
cat > "${tmp}/hardware.conf" <<'EOF'
THORCH_RGB_MODE=effect
THORCH_RGB_BRIGHTNESS=255
THORCH_RGB_STATIC_R=0
THORCH_RGB_STATIC_G=128
THORCH_RGB_STATIC_B=255
THORCH_RGB_EFFECT=rainbow
THORCH_RGB_EFFECT_SPEED=5
THORCH_RGB_EFFECT_FPS=1
EOF
THORCH_HARDWARE_CONFIG="${tmp}/hardware.conf" \
THORCH_RGB_SYSFS_ROOT="${tmp}/sys" \
THORCH_RGB_SKIP_SYSTEMD=1 \
  "${script}" effect --loop &
loop_pid=$!
sleep 0.2
kill -TERM "${loop_pid}"
wait "${loop_pid}" || fail "effect --loop did not exit 0 on SIGTERM"

# Read-only LED sysfs must fail cleanly (no silent success or Python traceback).
if [[ "${EUID}" -ne 0 ]]; then
  chmod 0444 "${tmp}/sys/class/leds/rgb:l1/multi_intensity" "${tmp}/sys/class/leds/rgb:l1/brightness"
  if run_rgb gradient 0 90 255 255 0 0 >/dev/null 2>&1; then
    fail "gradient silently succeeded on read-only sysfs"
  fi
  ro_err="${tmp}/ro-effect.stderr"
  if run_rgb effect rainbow 6 2>"${ro_err}"; then
    fail "effect succeeded on read-only sysfs"
  fi
  if grep -q 'Traceback' "${ro_err}"; then
    fail "effect printed Python traceback on read-only sysfs"
  fi
  chmod 0644 "${tmp}/sys/class/leds/rgb:l1/multi_intensity" "${tmp}/sys/class/leds/rgb:l1/brightness"
fi

# The kernel LED core does not store a brightness written while the previous
# intensity write is still queued. Effects must still reach the configured level.
rm -rf "${tmp}/sys/class/leds"
make_multicolor_leds
mkdir -p "${tmp}/pystub"
cat > "${tmp}/pystub/sitecustomize.py" <<'EOF'
import os
import time

real_pwrite = os.pwrite
queued = {}


def pwrite(fd, data, offset):
    led, name = os.path.split(os.readlink(f"/proc/self/fd/{fd}"))
    if name == "multi_intensity":
        queued[led] = time.monotonic()
    elif name == "brightness" and time.monotonic() - queued.get(led, 0) < 0.02:
        real_pwrite(fd, b"255\n", offset)
        return len(data)
    return real_pwrite(fd, data, offset)


os.pwrite = pwrite
EOF
for effect in breathing rainbow wave spiral; do
  printf 'THORCH_RGB_MODE=effect\nTHORCH_RGB_BRIGHTNESS=64\nTHORCH_RGB_EFFECT=%s\n' "${effect}" > "${tmp}/hardware.conf"
  for led in "${tmp}"/sys/class/leds/rgb:*; do
    printf '255\n' > "${led}/brightness"
  done
  PYTHONPATH="${tmp}/pystub" run_rgb effect --loop --frames 4
  for led in "${tmp}"/sys/class/leds/rgb:*; do
    assert_file_value "${led}/brightness" 64
  done
done

rm -rf "${tmp}/sys/class/leds"
if run_rgb set 1 2 3 >/dev/null 2>&1; then
  fail "missing LED sysfs unexpectedly succeeded"
fi

printf 'thorch-rgb fake sysfs tests passed\n'
