#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
refresh_cmd="${root}/packages/thorch-openabl/thorch-refresh-abl-kit"
update_cmd="${root}/packages/thorch-openabl/thorch-update-abl"
openabl_update="${root}/packages/thorch-openabl/openabl-update"
hook="${root}/packages/thorch-openabl/95-thorch-openabl.hook"
pkgbuild="${root}/packages/thorch-openabl/PKGBUILD"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

[[ -x "${refresh_cmd}" ]] || fail "thorch-refresh-abl-kit is not executable"
[[ -x "${update_cmd}" ]] || fail "thorch-update-abl is not executable"
[[ -x "${openabl_update}" ]] || fail "openabl-update is not executable"
grep -qx 'Exec = /usr/bin/thorch-refresh-abl-kit' "${hook}" ||
  fail "OpenABL ALPM hook does not invoke thorch-refresh-abl-kit"
grep -q 'pkgver=1.3' "${pkgbuild}" ||
  fail "thorch-openabl PKGBUILD is not at OpenABL v1.3"

kit="${tmp}/kit"
boot="${tmp}/boot"
install -d "${kit}" "${boot}/rocknix_abl" "${boot}/openabl"
printf 'fake-openabl-elf' > "${kit}/abl_signed-SM8550.elf"
sha256sum "${kit}/abl_signed-SM8550.elf" > "${kit}/abl_signed-SM8550.elf.sha256"
printf '1.3\n' > "${kit}/version"
printf 'readme\n' > "${kit}/README"
for s in backup_abl.sh flash_abl.sh restore_backup_abl.sh; do
  printf '#!/usr/bin/env bash\nexit 0\n' > "${kit}/${s}"
done

# Legacy backup in /boot/rocknix_abl must migrate cleanly, while an existing abl_a.img
# in /boot/openabl must never be overwritten.
printf 'keep-abl-a' > "${boot}/openabl/abl_a.img"
printf 'legacy-abl-b' > "${boot}/rocknix_abl/abl_b.img"
printf 'old-elf' > "${boot}/rocknix_abl/abl_signed-SM8550.elf"

THORCH_BOOT_DIR="${boot}" \
THORCH_ABL_KIT_DIR="${kit}" \
THORCH_ABL_REQUIRE_MOUNT=0 \
  "${refresh_cmd}" >/dev/null

cmp -s "${kit}/abl_signed-SM8550.elf" "${boot}/openabl/abl_signed-SM8550.elf" ||
  fail "thorch-refresh-abl-kit did not copy OpenABL ELF to /boot/openabl"
[[ "$(< "${boot}/openabl/abl_a.img")" == "keep-abl-a" ]] ||
  fail "thorch-refresh-abl-kit overwrote an existing /boot/openabl/abl_a.img backup"
[[ "$(< "${boot}/openabl/abl_b.img")" == "legacy-abl-b" ]] ||
  fail "thorch-refresh-abl-kit did not preserve legacy abl_b.img backup from rocknix_abl"
[[ ! -e "${boot}/rocknix_abl/abl_signed-SM8550.elf" ]] ||
  fail "thorch-refresh-abl-kit left stale rocknix_abl ELF files behind"
[[ -x "${boot}/openabl/flash_abl.sh" && -x "${boot}/openabl/backup_abl.sh" && -x "${boot}/openabl/restore_backup_abl.sh" ]] ||
  fail "thorch-refresh-abl-kit did not preserve executable bits on helper scripts"

# Test thorch-update-abl --status with synthetic ESRT, fake abl_a/abl_b, and diff ELF
esrt="${tmp}/esrt"
install -d "${esrt}/entries/entry0"
printf 'c02d2ab2-3223-42be-9608-e28000001234\n' > "${esrt}/entries/entry0/fw_class"
printf '%d\n' "$(( (1 << 16) | 3 ))" > "${esrt}/entries/entry0/fw_version"
printf 'other-slot-bytes' > "${tmp}/abl_a.bin"
printf 'other-slot-bytes' > "${tmp}/abl_b.bin"

status_out="$(
  THORCH_ABL_KIT_DIR="${kit}" \
  THORCH_ESRT_DIR="${esrt}" \
  THORCH_ABL_A="${tmp}/abl_a.bin" \
  THORCH_ABL_B="${tmp}/abl_b.bin" \
    "${update_cmd}" --status
)"
grep -qx 'running_openabl=1.3' <<<"${status_out}" ||
  fail "thorch-update-abl did not decode ESRT fw_version 1.3: ${status_out}"
grep -qx 'state=differs' <<<"${status_out}" ||
  fail "thorch-update-abl did not report state=differs when slots differ from ELF"

# Up-to-date slots report state=uptodate and direct flash exits 0 as no-op
cp -f "${kit}/abl_signed-SM8550.elf" "${tmp}/abl_a.bin"
cp -f "${kit}/abl_signed-SM8550.elf" "${tmp}/abl_b.bin"
status_ok="$(
  THORCH_ABL_KIT_DIR="${kit}" \
  THORCH_ESRT_DIR="${esrt}" \
  THORCH_ABL_A="${tmp}/abl_a.bin" \
  THORCH_ABL_B="${tmp}/abl_b.bin" \
    "${update_cmd}" --status
)"
grep -qx 'state=uptodate' <<<"${status_ok}" ||
  fail "thorch-update-abl did not report state=uptodate when slots match ELF"
grep -qx 'needs_openabl=0' <<<"${status_ok}" ||
  fail "thorch-update-abl did not clear needs_openabl when already uptodate"

# Unreadable slots in --status mode must degrade cleanly to state=unreadable
chmod 000 "${tmp}/abl_a.bin"
status_unreadable="$(
  THORCH_ABL_KIT_DIR="${kit}" \
  THORCH_ESRT_DIR="${esrt}" \
  THORCH_ABL_A="${tmp}/abl_a.bin" \
  THORCH_ABL_B="${tmp}/abl_b.bin" \
    "${update_cmd}" --status
)"
chmod 644 "${tmp}/abl_a.bin"
if [[ "${EUID:-1}" -ne 0 ]]; then
  grep -qx 'state=unreadable' <<<"${status_unreadable}" ||
    fail "thorch-update-abl --status did not report state=unreadable for unreadable slot: ${status_unreadable}"
fi

# Verify direct flash writes slots and preserves existing backups when --yes and safe power
printf 'stock-abl-content-pad' > "${tmp}/abl_a.bin"
printf 'stock-abl-content-pad' > "${tmp}/abl_b.bin"
ps_dir="${tmp}/ps"
install -d "${ps_dir}/BAT0"
printf 'Battery\n' > "${ps_dir}/BAT0/type"
printf '85\n' > "${ps_dir}/BAT0/capacity"

THORCH_ABL_KIT_DIR="${kit}" \
THORCH_BOOT_DIR="${boot}" \
THORCH_ESRT_DIR="${esrt}" \
THORCH_POWER_SUPPLY_DIR="${ps_dir}" \
THORCH_ABL_A="${tmp}/abl_a.bin" \
THORCH_ABL_B="${tmp}/abl_b.bin" \
THORCH_ABL_BACKUP_REQUIRE_MOUNT=0 \
  "${update_cmd}" --direct --yes >/dev/null

elf_bytes="$(stat -c%s "${kit}/abl_signed-SM8550.elf")"
cmp -s -n "${elf_bytes}" "${kit}/abl_signed-SM8550.elf" "${tmp}/abl_a.bin" ||
  fail "thorch-update-abl --direct did not write abl_a"
cmp -s -n "${elf_bytes}" "${kit}/abl_signed-SM8550.elf" "${tmp}/abl_b.bin" ||
  fail "thorch-update-abl --direct did not write abl_b"
[[ "$(< "${boot}/openabl/abl_a.img")" == "keep-abl-a" ]] ||
  fail "thorch-update-abl --direct overwrote existing abl_a.img backup"

# Low battery off charger must refuse direct slot write
printf 'stock-abl-content' > "${tmp}/abl_a.bin"
printf '10\n' > "${ps_dir}/BAT0/capacity"
if THORCH_ABL_KIT_DIR="${kit}" \
   THORCH_BOOT_DIR="${boot}" \
   THORCH_POWER_SUPPLY_DIR="${ps_dir}" \
   THORCH_ABL_A="${tmp}/abl_a.bin" \
   THORCH_ABL_B="${tmp}/abl_b.bin" \
   THORCH_ABL_BACKUP_REQUIRE_MOUNT=0 \
     "${update_cmd}" --direct --yes >/dev/null 2>&1; then
  fail "thorch-update-abl --direct proceeded on 10% battery off charger"
fi

# Unmounted /boot must refuse direct flash when backup mount requirement is enabled
printf '85\n' > "${ps_dir}/BAT0/capacity"
if THORCH_ABL_KIT_DIR="${kit}" \
   THORCH_BOOT_DIR="${boot}" \
   THORCH_POWER_SUPPLY_DIR="${ps_dir}" \
   THORCH_ABL_A="${tmp}/abl_a.bin" \
   THORCH_ABL_B="${tmp}/abl_b.bin" \
   THORCH_ABL_BACKUP_REQUIRE_MOUNT=1 \
     "${update_cmd}" --direct --yes >/dev/null 2>&1; then
  fail "thorch-update-abl --direct flashed without a mounted backup partition"
fi

# openabl-update --esp on an unmounted directory must refuse unless allowed
install -d "${ps_dir}/USB"
printf 'USB\n' > "${ps_dir}/USB/type"
printf '1\n' > "${ps_dir}/USB/online"
if "${openabl_update}" --esp "${boot}" "${kit}/abl_signed-SM8550.elf" >/dev/null 2>&1; then
  fail "openabl-update accepted an unmounted --esp directory"
fi

printf 'ok\n'
