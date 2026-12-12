#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -eq 0 ]]; then
  echo "usage: $0 /path/to/thorch-arch.img [more-images...]" >&2
  exit 2
fi

require_cmd() {
  local cmd="$1"
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "missing required command: ${cmd}" >&2
    exit 1
  fi
}

for cmd in sfdisk mdir mcopy file grep awk python3 strings; do
  require_cmd "${cmd}"
done

tmpdirs=()
cleanup() {
  local dir
  for dir in "${tmpdirs[@]}"; do
    rm -rf "${dir}"
  done
}
trap cleanup EXIT

validate_image() {
  local image="$1"
  local boot_start root_start root_partuuid sector_size boot_offset boot_ref tmpdir failures
  local root_listing
  local -a disk_metadata=()

  local thorch_boot_start=32768
  local thorch_boot_type="EBD0A0A2-B9E5-4433-87C0-68B6B72699C7"
  local linux_root_type="0FC63DAF-8483-4772-8E79-3D69D8477DE4"

  [[ -f "${image}" || -b "${image}" ]] || { echo "image/block device not found: ${image}" >&2; return 1; }
  printf 'validating: %s\n' "${image}"

  mapfile -t disk_metadata < <(
    sfdisk --json "${image}" | python3 -c '
import json
import sys

table = json.load(sys.stdin).get("partitiontable", {})
partitions = table.get("partitions", [])
boot = partitions[0] if len(partitions) > 0 else {}
root = partitions[1] if len(partitions) > 1 else {}
for value in (
    table.get("label", ""),
    table.get("sectorsize", ""),
    len(partitions),
    boot.get("start", ""),
    boot.get("type", ""),
    boot.get("name", ""),
    boot.get("attrs", ""),
    root.get("start", ""),
    root.get("type", ""),
    root.get("name", ""),
    root.get("uuid", ""),
):
    print(value)
'
  )

  if [[ "${#disk_metadata[@]}" -ne 11 ]]; then
    echo "unable to parse partition metadata from image" >&2
    return 1
  fi

  boot_start="${disk_metadata[3]}"
  root_start="${disk_metadata[7]}"
  root_partuuid="${disk_metadata[10]}"
  sector_size="${disk_metadata[1]}"

  if [[ -z "${boot_start}" || -z "${root_start}" || -z "${root_partuuid}" || -z "${sector_size}" ]]; then
    echo "unable to find boot/root partition metadata in image" >&2
    return 1
  fi

  boot_offset=$((boot_start * sector_size))
  boot_ref="${image}@@${boot_offset}"
  tmpdir="$(mktemp -d)"
  tmpdirs+=("${tmpdir}")
  failures=0

  check() {
    local label="$1"
    shift
    if "$@"; then
      printf 'ok: %s\n' "${label}"
    else
      printf 'FAIL: %s\n' "${label}" >&2
      failures=$((failures + 1))
    fi
  }

  check "disk uses a GPT with exactly two partitions" \
    test "${disk_metadata[0]}:${disk_metadata[2]}" = "gpt:2"
  check "boot partition starts at the 16 MiB offset" \
    test "${boot_start}" = "${thorch_boot_start}"
  check "boot partition uses Basic Data type" \
    test "${disk_metadata[4],,}" = "${thorch_boot_type,,}"
  check "boot partition is named system" \
    test "${disk_metadata[5]}" = "system"
  check "boot partition carries LegacyBIOSBootable attribute" \
    grep -qw LegacyBIOSBootable <<<"${disk_metadata[6]}"
  check "root partition uses Linux type and THORCH_ROOT name" \
    test "${disk_metadata[8],,}:${disk_metadata[9]}" = "${linux_root_type,,}:THORCH_ROOT"

  has_fat_path() {
    local path="$1"
    mdir -i "${boot_ref}" "::${path}" >/dev/null 2>&1
  }

  root_listing="$(mdir -i "${boot_ref}" ::/)"
  check "boot partition carries THORCH FAT32 volume label" grep -Eq 'Volume in drive .* is THORCH' <<<"${root_listing}"
  check "BLS kernel /Image exists on FAT boot partition" has_fat_path /Image
  check "Thor DTB /dtbs/qcs8550-ayn-thor.dtb exists on FAT boot partition" has_fat_path /dtbs/qcs8550-ayn-thor.dtb
  check "BLS loader config /loader/loader.conf exists" has_fat_path /loader/loader.conf
  check "BLS entry /loader/entries/thorch.conf exists" has_fat_path /loader/entries/thorch.conf
  check "OpenABL ELF payload exists under /openabl" has_fat_path /openabl/abl_signed-SM8550.elf
  check "OpenABL helper scripts exist under /openabl" \
    bash -c 'mdir -i "$1" ::/openabl/flash_abl.sh ::/openabl/backup_abl.sh ::/openabl/restore_backup_abl.sh ::/openabl/README >/dev/null 2>&1' _ "${boot_ref}"
  check "no legacy /boot/grub or /KERNEL artifacts remain on FAT boot partition" \
    bash -c '! mdir -i "$1" ::/KERNEL >/dev/null 2>&1 && ! mdir -i "$1" ::/boot/grub >/dev/null 2>&1' _ "${boot_ref}"

  if has_fat_path /dtbs/qcs8550-ayn-thor.dtb; then
    mcopy -o -i "${boot_ref}" ::/dtbs/qcs8550-ayn-thor.dtb "${tmpdir}/thor.dtb" >/dev/null
    check "Thor DTB identifies AYN Thor" grep -Fq 'AYN Thor' "${tmpdir}/thor.dtb"
  fi

  if has_fat_path /loader/loader.conf && has_fat_path /loader/entries/thorch.conf; then
    mcopy -o -i "${boot_ref}" ::/loader/loader.conf "${tmpdir}/loader.conf" >/dev/null
    mcopy -o -i "${boot_ref}" ::/loader/entries/thorch.conf "${tmpdir}/thorch.conf" >/dev/null
    check "loader.conf defaults to thorch.conf" grep -Fxq 'default thorch.conf' "${tmpdir}/loader.conf"
    check "thorch.conf points linux at /Image" grep -Eq '^linux[[:space:]]+/Image$' "${tmpdir}/thorch.conf"
    check "thorch.conf points devicetree at /dtbs/qcs8550-ayn-thor.dtb" grep -Eq '^devicetree[[:space:]]+/dtbs/qcs8550-ayn-thor\.dtb$' "${tmpdir}/thorch.conf"
    check "thorch.conf pins root=PARTUUID=${root_partuuid}" grep -Eqi "^options[[:space:]]+.*root=PARTUUID=${root_partuuid}( |$)" "${tmpdir}/thorch.conf"
    check "thorch.conf includes allow_mismatched_32bit_el0" grep -q 'allow_mismatched_32bit_el0' "${tmpdir}/thorch.conf"
    check "thorch.conf defaults mem_sleep_default=s2idle" grep -q 'mem_sleep_default=s2idle' "${tmpdir}/thorch.conf"
    check "thorch.conf rotates fbcon right" grep -q 'fbcon=rotate:1' "${tmpdir}/thorch.conf"
    check "thorch.conf has no VFS-only or pinned subvol mount flags in rootflags" \
      bash -c '! grep -Eq "^options[[:space:]]+.*rootflags=([^ ,]+,)*(rw|ro|noatime|atime|relatime|strictatime|nodiratime|lazytime|nosuid|nodev|noexec|defaults|subvol=[^ ,]*|subvolid=[^ ,]*)(,| |$)" "$1"' _ "${tmpdir}/thorch.conf"
  fi

  if [[ "${failures}" -ne 0 ]]; then
    echo "Thorch image validation failed: ${failures} issue(s)" >&2
    return 1
  fi

  echo "Thorch image validation passed"
}

overall=0
for image in "$@"; do
  validate_image "${image}" || overall=1
done

exit "${overall}"
