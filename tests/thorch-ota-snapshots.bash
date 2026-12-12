#!/usr/bin/env bash
# Behavioral tests for thorch-snapshots, thorch-rollback, and thorch-rollback-repair:
#   - Rejects path-traversal / malformed --to snapshot IDs
#   - Proves rollback-repair DELETES orphaned *.new files on pre-commit crash (marker absent)
#   - Proves rollback-repair APPLIES *.new files on post-commit crash (marker present)
#   - Proves thorch-rollback compares against /boot, stages *.new via thorch-bls-deploy,
#     commits default subvol, renames *.new, preserves Image.bak, and removes pending marker
#   - Verifies Polkit rules enforce active local wheel + strict allowlist (no program ===)
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
snap_pkg="${root}/packages/thorch-snapshots/payload"
snap_lib="${snap_pkg}/usr/lib/thorch/snapshot-lib.sh"
snap_cli="${snap_pkg}/usr/bin/thorch-snapshots"
rb_cli="${snap_pkg}/usr/bin/thorch-rollback"
repair_cli="${snap_pkg}/usr/bin/thorch-rollback-repair"
bls_deploy="${root}/packages/thorch-bsp/payload/usr/bin/thorch-bls-deploy"
polkit_rule="${snap_pkg}/usr/share/polkit-1/rules.d/52-thorch-snapshots.rules"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

# Polkit safety checks
grep -q '!subject.active || !subject.local || !subject.isInGroup("wheel")' "${polkit_rule}" ||
  fail "52-thorch-snapshots.rules must require active local wheel session"
grep -q 'action.lookup("user") !== "root"' "${polkit_rule}" ||
  fail "52-thorch-snapshots.rules must restrict target user to root"
grep -q 'polkit.Result.AUTH_ADMIN_KEEP' "${polkit_rule}" ||
  fail "52-thorch-snapshots.rules must require AUTH_ADMIN_KEEP for rollback"
if grep -v '^[[:space:]]*//' "${polkit_rule}" | grep -Eq 'action\.lookup\("program"\)|prune|--internal|session'; then
  fail "52-thorch-snapshots.rules must not allow broad program matches, prune, --internal, or session"
fi

# Ensure arbitrary command runner `session` does not exist in thorch-snapshots
if "${snap_cli}" session /bin/true >/dev/null 2>&1; then
  fail "thorch-snapshots must not expose a session command runner"
fi

# Reject path traversal and non-4-digit snapshot IDs
for bad_id in "../etc" "001" "0001/../../etc" "abcd" "0001 --internal"; do
  if THORCH_SNAP_LIB="${snap_lib}" "${rb_cli}" --to "${bad_id}" --yes >/dev/null 2>&1; then
    fail "thorch-rollback accepted invalid snapshot ID: ${bad_id}"
  fi
done

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

# Test 1: Pre-commit crash recovery (rollback-pending marker ABSENT -> orphan *.new deleted, live /boot untouched)
boot1="${tmp}/boot1"
state1="${tmp}/state1"
run1="${tmp}/run1"
mkdir -p "${boot1}/dtbs" "${boot1}/loader/entries" "${state1}" "${run1}"
printf 'kernel-v2\n' > "${boot1}/Image"
printf 'kernel-v1-staged\n' > "${boot1}/Image.new"
printf 'dtb-v2\n' > "${boot1}/dtbs/qcs8550-ayn-thor.dtb"
printf 'dtb-v1-staged\n' > "${boot1}/dtbs/qcs8550-ayn-thor.dtb.new"
printf 'entry-v2\n' > "${boot1}/loader/entries/thorch.conf"
printf 'entry-v1-staged\n' > "${boot1}/loader/entries/thorch.conf.new"

THORCH_SNAP_LIB="${snap_lib}" \
THORCH_BOOT_DIR="${boot1}" \
THORCH_STATE_DIR="${state1}" \
THORCH_RUN_DIR="${run1}" \
  "${repair_cli}" >/dev/null

[[ "$(cat "${boot1}/Image")" == "kernel-v2" ]] ||
  fail "pre-commit crash repair overwrote live /boot/Image!"
[[ ! -e "${boot1}/Image.new" && ! -e "${boot1}/dtbs/qcs8550-ayn-thor.dtb.new" && ! -e "${boot1}/loader/entries/thorch.conf.new" ]] ||
  fail "pre-commit crash repair failed to delete orphaned *.new files"
[[ ! -e "${run1}/reboot-required" ]] ||
  fail "pre-commit orphan cleanup should not set reboot-required"

# Test 2: Post-commit crash recovery (rollback-pending marker PRESENT -> *.new applied, Image.bak saved, marker cleared)
boot2="${tmp}/boot2"
state2="${tmp}/state2"
run2="${tmp}/run2"
root2="${tmp}/root2"
mkdir -p "${boot2}/dtbs" "${boot2}/loader/entries" "${state2}" "${run2}" "${root2}/usr/lib/thorch/kernel/dtbs"
printf 'kernel-v2\n' > "${boot2}/Image"
printf 'kernel-v1-staged\n' > "${boot2}/Image.new"
printf 'dtb-v1\n' > "${root2}/usr/lib/thorch/kernel/dtbs/qcs8550-ayn-thor.dtb"
printf 'dtb-v2\n' > "${boot2}/dtbs/qcs8550-ayn-thor.dtb"
printf 'dtb-v1\n' > "${boot2}/dtbs/qcs8550-ayn-thor.dtb.new"
printf 'obsolete\n' > "${boot2}/dtbs/obsolete.dtb"
printf 'entry-v1\n' > "${boot2}/loader/entries/thorch.conf.new"
printf '0001\n' > "${state2}/rollback-pending"

THORCH_SNAP_LIB="${snap_lib}" \
THORCH_BOOT_DIR="${boot2}" \
THORCH_STATE_DIR="${state2}" \
THORCH_RUN_DIR="${run2}" \
THORCH_ROOT_MOUNT="${root2}" \
  "${repair_cli}" >/dev/null

[[ "$(cat "${boot2}/Image")" == "kernel-v1-staged" ]] ||
  fail "post-commit crash repair did not promote Image.new"
[[ "$(cat "${boot2}/Image.bak")" == "kernel-v2" ]] ||
  fail "post-commit crash repair did not preserve Image.bak"
[[ ! -e "${boot2}/dtbs/obsolete.dtb" ]] ||
  fail "post-commit crash repair did not prune obsolete DTB"
[[ ! -e "${state2}/rollback-pending" ]] ||
  fail "post-commit crash repair did not clear rollback-pending marker"
[[ -f "${run2}/reboot-required" ]] ||
  fail "post-commit crash repair did not set reboot-required"

# Test 3: End-to-end rollback flow with thorch-bls-deploy staging
top3="${tmp}/top3"
snaps3="${tmp}/snaps3"
boot3="${tmp}/boot3"
run3="${tmp}/run3"
snap0001="${snaps3}/0001/snapshot"
mkdir -p "${top3}" "${snap0001}/usr/lib/thorch/kernel/dtbs" "${snap0001}/etc" "${boot3}/dtbs" "${boot3}/loader/entries" "${run3}"

printf 'kernel-v1-old\n' > "${snap0001}/usr/lib/thorch/kernel/Image"
printf '7.3.5-thorch4\n' > "${snap0001}/usr/lib/thorch/kernel/kernelrelease"
printf 'dtb-v1\n' > "${snap0001}/usr/lib/thorch/kernel/dtbs/qcs8550-ayn-thor.dtb"
cp "${root}/packages/thorch-bsp/payload/usr/lib/thorch/kernel-cmdline" "${snap0001}/usr/lib/thorch/kernel-cmdline"
printf 'PARTUUID=11111111-2222-3333-4444-555555555555 / btrfs rw,noatime,compress=zstd:1,subvol=@ 0 0\n' > "${snap0001}/etc/fstab"
cat > "${snaps3}/0001/info.json" <<'EOF'
{"id":"0001","created":"2026-12-12T00:00:00Z","transaction_ok":true,"pre_rollback":false,"kernel_in_transaction":true,"kernel_pkg":"linux-thorch 7.3.5-4","targets_head":["linux-thorch"],"targets_count":1}
EOF

printf 'kernel-v2-broken\n' > "${boot3}/Image"
printf 'dtb-v2-broken\n' > "${boot3}/dtbs/qcs8550-ayn-thor.dtb"

THORCH_SNAP_LIB="${snap_lib}" \
THORCH_SNAP_DIR="${snaps3}" \
THORCH_BOOT_DIR="${boot3}" \
THORCH_RUN_DIR="${run3}" \
THORCH_BLS_DEPLOY_BIN="${bls_deploy}" \
THORCH_ROLLBACK_TEST_ROOT="${top3}" \
  "${rb_cli}" --to 0001 --yes >/dev/null

new_subvol="$(cat "${top3}/.test-default-subvol")"
[[ "${new_subvol}" == @rb-0001-* ]] || fail "unexpected restored subvol name: ${new_subvol}"
[[ "$(cat "${boot3}/Image")" == "kernel-v1-old" ]] || fail "rollback did not deploy snapshot kernel to /boot/Image"
[[ "$(cat "${boot3}/Image.bak")" == "kernel-v2-broken" ]] || fail "rollback did not preserve previous kernel as Image.bak"
[[ ! -e "${top3}/${new_subvol}/var/lib/thorch/rollback-pending" ]] || fail "rollback left rollback-pending marker behind after commit"
[[ "$(cat "${top3}/${new_subvol}/var/lib/thorch/rolled-back-from")" == "0001" ]] || fail "rollback did not record rolled-back-from"
if grep -Eq 'subvol=|subvolid=' "${boot3}/loader/entries/thorch.conf"; then
  fail "BLS entry leaked subvol=/subvolid= into rootflags!"
fi
[[ -f "${run3}/reboot-required" ]] || fail "rollback did not set reboot-required"

# Test 4: thorch-snapshots list --json & status --json
list_out="$(THORCH_SNAP_LIB="${snap_lib}" THORCH_SNAP_DIR="${snaps3}" THORCH_SNAP_TEST_SUPPORTED=1 "${snap_cli}" list --json)"
[[ "$(jq 'length' <<<"${list_out}")" == "1" ]] || fail "thorch-snapshots list --json did not return 1 snapshot"
[[ "$(jq -r '.[0].id' <<<"${list_out}")" == "0001" ]] || fail "thorch-snapshots list --json wrong id"

status_out="$(
  THORCH_SNAP_LIB="${snap_lib}" \
  THORCH_SNAP_DIR="${snaps3}" \
  THORCH_RUN_DIR="${run3}" \
  THORCH_SNAP_TEST_SUPPORTED=1 \
  THORCH_SNAP_TEST_MOUNTED_ID=256 \
  THORCH_SNAP_TEST_DEFAULT_ID=312 \
    "${snap_cli}" status --json
)"
[[ "$(jq -r '.rollback_pending' <<<"${status_out}")" == "true" ]] ||
  fail "thorch-snapshots status --json failed to detect rollback_pending when mounted_id != default_id"

# Non-JSON status must exit 0 even when rolled_back_from is empty
THORCH_SNAP_LIB="${snap_lib}" \
THORCH_SNAP_DIR="${snaps3}" \
THORCH_RUN_DIR="${run3}" \
THORCH_STATE_DIR="${tmp}/empty-state" \
THORCH_SNAP_TEST_SUPPORTED=1 \
THORCH_SNAP_TEST_MOUNTED_ID=256 \
THORCH_SNAP_TEST_DEFAULT_ID=256 \
  "${snap_cli}" status >/dev/null ||
  fail "thorch-snapshots status (non-JSON) exited non-zero when rolled_back_from is empty"

# Test 5: Rollback detects kernel-cmdline-only change even when Image/DTB/version match
sed -i 's/fbcon=rotate:1/fbcon=rotate:1 thorch_test_cmdline=old/' "${snap0001}/usr/lib/thorch/kernel-cmdline"
THORCH_SNAP_LIB="${snap_lib}" \
THORCH_SNAP_DIR="${snaps3}" \
THORCH_BOOT_DIR="${boot3}" \
THORCH_RUN_DIR="${run3}" \
THORCH_BLS_DEPLOY_BIN="${bls_deploy}" \
THORCH_ROLLBACK_TEST_ROOT="${top3}" \
  "${rb_cli}" --to 0001 --yes >/dev/null
grep -q 'thorch_test_cmdline=old' "${boot3}/loader/entries/thorch.conf" ||
  fail "rollback failed to restore kernel-cmdline-only change"
[[ -f "${boot3}/loader/entries/thorch-previous.conf" ]] ||
  fail "rollback staging did not preserve thorch-previous.conf"
[[ -f "${run3}/rollback-pending" ]] ||
  fail "rollback did not write /run/thorch/rollback-pending sentinel for unprivileged callers"

# Test 6: Unprivileged rollback_pending fallback via /run/thorch/rollback-pending
unpriv_status="$(
  THORCH_SNAP_LIB="${snap_lib}" \
  THORCH_SNAP_DIR="${snaps3}" \
  THORCH_RUN_DIR="${run3}" \
  THORCH_SNAP_TEST_SUPPORTED=1 \
  THORCH_ROOT_MOUNT="${tmp}/not-a-btrfs-mount" \
    "${snap_cli}" status --json
)"
[[ "$(jq -r '.rollback_pending' <<<"${unpriv_status}")" == "true" ]] ||
  fail "unprivileged status did not detect rollback_pending via runtime sentinel: ${unpriv_status}"

# Test 7: snap_prune retention (keep=2 + newest_kernel + newest_good_update excluding pre_rollback)
prune_snaps="${tmp}/prune-snaps"
prune_run="${tmp}/prune-run"
mkdir -p "${prune_snaps}" "${prune_run}"
write_snap_meta() {
  local id="$1" ok="$2" kern="$3" prerb="$4"
  mkdir -p "${prune_snaps}/${id}"
  jq -n --arg id "${id}" --argjson ok "${ok}" --argjson kern "${kern}" --argjson prerb "${prerb}" \
    '{id:$id, created:"2026-12-12T00:00:00Z", transaction_ok:$ok, pre_rollback:$prerb, kernel_in_transaction:$kern, kernel_pkg:"", targets_head:[], targets_count:0}' \
    > "${prune_snaps}/${id}/info.json"
}
# 0001: old disposable; 0002: newest kernel; 0003: newest good update; 0004: pre-rollback; 0005: failed tx
write_snap_meta 0001 true false false
write_snap_meta 0002 true true false
write_snap_meta 0003 true false false
write_snap_meta 0004 true false true
write_snap_meta 0005 false false false

(
  export THORCH_SNAP_DIR="${prune_snaps}"
  export THORCH_RUN_DIR="${prune_run}"
  export THORCH_ROOT_MOUNT="${tmp}/not-btrfs"
  # shellcheck source=../packages/thorch-snapshots/payload/usr/lib/thorch/snapshot-lib.sh
  source "${snap_lib}"
  THORCH_SNAPSHOT_KEEP=2
  snap_prune "${prune_snaps}"
)
[[ ! -d "${prune_snaps}/0001" ]] || fail "snap_prune failed to delete disposable snapshot 0001"
[[ -d "${prune_snaps}/0002" ]] || fail "snap_prune deleted newest kernel snapshot 0002"
[[ -d "${prune_snaps}/0003" ]] || fail "snap_prune deleted newest good update snapshot 0003 (must exclude pre_rollback 0004)"
[[ -d "${prune_snaps}/0004" && -d "${prune_snaps}/0005" ]] || fail "snap_prune deleted newest keep=2 snapshots 0004/0005"

# Test 8: thorch-paccache-clean recovers from low-space skip (last-snapshot-low-space)
paccache_bin="${root}/packages/thorch-snapshots/payload/usr/bin/thorch-paccache-clean"
fake_cache="${tmp}/fake-cache"
low_run="${tmp}/low-run"
mkdir -p "${fake_cache}" "${low_run}"
printf 'pkgdata\n' > "${fake_cache}/foo-1-1-aarch64.pkg.tar.zst"
: > "${low_run}/last-snapshot-low-space"
THORCH_SNAP_LIB="${snap_lib}" \
THORCH_RUN_DIR="${low_run}" \
THORCH_PACMAN_CACHE_DIR="${fake_cache}" \
THORCH_SNAP_TEST_SUPPORTED=1 \
  "${paccache_bin}"
[[ ! -e "${fake_cache}/foo-1-1-aarch64.pkg.tar.zst" ]] ||
  fail "thorch-paccache-clean did not clear cache on last-snapshot-low-space"

printf 'thorch ota snapshots & rollback checks passed\n'
