#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pkg="${root}/packages/thorch-gamepadcalibration"
cli="${pkg}/payload/usr/bin/thorch-gamepad-calibration"
restore="${pkg}/payload/usr/bin/thorch-gamepad-calibration-restore"
tester="${pkg}/payload/usr/bin/thorch-start-gamepad-tester"
unit="${pkg}/payload/usr/lib/systemd/system/thorch-gamepad-calibration.service"
preset="${pkg}/payload/usr/lib/systemd/system-preset/80-thorch-gamepadcalibration.preset"
desktop="${pkg}/payload/usr/share/applications/thorch-gamepad-tester.desktop"
html="${pkg}/payload/usr/share/thorch/gamepad-tester/index.html"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

for bin in "${cli}" "${restore}" "${tester}"; do
  [[ -x "${bin}" ]] || fail "missing executable: ${bin}"
done

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

bash -n "${restore}"
bash -n "${tester}"
PYTHONPYCACHEPREFIX="${tmp}/pycache" python3 -m py_compile "${cli}"

desktop-file-validate "${desktop}" || fail "invalid desktop file: ${desktop}"
[[ -s "${html}" ]] || fail "missing offline gamepad tester HTML"
grep -qx 'enable thorch-gamepad-calibration.service' "${preset}" ||
  fail "gamepad calibration preset does not enable service"
grep -qx 'Before=inputplumber.service' "${unit}" ||
  fail "calibration restore unit is not ordered before inputplumber.service"
grep -qx 'Before=thorch-inputd.service' "${unit}" ||
  fail "calibration restore unit is not ordered before thorch-inputd.service"

status_json="$(python3 "${cli}" status --json)"
python3 - "${status_json}" <<'PY'
import json
import sys

data = json.loads(sys.argv[1])
for key in ("available", "driver", "saved", "defaults_recorded", "running", "stale_intercept"):
    assert key in data, f"missing key: {key}"
PY

rc=0
python3 "${cli}" --bogus-flag >/dev/null 2>&1 || rc=$?
[[ "${rc}" -eq 2 ]] || fail "unexpected usage exit code: ${rc}"

printf 'ok\n'
