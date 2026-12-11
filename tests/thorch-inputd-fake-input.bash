#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source="${root}/packages/thorch-bsp/inputd/thorch-inputd.rs"
tmp="$(mktemp -d)"
daemon_pid=""
trap '[[ -z "${daemon_pid}" ]] || kill "${daemon_pid}" 2>/dev/null || true; rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

if ! command -v rustc >/dev/null 2>&1; then
  printf 'SKIP: rustc not available\n'
  exit 0
fi

script="${tmp}/thorch-inputd"
rustc "${source}" --edition=2021 -C opt-level=0 -o "${script}"

mkdir -p "${tmp}/sys/class/input" "${tmp}/dev/input"

cat > "${tmp}/backlight" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s %s %s\n' "$1" "$2" "$3" >> "${THORCH_FAKE_BACKLIGHT_LOG:?}"
EOF
chmod 755 "${tmp}/backlight"

cat > "${tmp}/rgb" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$1" >> "${THORCH_FAKE_RGB_LOG:?}"
EOF
chmod 755 "${tmp}/rgb"

cat > "${tmp}/nmcli" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'nmcli %s\n' "$*" >> "${THORCH_FAKE_WIFI_LOG:?}"
EOF
chmod 755 "${tmp}/nmcli"

cat > "${tmp}/rfkill" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'rfkill %s\n' "$*" >> "${THORCH_FAKE_WIFI_LOG:?}"
EOF
chmod 755 "${tmp}/rfkill"

cat > "${tmp}/volume" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'volume %s\n' "$*" >> "${THORCH_FAKE_VOLUME_LOG:?}"
EOF
chmod 755 "${tmp}/volume"

cat > "${tmp}/windowctl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'windowctl %s\n' "$*" >> "${THORCH_FAKE_WINDOW_LOG:?}"
EOF
chmod 755 "${tmp}/windowctl"

cat > "${tmp}/mousectl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'mousectl %s\n' "$*" >> "${THORCH_FAKE_WINDOW_LOG:?}"
EOF
chmod 755 "${tmp}/mousectl"

cat > "${tmp}/bottomshell" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'bottomshell %s\n' "$*" >> "${THORCH_FAKE_WINDOW_LOG:?}"
EOF
chmod 755 "${tmp}/bottomshell"

PATH="${tmp}:${PATH}" \
THORCH_INPUTD_INPUT_ROOT="${tmp}/sys/class/input" \
THORCH_INPUTD_EVENT_ROOT="${tmp}/dev/input" \
THORCH_INPUTD_BACKLIGHT="${tmp}/backlight" \
THORCH_INPUTD_RGB="${tmp}/rgb" \
THORCH_INPUTD_NMCLI="${tmp}/nmcli" \
THORCH_INPUTD_RFKILL="${tmp}/rfkill" \
THORCH_INPUTD_VOLUME="${tmp}/volume" \
THORCH_INPUTD_WINDOWCTL="${tmp}/windowctl" \
THORCH_INPUTD_MOUSECTL="${tmp}/mousectl" \
THORCH_INPUTD_BOTTOM_SHELL="${tmp}/bottomshell" \
THORCH_INPUTD_MOUSE_ENABLE=0 \
THORCH_INPUTD_BRIGHTNESS_STEP_PERCENT=7 \
THORCH_INPUTD_MOUSE_ENABLE=0 \
THORCH_INPUTD_REPEAT_SECONDS=0 \
THORCH_FAKE_BACKLIGHT_LOG="${tmp}/backlight.log" \
THORCH_FAKE_RGB_LOG="${tmp}/rgb.log" \
THORCH_FAKE_WIFI_LOG="${tmp}/wifi.log" \
THORCH_FAKE_VOLUME_LOG="${tmp}/volume.log" \
THORCH_FAKE_WINDOW_LOG="${tmp}/window.log" \
  "${script}" &
daemon_pid="$!"

mkdir -p "${tmp}/staged-event0/device"
printf 'AYN Odin2 Gamepad\n' > "${tmp}/staged-event0/device/name"
mkfifo "${tmp}/dev/input/event0"
mv "${tmp}/staged-event0" "${tmp}/sys/class/input/event0"

EVENT_FIFO="${tmp}/dev/input/event0" python3 - <<'PY'
import os
import struct

EV_KEY = 1
KEY_VOLUMEUP = 115
KEY_VOLUMEDOWN = 114
BTN_START = 315
BTN_MODE = 316
BTN_SELECT = 314
BTN_SOUTH = 304
BTN_EAST = 305
BTN_NORTH = 307
BTN_WEST = 308
BTN_THUMBR = 318
BTN_DPAD_UP = 544
BTN_DPAD_DOWN = 545
BTN_DPAD_LEFT = 546
BTN_DPAD_RIGHT = 547

events = [
    (EV_KEY, BTN_MODE, 1),
    (EV_KEY, KEY_VOLUMEUP, 1),
    (EV_KEY, KEY_VOLUMEDOWN, 1),
    (EV_KEY, BTN_START, 1),
    (EV_KEY, KEY_VOLUMEUP, 1),
    (EV_KEY, KEY_VOLUMEDOWN, 1),
    (EV_KEY, BTN_MODE, 0),
    (EV_KEY, KEY_VOLUMEUP, 1),
    (EV_KEY, KEY_VOLUMEDOWN, 1),
    (EV_KEY, BTN_START, 0),
    (EV_KEY, KEY_VOLUMEUP, 1),
    (EV_KEY, BTN_MODE, 1),
    (EV_KEY, BTN_DPAD_UP, 1),
    (EV_KEY, BTN_DPAD_DOWN, 1),
    (EV_KEY, BTN_DPAD_RIGHT, 1),
    (EV_KEY, BTN_DPAD_LEFT, 1),
    (EV_KEY, BTN_SOUTH, 1),
    (EV_KEY, BTN_SOUTH, 0),
    (EV_KEY, BTN_THUMBR, 1),
    (EV_KEY, BTN_MODE, 0),
    (EV_KEY, BTN_SELECT, 1),
    (EV_KEY, BTN_DPAD_UP, 1),
    (EV_KEY, BTN_DPAD_LEFT, 1),
    (EV_KEY, BTN_DPAD_RIGHT, 1),
    (EV_KEY, BTN_WEST, 1),
    (EV_KEY, BTN_NORTH, 1),
    (EV_KEY, BTN_SOUTH, 1),
    (EV_KEY, BTN_EAST, 1),
    (EV_KEY, BTN_SELECT, 0),
]

with open(os.environ["EVENT_FIFO"], "wb", buffering=0) as f:
    for etype, code, value in events:
        f.write(struct.pack("llHHi", 0, 0, etype, code, value))
PY

for _ in {1..50}; do
  if [[ -r "${tmp}/backlight.log" ]] && [[ "$(wc -l < "${tmp}/backlight.log")" -ge 4 ]] &&
    [[ -r "${tmp}/rgb.log" ]] && [[ "$(wc -l < "${tmp}/rgb.log")" -ge 2 ]] &&
    [[ -r "${tmp}/wifi.log" ]] && [[ "$(wc -l < "${tmp}/wifi.log")" -ge 4 ]] &&
    [[ -r "${tmp}/volume.log" ]] && [[ "$(wc -l < "${tmp}/volume.log")" -ge 5 ]] &&
    [[ -r "${tmp}/window.log" ]] && [[ "$(wc -l < "${tmp}/window.log")" -ge 8 ]]; then
    break
  fi
  sleep 0.1
done

actual="$(cat "${tmp}/backlight.log" 2>/dev/null || true)"
expected=$'up all 7\ndown all 7\nup all 7\ndown all 7'
[[ "${actual}" == "${expected}" ]] || fail "unexpected backlight calls: ${actual}"

actual="$(cat "${tmp}/rgb.log" 2>/dev/null || true)"
expected=$'battery\noff'
[[ "${actual}" == "${expected}" ]] || fail "unexpected rgb calls: ${actual}"

actual="$(cat "${tmp}/wifi.log" 2>/dev/null || true)"
expected=$'rfkill unblock wifi\nnmcli radio wifi on\nnmcli radio wifi off\nrfkill block wifi'
[[ "${actual}" == "${expected}" ]] || fail "unexpected wifi calls: ${actual}"

actual="$(cat "${tmp}/volume.log" 2>/dev/null || true)"
expected=$'volume set-sink-mute @DEFAULT_SINK@ false\nvolume set-sink-volume @DEFAULT_SINK@ +5%\nvolume set-sink-mute @DEFAULT_SINK@ false\nvolume set-sink-volume @DEFAULT_SINK@ +5%\nvolume set-sink-volume @DEFAULT_SINK@ -5%'
[[ "${actual}" == "${expected}" ]] || fail "unexpected volume calls: ${actual}"

window_actual="$(cat "${tmp}/window.log" 2>/dev/null || true)"
for wanted in \
  "mousectl toggle" \
  "windowctl move-active-top" \
  "windowctl snap-left" \
  "windowctl snap-right" \
  "windowctl swap-screens" \
  "windowctl toggle-maximize" \
  "bottomshell toggle" \
  "bottomshell toggle-keyboard"; do
  grep -Fqx "${wanted}" <<< "${window_actual}" || fail "missing expected chord call '${wanted}': ${window_actual}"
done
toggle_count="$(grep -Fxc 'bottomshell toggle' <<< "${window_actual}")"
[[ "${toggle_count}" -eq 1 ]] ||
  fail "expected BTN_MODE+BTN_SOUTH not to toggle bottom shell (wanted 1 toggle from BTN_SELECT+BTN_SOUTH, got ${toggle_count}): ${window_actual}"

# Bare KEY_VOLUMEUP on InputPlumber Keyboard must NOT invoke pactl (Plasma handles ungrabbed volume),
# while multi-word comma-separated THORCH_INPUTD_DEVICE_NAMES must still load.
kill "${daemon_pid}" 2>/dev/null || true
wait "${daemon_pid}" 2>/dev/null || true
daemon_pid=""

rm -rf "${tmp}/sys/class/input/event0" "${tmp}/dev/input/event0"
: > "${tmp}/volume.log"
: > "${tmp}/backlight.log"
: > "${tmp}/window.log"

THORCH_INPUTD_DEVICE_NAMES="pmic_resin, AYN Odin2 Gamepad, InputPlumber Keyboard" \
PATH="${tmp}:${PATH}" \
THORCH_INPUTD_INPUT_ROOT="${tmp}/sys/class/input" \
THORCH_INPUTD_EVENT_ROOT="${tmp}/dev/input" \
THORCH_INPUTD_BACKLIGHT="${tmp}/backlight" \
THORCH_INPUTD_RGB="${tmp}/rgb" \
THORCH_INPUTD_NMCLI="${tmp}/nmcli" \
THORCH_INPUTD_RFKILL="${tmp}/rfkill" \
THORCH_INPUTD_VOLUME="${tmp}/volume" \
THORCH_INPUTD_BOTTOM_SHELL="${tmp}/bottomshell" \
THORCH_INPUTD_BRIGHTNESS_STEP_PERCENT=7 \
THORCH_INPUTD_MOUSE_ENABLE=0 \
THORCH_INPUTD_REPEAT_SECONDS=0 \
THORCH_FAKE_BACKLIGHT_LOG="${tmp}/backlight.log" \
THORCH_FAKE_RGB_LOG="${tmp}/rgb.log" \
THORCH_FAKE_WIFI_LOG="${tmp}/wifi.log" \
THORCH_FAKE_VOLUME_LOG="${tmp}/volume.log" \
THORCH_FAKE_WINDOW_LOG="${tmp}/window.log" \
  "${script}" &
daemon_pid="$!"

mkdir -p "${tmp}/staged-event1/device" "${tmp}/dev/inputplumber/sources"
printf 'InputPlumber Keyboard\n' > "${tmp}/staged-event1/device/name"
mkfifo "${tmp}/dev/input/event1"
mv "${tmp}/staged-event1" "${tmp}/sys/class/input/event1"

mkdir -p "${tmp}/staged-event2/device"
printf 'AYN Odin2 Gamepad\n' > "${tmp}/staged-event2/device/name"
mkfifo "${tmp}/dev/inputplumber/sources/event2"
mv "${tmp}/staged-event2" "${tmp}/sys/class/input/event2"

EVENT_KB="${tmp}/dev/input/event1" EVENT_GP="${tmp}/dev/inputplumber/sources/event2" python3 - <<'PY'
import os
import struct
import time

EV_KEY = 1
KEY_VOLUMEUP = 115
KEY_F24 = 194
BTN_MODE = 316

# Open event1 before event2 to match input_devices() lexical scan order on FIFOs,
# and pace cross-FIFO writes so poll() observes causal press/release ordering
# rather than racing buffered EOF across two independent pipes.
with open(os.environ["EVENT_KB"], "wb", buffering=0) as kb, open(os.environ["EVENT_GP"], "wb", buffering=0) as gp:
    kb.write(struct.pack("llHHi", 0, 0, EV_KEY, KEY_VOLUMEUP, 1))
    kb.write(struct.pack("llHHi", 0, 0, EV_KEY, KEY_VOLUMEUP, 0))
    time.sleep(0.05)
    kb.write(struct.pack("llHHi", 0, 0, EV_KEY, KEY_F24, 1))
    kb.write(struct.pack("llHHi", 0, 0, EV_KEY, KEY_F24, 0))
    time.sleep(0.05)
    gp.write(struct.pack("llHHi", 0, 0, EV_KEY, BTN_MODE, 1))
    time.sleep(0.05)
    kb.write(struct.pack("llHHi", 0, 0, EV_KEY, KEY_VOLUMEUP, 1))
    kb.write(struct.pack("llHHi", 0, 0, EV_KEY, KEY_VOLUMEUP, 0))
    time.sleep(0.05)
    gp.write(struct.pack("llHHi", 0, 0, EV_KEY, BTN_MODE, 0))
PY

for _ in {1..50}; do
  if [[ -r "${tmp}/backlight.log" ]] && [[ "$(wc -l < "${tmp}/backlight.log")" -ge 1 ]] &&
    [[ -r "${tmp}/window.log" ]] && [[ "$(wc -l < "${tmp}/window.log")" -ge 1 ]]; then
    break
  fi
  sleep 0.1
done

[[ ! -s "${tmp}/volume.log" ]] ||
  fail "InputPlumber Keyboard unexpectedly called pactl on bare KEY_VOLUMEUP: $(cat "${tmp}/volume.log")"
[[ "$(cat "${tmp}/backlight.log" 2>/dev/null || true)" == "up all 7" ]] ||
  fail "hidden gamepad + InputPlumber Keyboard combo failed: $(cat "${tmp}/backlight.log" 2>/dev/null || true)"
[[ "$(cat "${tmp}/window.log" 2>/dev/null || true)" == "bottomshell toggle" ]] ||
  fail "KEY_F24 on InputPlumber Keyboard did not toggle bottom shell: $(cat "${tmp}/window.log" 2>/dev/null || true)"

# Verify InputPlumber keeps BTN_BACK on Steam QuickAccess and decouples AYN KEY_F24
# using Python stdlib only so this test also runs inside minimal builder images.
python3 - "${root}" <<'PY'
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
ip_root = root / "packages/thorch-inputplumber/payload/usr/share/inputplumber"

cap_text = (ip_root / "capability_maps/thor-gamepad.yaml").read_text(encoding="utf-8")
blocks = re.split(r"(?m)^\s*-\s+name:\s+", cap_text)[1:]
by_code = {}
for block in blocks:
    m_code = re.search(r"event_code:\s*([A-Z0-9_]+)", block)
    m_target = re.search(r"(?m)^\s*target_event:\s*\n\s*([^\n#]+)", block)
    if m_code and m_target:
        by_code[m_code.group(1)] = " ".join(m_target.group(1).split())

assert by_code.get("BTN_BACK") == "gamepad: {button: QuickAccess}", (
    f"BTN_BACK mapping wrong: {by_code.get('BTN_BACK')!r}"
)
assert by_code.get("KEY_F24") == "keyboard: KeyF24", (
    f"KEY_F24 mapping wrong: {by_code.get('KEY_F24')!r}"
)

for profile_name in ("thorch-gamepad.yaml", "thorch-desktop-mouse.yaml"):
    prof_text = (ip_root / "profiles" / profile_name).read_text(encoding="utf-8")
    assert not re.search(r"(?m)^[^#]*\bkeyboard:\s*KeyF24\b", prof_text), (
        f"{profile_name} still remaps to keyboard: KeyF24"
    )
PY

printf 'ok\n'
