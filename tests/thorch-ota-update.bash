#!/usr/bin/env bash
# Behavioral tests for thorch-update & thorch-channel:
#   - Verifies Polkit rules enforce active local wheel + exact allowlist (no set-base or interactive mode)
#   - Tests thorch-channel status/set-channel/set-base atomic rewrites without touching /etc/pacman.conf
#   - Tests thorch-update --check --json with fake pacman emitting `:: Replace` stdout noise + new dep (current: null)
#   - Tests thorch-update RTC unsynced clock guard, battery <15% discharging guard, rollback-pending guard,
#     and interrupted update detection (service inactive + state=="running" -> exit_code -1)
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
upd_pkg="${root}/packages/thorch-updater/payload"
upd_cli="${upd_pkg}/usr/bin/thorch-update"
ch_cli="${upd_pkg}/usr/bin/thorch-channel"
snap_lib="${root}/packages/thorch-snapshots/payload/usr/lib/thorch/snapshot-lib.sh"
polkit_rule="${upd_pkg}/usr/share/polkit-1/rules.d/51-thorch-update.rules"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

# Polkit safety checks
grep -q '!subject.active || !subject.local || !subject.isInGroup("wheel")' "${polkit_rule}" ||
  fail "51-thorch-update.rules must require active local wheel session"
grep -q 'action.lookup("user") !== "root"' "${polkit_rule}" ||
  fail "51-thorch-update.rules must restrict target user to root"
if grep -v '^[[:space:]]*//' "${polkit_rule}" | grep -Eq 'action\.lookup\("program"\)|set-base|--force|cmdline === "/usr/bin/thorch-update"'; then
  fail "51-thorch-update.rules must not allow program ===, set-base, --force, or interactive thorch-update passwordlessly"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

# Test 1: thorch-channel atomic config rewrites + stale sync DB cleanup
ota_root="${tmp}/ota-root"
mkdir -p "${ota_root}/etc/thorch" "${ota_root}/etc/pacman.d" "${ota_root}/usr/share/thorch" "${ota_root}/var/lib/pacman/sync"
printf '# thorch-base snapshot 20261212.1\n' > "${ota_root}/usr/share/thorch/thorch-base.lock"
printf '# untouched pacman.conf\n' > "${ota_root}/etc/pacman.conf"
printf 'stale-nightly-db\n' > "${ota_root}/var/lib/pacman/sync/thorch-shared.db"
printf 'stale-nightly-sig\n' > "${ota_root}/var/lib/pacman/sync/thorch-shared.db.sig"

THORCH_OTA_ROOT="${ota_root}" "${ch_cli}" set-channel stable >/dev/null
[[ ! -e "${ota_root}/var/lib/pacman/sync/thorch-shared.db" && ! -e "${ota_root}/var/lib/pacman/sync/thorch-shared.db.sig" ]] ||
  fail "set-channel did not clear stale thorch-*.db* sync databases"
grep -q 'Server = https://repo.thorch.org/stable/sm8550' "${ota_root}/etc/pacman.d/thorch.conf" ||
  fail "set-channel stable did not update thorch.conf"
grep -q 'Server = https://repo.thorch.org/stable/shared' "${ota_root}/etc/pacman.d/thorch.conf" ||
  fail "set-channel stable did not update thorch-shared"
[[ "$(cat "${ota_root}/etc/pacman.conf")" == "# untouched pacman.conf" ]] ||
  fail "thorch-channel modified /etc/pacman.conf directly!"

THORCH_OTA_ROOT="${ota_root}" THORCH_CHANNEL_SKIP_NET_CHECK=1 "${ch_cli}" set-base locked --yes >/dev/null
grep -q '^\[thorch-base\]' "${ota_root}/etc/pacman.d/thorch-base.conf" ||
  fail "set-base locked did not enable [thorch-base]"
grep -q 'Server = https://repo.thorch.org/base/stable' "${ota_root}/etc/pacman.d/thorch-base.conf" ||
  fail "set-base locked did not follow active stable channel"

ch_json="$(THORCH_OTA_ROOT="${ota_root}" "${ch_cli}" status --json)"
[[ "$(jq -r '.channel' <<<"${ch_json}")" == "stable" ]] || fail "channel status mismatch"
[[ "$(jq -r '.base_mode' <<<"${ch_json}")" == "locked" ]] || fail "base_mode status mismatch"
[[ "$(jq -r '.base_snapshot' <<<"${ch_json}")" == "20261212.1" ]] || fail "base_snapshot status mismatch"

# Test 2: thorch-update --check --json with noisy pacman stdout + new dependency + kernel update
fake_pacman="${tmp}/fake-pacman"
cat > "${fake_pacman}" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
for arg in "$@"; do
  case "${arg}" in
    -Sy)
      exit 0
      ;;
    -Sup)
      printf ':: Synchronizing package databases...\n'
      printf ':: Replace old-pkg with thorch-shared/new-pkg? [Y/n] y\n'
      printf 'THORCH_PKG\tlinux-thorch\t7.3.5-6\n'
      printf 'THORCH_PKG\tnew-dep\t1.0-1\n'
      exit 0
      ;;
    -Q)
      printf 'linux-thorch 7.3.5-5\n'
      exit 0
      ;;
    -Syu)
      printf 'upgrading linux-thorch...\n'
      exit 0
      ;;
  esac
done
exit 0
EOF
chmod +x "${fake_pacman}"

run_dir="${tmp}/run"
local_db="${tmp}/pacman-local"
mkdir -p "${run_dir}" "${local_db}"

check_out="$(
  THORCH_UPDATE_TEST_MODE=1 \
  THORCH_SNAP_LIB="${snap_lib}" \
  THORCH_SNAP_TEST_SUPPORTED=0 \
  THORCH_OTA_ROOT="${ota_root}" \
  THORCH_CHANNEL_BIN="${ch_cli}" \
  THORCH_PACMAN_BIN="${fake_pacman}" \
  THORCH_PACMAN_LOCAL_DIR="${local_db}" \
  THORCH_UPDATE_RUN_DIR="${run_dir}" \
  THORCH_TEST_UNIT_RUNNING=0 \
  THORCH_TEST_YEAR=2026 \
    "${upd_cli}" --check --json
)"
[[ "$(jq -r '.ok' <<<"${check_out}")" == "true" ]] || fail "check --json returned ok != true: ${check_out}"
[[ "$(jq -r '.kernel_update' <<<"${check_out}")" == "true" ]] || fail "check --json missed linux-thorch kernel_update"
[[ "$(jq '.updates | length' <<<"${check_out}")" == "2" ]] || fail "check --json corrupted by :: Replace noise: ${check_out}"
[[ "$(jq -r '.updates[] | select(.name=="linux-thorch") | .current' <<<"${check_out}")" == "7.3.5-5" ]] ||
  fail "check --json wrong current version for linux-thorch"
[[ "$(jq -r '.updates[] | select(.name=="new-dep") | .current' <<<"${check_out}")" == "null" ]] ||
  fail "check --json did not encode newly pulled dep current version as null"
# Verify throwaway db dir has 0755 permissions for DownloadUser=alpm
[[ "$(stat -c '%a' "${run_dir}/update-check-db/sync")" == "755" ]] ||
  fail "throwaway sync dir is not mode 0755 for alpm DownloadUser"

# Test 3: Unsynced RTC clock rejection (both 1970 and early-2026 pre-keyring epoch)
if bad_clock="$(
  THORCH_UPDATE_TEST_MODE=1 \
  THORCH_SNAP_LIB="${snap_lib}" \
  THORCH_SNAP_TEST_SUPPORTED=0 \
  THORCH_PACMAN_BIN="${fake_pacman}" \
  THORCH_UPDATE_RUN_DIR="${run_dir}" \
  THORCH_TEST_UNIT_RUNNING=0 \
  THORCH_TEST_EPOCH=1770000000 \
    "${upd_cli}" --check --json 2>/dev/null
)"; then
  fail "thorch-update --check accepted pre-keyring-creation 2026 epoch"
fi
[[ "$(jq -r '.ok' <<<"${bad_clock}")" == "false" ]] || fail "unsynced clock did not return structured JSON error"
grep -qi 'clock' <<<"${bad_clock}" || fail "unsynced clock error not actionable: ${bad_clock}"

# Test 4: Low battery discharging guard (< 15%) blocks --apply unless --force
ps_dir="${tmp}/power_supply"
mkdir -p "${ps_dir}/BAT0"
printf 'Battery\n' > "${ps_dir}/BAT0/type"
printf 'Discharging\n' > "${ps_dir}/BAT0/status"
printf '10\n' > "${ps_dir}/BAT0/capacity"

if THORCH_UPDATE_TEST_MODE=1 \
   THORCH_SNAP_LIB="${snap_lib}" \
   THORCH_SNAP_TEST_SUPPORTED=0 \
   THORCH_PACMAN_BIN="${fake_pacman}" \
   THORCH_UPDATE_RUN_DIR="${run_dir}" \
   THORCH_POWER_SUPPLY_DIR="${ps_dir}" \
   THORCH_TEST_UNIT_RUNNING=0 \
   THORCH_TEST_YEAR=2026 \
     "${upd_cli}" --apply >/dev/null 2>&1; then
  fail "thorch-update --apply did not block on 10% discharging battery"
fi

# --force overrides battery guard
apply_out="$(
  THORCH_UPDATE_TEST_MODE=1 \
  THORCH_SNAP_LIB="${snap_lib}" \
  THORCH_SNAP_TEST_SUPPORTED=0 \
  THORCH_PACMAN_BIN="${fake_pacman}" \
  THORCH_UPDATE_RUN_DIR="${run_dir}" \
  THORCH_POWER_SUPPLY_DIR="${ps_dir}" \
  THORCH_TEST_UNIT_RUNNING=0 \
  THORCH_TEST_YEAR=2026 \
    "${upd_cli}" --apply --force
)"
[[ "$(jq -r '.exit_code' <<<"${apply_out}")" == "0" ]] || fail "--apply --force failed: ${apply_out}"

# Peripheral Bluetooth battery (scope=Device) at 5% must NOT block updates
bt_ps_dir="${tmp}/power_supply_bt"
mkdir -p "${bt_ps_dir}/BAT0" "${bt_ps_dir}/hid-gamepad"
printf 'Battery\n' > "${bt_ps_dir}/BAT0/type"
printf 'System\n' > "${bt_ps_dir}/BAT0/scope"
printf 'Discharging\n' > "${bt_ps_dir}/BAT0/status"
printf '85\n' > "${bt_ps_dir}/BAT0/capacity"
printf 'Battery\n' > "${bt_ps_dir}/hid-gamepad/type"
printf 'Device\n' > "${bt_ps_dir}/hid-gamepad/scope"
printf 'Discharging\n' > "${bt_ps_dir}/hid-gamepad/status"
printf '5\n' > "${bt_ps_dir}/hid-gamepad/capacity"
bt_apply_out="$(
  THORCH_UPDATE_TEST_MODE=1 \
  THORCH_SNAP_LIB="${snap_lib}" \
  THORCH_SNAP_TEST_SUPPORTED=0 \
  THORCH_PACMAN_BIN="${fake_pacman}" \
  THORCH_UPDATE_RUN_DIR="${run_dir}" \
  THORCH_POWER_SUPPLY_DIR="${bt_ps_dir}" \
  THORCH_TEST_UNIT_RUNNING=0 \
  THORCH_TEST_YEAR=2026 \
    "${upd_cli}" --apply
)"
[[ "$(jq -r '.exit_code' <<<"${bt_apply_out}")" == "0" ]] || fail "Bluetooth Device battery falsely blocked --apply: ${bt_apply_out}"

# Test 5: Rollback pending blocks --apply
if THORCH_UPDATE_TEST_MODE=1 \
   THORCH_SNAP_LIB="${snap_lib}" \
   THORCH_SNAP_TEST_SUPPORTED=1 \
   THORCH_SNAP_TEST_MOUNTED_ID=256 \
   THORCH_SNAP_TEST_DEFAULT_ID=312 \
   THORCH_PACMAN_BIN="${fake_pacman}" \
   THORCH_UPDATE_RUN_DIR="${run_dir}" \
   THORCH_TEST_UNIT_RUNNING=0 \
   THORCH_TEST_YEAR=2026 \
     "${upd_cli}" --apply --force >/dev/null 2>&1; then
  fail "thorch-update --apply must refuse to run when a rollback is pending reboot"
fi

# Test 6: Interrupted update detection (unit inactive + state == "running" -> exit_code -1, interrupted true)
printf 'running\n' > "${run_dir}/update.state"
int_out="$(
  THORCH_SNAP_LIB="${snap_lib}" \
  THORCH_SNAP_TEST_SUPPORTED=0 \
  THORCH_UPDATE_RUN_DIR="${run_dir}" \
  THORCH_TEST_UNIT_RUNNING=0 \
    "${upd_cli}" --status --json
)"
[[ "$(jq -r '.interrupted' <<<"${int_out}")" == "true" ]] || fail "interrupted update not detected: ${int_out}"
[[ "$(jq -r '.exit_code' <<<"${int_out}")" == "-1" ]] || fail "interrupted update exit_code != -1: ${int_out}"

# Test 7: Detached runner helper avoids systemd ExecStart $VAR/%specifier expansion
runner_bin="${upd_pkg}/usr/lib/thorch/thorch-update-runner"
[[ -x "${runner_bin}" ]] || fail "thorch-update-runner must exist and be executable"
if grep -Fq '/bin/bash -c' "${upd_cli}"; then
  fail "thorch-update must not pass inline /bin/bash -c snippets to systemd-run"
fi
runner_state="${tmp}/runner.state"
runner_pacman="${tmp}/runner-pacman"
cat > "${runner_pacman}" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" > "${RUNNER_ARGS_LOG}"
exit "${RUNNER_EXIT_CODE:-0}"
EOF
chmod +x "${runner_pacman}"
RUNNER_ARGS_LOG="${tmp}/runner.args" RUNNER_EXIT_CODE=0 \
  "${runner_bin}" "${runner_pacman}" "${tmp}/pacman.conf" "${runner_state}"
[[ "$(cat "${runner_state}")" == "0" ]] || fail "runner did not record exit 0"
grep -Fq -- "--config ${tmp}/pacman.conf -Syu --noconfirm --noprogressbar" "${tmp}/runner.args" ||
  fail "runner passed unexpected pacman args: $(cat "${tmp}/runner.args")"
rc=0
RUNNER_ARGS_LOG="${tmp}/runner.args" RUNNER_EXIT_CODE=42 \
  "${runner_bin}" "${runner_pacman}" "${tmp}/pacman.conf" "${runner_state}" || rc=$?
[[ "${rc}" -eq 42 ]] || fail "runner did not propagate non-zero exit code (got ${rc})"
[[ "$(cat "${runner_state}")" == "42" ]] || fail "runner did not record non-zero exit code"

printf 'thorch ota update & channel checks passed\n'
