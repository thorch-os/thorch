#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
screenctl="${root}/packages/thorch-kde-defaults/payload/usr/bin/thorch-screenctl"
run_bottom="${root}/packages/thorch-kde-defaults/payload/usr/bin/thorch-run-bottom"
second_screen="${root}/packages/thorch-bsp/payload/usr/bin/thorch-second-screen"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

[[ -x "${screenctl}" ]] || fail "thorch-screenctl is not executable"
[[ -x "${run_bottom}" ]] || fail "thorch-run-bottom is not executable"
[[ -x "${second_screen}" ]] || fail "thorch-second-screen is not executable"

install -d "${tmp}/bin" "${tmp}/drm/card0-DP-1" "${tmp}/runtime"
printf 'disconnected\n' > "${tmp}/drm/card0-DP-1/status"

cat > "${tmp}/bin/kscreen-doctor" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "-o" ]]; then
  cat "${THORCH_TEST_KSCREEN_OUTPUT:?}"
  exit 0
fi
printf '%s\n' "$*" >> "${THORCH_TEST_KSCREEN_LOG:?}"
EOF
chmod 755 "${tmp}/bin/kscreen-doctor"

cat > "${tmp}/bin/thorch-second-screen" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "${THORCH_TEST_SECOND_LOG:?}"
EOF
chmod 755 "${tmp}/bin/thorch-second-screen"

cat > "${tmp}/kscreen.txt" <<'EOF'
Output: 1 DSI-2
	enabled
Output: 2 DSI-1
	enabled
EOF

run_ctl() {
  XDG_RUNTIME_DIR="${tmp}/runtime" \
  THORCH_KSCREEN_DOCTOR="${tmp}/bin/kscreen-doctor" \
  THORCH_SECOND_SCREEN_CMD="${tmp}/bin/thorch-second-screen" \
  THORCH_DRM_SYSFS_ROOT="${tmp}/drm" \
  THORCH_TEST_KSCREEN_OUTPUT="${tmp}/kscreen.txt" \
  THORCH_TEST_KSCREEN_LOG="${tmp}/kscreen.log" \
  THORCH_TEST_SECOND_LOG="${tmp}/second.log" \
    "${screenctl}" "$@"
}

status_out="$(run_ctl status)"
grep -qx 'external_connected=no' <<<"${status_out}" || fail "status external_connected mismatch: ${status_out}"
grep -qx 'keyboard_output=DSI-1' <<<"${status_out}" || fail "status keyboard default mismatch: ${status_out}"

# Bottom screen off must disable DSI-1 and run thorch-second-screen off
run_ctl bottom off
grep -qx 'output.2.disable' "${tmp}/kscreen.log" || fail "bottom off did not disable DSI-1"
grep -qx 'off' "${tmp}/second.log" || fail "bottom off did not disable bottom touch"

# Keyboard routing writes vkbd-output state file
run_ctl keyboard top
[[ "$(< "${tmp}/runtime/thorch-vkbd-output")" == "DSI-2" ]] || fail "keyboard top did not set DSI-2"
run_ctl keyboard auto
[[ "$(< "${tmp}/runtime/thorch-vkbd-output")" == "auto" ]] || fail "keyboard auto did not write auto"
run_ctl keyboard bottom
[[ "$(< "${tmp}/runtime/thorch-vkbd-output")" == "DSI-1" ]] || fail "keyboard bottom did not restore DSI-1"

# docked on refuses when no external DP is active
if run_ctl docked on >/dev/null 2>&1; then
  fail "docked on disabled internal panels without an active external display"
fi

# With DP-1 active, docked on makes DP-1 primary and disables DSI-1 + DSI-2
: > "${tmp}/kscreen.log"
: > "${tmp}/second.log"
printf 'connected\n' > "${tmp}/drm/card0-DP-1/status"
cat > "${tmp}/kscreen.txt" <<'EOF'
Output: 1 DSI-2
	enabled
Output: 2 DSI-1
	enabled
Output: 3 DP-1
	enabled
EOF
run_ctl docked on
grep -qx 'output.3.enable output.3.priority.1' "${tmp}/kscreen.log" || fail "docked on did not promote DP-1 to priority 1"
grep -qx 'output.1.disable' "${tmp}/kscreen.log" || fail "docked on did not disable top panel"
grep -qx 'output.2.disable' "${tmp}/kscreen.log" || fail "docked on did not disable bottom panel"
[[ -f "${tmp}/runtime/thorch-docked-state" ]] || fail "docked state marker not created"

# Exercise real thorch-second-screen on fake sysfs/udevadm
ss_run="${tmp}/ss-run"
ss_sys="${tmp}/ss-sys/input0"
install -d "${ss_sys}/event0"
printf 'bottom_touchscreen\n' > "${ss_sys}/name"
cat > "${tmp}/bin/udevadm" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${THORCH_TEST_UDEV_LOG:?}"
EOF
chmod 755 "${tmp}/bin/udevadm"

THORCH_SECOND_SCREEN_RUN_DIR="${ss_run}" \
THORCH_SECOND_SCREEN_INPUT_ROOT="${tmp}/ss-sys" \
THORCH_SECOND_SCREEN_UDEVADM="${tmp}/bin/udevadm" \
THORCH_TEST_UDEV_LOG="${tmp}/udev.log" \
  "${second_screen}" on
[[ -f "${ss_run}/second-screen" ]] || fail "thorch-second-screen on did not create flag"
grep -q "trigger --action=add ${ss_sys}/event0" "${tmp}/udev.log" || fail "thorch-second-screen on did not add bottom touch event node"
THORCH_SECOND_SCREEN_RUN_DIR="${ss_run}" \
THORCH_SECOND_SCREEN_INPUT_ROOT="${tmp}/ss-sys" \
THORCH_SECOND_SCREEN_UDEVADM="${tmp}/bin/udevadm" \
THORCH_TEST_UDEV_LOG="${tmp}/udev.log" \
  "${second_screen}" off
[[ ! -e "${ss_run}/second-screen" ]] || fail "thorch-second-screen off did not clear flag"
grep -q "trigger --action=remove ${ss_sys}/event0" "${tmp}/udev.log" || fail "thorch-second-screen off did not remove bottom touch event node"

# thorch-run-bottom executes command cleanly when no session bus is running
out="$(XDG_RUNTIME_DIR="${tmp}/no-bus" "${run_bottom}" printf 'bottom-ok\n')"
[[ "${out}" == "bottom-ok" ]] || fail "thorch-run-bottom passthrough failed: ${out}"

printf 'ok\n'
