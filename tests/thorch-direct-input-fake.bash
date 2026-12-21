#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="${root}/packages/thorch-bsp/payload/usr/bin/thorch-direct-input"
mousectl="${root}/packages/thorch-bsp/payload/usr/bin/thorch-mousectl"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

# Fake systemctl and udevadm log each call, and systemctl keeps enabled/masked/active state as files.
cat > "${tmp}/systemctl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
state="${FAKE_SYSTEMD_STATE:?}"
printf 'systemctl %s\n' "$*" >> "${state}/calls"
cmd="$1"
shift
[[ "${1:-}" == "--now" ]] && { now=1; shift; } || now=0
case "${cmd}" in
  disable) rm -f "${state}/enabled-$1"; [[ "${now}" -eq 0 ]] || rm -f "${state}/active-$1" ;;
  enable)
    [[ ! -e "${state}/masked-$1" ]] || { echo "unit $1 is masked" >&2; exit 1; }
    [[ ! -e "${THORCH_DIRECT_INPUT_STATE}" ]] || printf 'enabled while direct mode was saved\n' >> "${state}/calls"
    touch "${state}/enabled-$1"; [[ "${now}" -eq 0 ]] || touch "${state}/active-$1" ;;
  mask) touch "${state}/masked-$1" ;;
  unmask) rm -f "${state}/masked-$1" ;;
  restart) touch "${state}/active-$1" ;;
  daemon-reload) ;;
  *) echo "unexpected fake systemctl command: ${cmd}" >&2; exit 2 ;;
esac
EOF
cat > "${tmp}/udevadm" <<'EOF'
#!/usr/bin/env bash
printf 'udevadm %s\n' "$*" >> "${FAKE_SYSTEMD_STATE:?}/calls"
EOF
chmod 755 "${tmp}/systemctl" "${tmp}/udevadm"

params="${tmp}/sys/module/rsinput/parameters"
rules="${tmp}/run/udev/rules.d"
state_dir="${tmp}/systemd"
hidden="${tmp}/dev/inputplumber/sources"
mkdir -p "${params}" "${rules}" "${state_dir}" "${hidden}" "${tmp}/dev/input"
touch "${hidden}/event9" "${hidden}/js0"
printf 'N\n' > "${params}/xbox_face_codes"
printf 'N\n' > "${params}/qam_chord"
touch "${state_dir}/enabled-inputplumber.service" "${state_dir}/active-inputplumber.service"
touch "${rules}/73-inputplumber-hide-event9.rules" "${rules}/50-other.rules"

export FAKE_SYSTEMD_STATE="${state_dir}"
export THORCH_DIRECT_INPUT_STATE="${tmp}/var/lib/thorch/direct-input"
export THORCH_DIRECT_INPUT_PARAMS="${params}"
export THORCH_DIRECT_INPUT_DROPIN="${tmp}/etc/systemd/system/thorch-inputd.service.d/50-direct-input.conf"
export THORCH_DIRECT_INPUT_UDEV_RULES="${rules}"
export THORCH_DIRECT_INPUT_SYSTEMCTL="${tmp}/systemctl"
export THORCH_DIRECT_INPUT_UDEVADM="${tmp}/udevadm"
export THORCH_DIRECT_INPUT_HIDDEN="${hidden}"
export THORCH_DIRECT_INPUT_DEV="${tmp}/dev/input"

[[ "$("${script}" status)" == "off" ]] || fail "direct mode must start off"

[[ "$("${script}" on)" == "on" ]] || fail "on must report on"
[[ "$(< "${params}/xbox_face_codes")" == "1" ]] || fail "on must set xbox_face_codes"
[[ "$(< "${params}/qam_chord")" == "1" ]] || fail "on must set qam_chord"
[[ -e "${state_dir}/masked-inputplumber.service" ]] || fail "on must mask InputPlumber"
[[ ! -e "${state_dir}/active-inputplumber.service" ]] || fail "on must stop InputPlumber"
[[ ! -e "${state_dir}/enabled-inputplumber.service" ]] || fail "on must disable InputPlumber"
[[ ! -e "${rules}/73-inputplumber-hide-event9.rules" ]] || fail "on must drop InputPlumber's hide rules"
[[ -e "${rules}/50-other.rules" ]] || fail "on must keep other udev rules"
[[ -e "${tmp}/dev/input/event9" && -e "${tmp}/dev/input/js0" && ! -e "${hidden}/event9" ]] ||
  fail "on must move nodes a crashed InputPlumber left hidden back to /dev/input"
grep -qx 'Environment=THORCH_INPUTD_MOUSE_ENABLE=1' "${THORCH_DIRECT_INPUT_DROPIN}" ||
  fail "on must give thorch-inputd the Desktop Mouse"
grep -qx 'udevadm trigger --subsystem-match=input --action=add' "${state_dir}/calls" ||
  fail "on must bring the hidden input nodes back"
grep -qx 'systemctl restart thorch-inputd.service' "${state_dir}/calls" || fail "on must restart thorch-inputd"

# Boot: the options are back to off until the service applies the saved choice.
printf 'N\n' > "${params}/xbox_face_codes"
printf 'N\n' > "${params}/qam_chord"
"${script}" apply
[[ "$(< "${params}/xbox_face_codes")" == "1" && "$(< "${params}/qam_chord")" == "1" ]] ||
  fail "apply must restore the options while direct mode is on"

# Desktop Mouse toggles write only the state file while InputPlumber is masked.
THORCH_MOUSE_STATE_FILE="${tmp}/run/thorch/controller-mouse.state" THORCH_MOUSECTL_NO_OSD=1 PATH="${tmp}:${PATH}" \
  "${mousectl}" off >/dev/null || fail "thorch-mousectl must work in direct mode"
[[ "$(< "${tmp}/run/thorch/controller-mouse.state")" == "off" ]] || fail "thorch-mousectl must save the state"

: > "${state_dir}/calls"
[[ "$("${script}" off)" == "off" ]] || fail "off must report off"
[[ "$(< "${params}/xbox_face_codes")" == "0" && "$(< "${params}/qam_chord")" == "0" ]] ||
  fail "off must clear the options"
[[ ! -e "${state_dir}/masked-inputplumber.service" ]] || fail "off must unmask InputPlumber"
[[ -e "${state_dir}/enabled-inputplumber.service" && -e "${state_dir}/active-inputplumber.service" ]] ||
  fail "off must enable and start InputPlumber"
[[ ! -e "${THORCH_DIRECT_INPUT_DROPIN}" ]] || fail "off must remove the thorch-inputd drop-in"
! grep -q 'enabled while direct mode was saved' "${state_dir}/calls" ||
  fail "off must remove the saved state before InputPlumber starts (its thorch-mousectl apply)"

# apply with direct mode off leaves the options alone.
"${script}" apply
[[ "$(< "${params}/xbox_face_codes")" == "0" ]] || fail "apply must not touch the options while off"

# A kernel without the options fails loudly and leaves InputPlumber running.
rm "${params}/qam_chord"
if "${script}" on 2>"${tmp}/err"; then
  fail "on must fail without rsinput patch 1312"
fi
grep -q 'lacks rsinput patch 1312' "${tmp}/err" || fail "the error must name the missing kernel patch"
[[ -e "${state_dir}/active-inputplumber.service" ]] || fail "a failed switch must leave InputPlumber running"
[[ "$("${script}" status)" == "off" ]] || fail "a failed switch must not save direct mode"

# A kernel without the options (Image.bak) still gets InputPlumber back.
printf 'N\n' > "${params}/qam_chord"
"${script}" on >/dev/null
rm "${params}/qam_chord"
[[ "$("${script}" off)" == "off" ]] || fail "off must work on a kernel without the options"
[[ -e "${state_dir}/active-inputplumber.service" ]] || fail "off must start InputPlumber on a kernel without the options"

# Without root the error says so instead of blaming the kernel.
if [[ "${EUID}" -ne 0 ]]; then
  printf 'N\n' > "${params}/qam_chord"
  chmod 444 "${params}/xbox_face_codes"
  if "${script}" on 2>"${tmp}/err"; then
    fail "on must fail when the options are not writable"
  fi
  grep -q 'run it as root' "${tmp}/err" || fail "the error must ask for root"
fi

printf 'thorch-direct-input fake test passed\n'
