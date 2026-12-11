#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="${root}/packages/thorch-installer/payload/usr/bin/thorch-install-internal"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

load_installer_functions() {
  source <(sed '/^require_root$/,$d' "${script}")
}

test_blank_rocknix_partlabel_detection() (
  load_installer_functions

  findmnt() {
    if [[ "$*" == "-n -o SOURCE /" ]]; then
      printf '/dev/mmcblk0p2\n'
      return 0
    fi
    return 1
  }

  blkid() {
    case "$*" in
      "-s LABEL -o value /dev/nvme0n1p11") printf 'THORCH_ROOT\n' ;;
      *) return 2 ;;
    esac
  }

  lsblk() {
    case "$*" in
      "-nrpo NAME,TYPE")
        printf '/dev/mmcblk0 disk\n/dev/mmcblk0p2 part\n/dev/nvme0n1 disk\n/dev/nvme0n1p10 part\n/dev/nvme0n1p11 part\n'
        ;;
      "-no PKNAME /dev/mmcblk0p2") printf 'mmcblk0\n' ;;
      "-no PKNAME /dev/nvme0n1p10"|"-no PKNAME /dev/nvme0n1p11") printf 'nvme0n1\n' ;;
      "-no FSTYPE /dev/nvme0n1p10") return 0 ;;
      "-no FSTYPE /dev/nvme0n1p11") printf 'ext4\n' ;;
      "-no PARTLABEL /dev/nvme0n1p10") printf 'ROCKNIX\n' ;;
      "-no PARTLABEL /dev/nvme0n1p11") printf 'STORAGE\n' ;;
      "-no NAME,LABEL,PARTLABEL /dev/nvme0n1p10") printf 'nvme0n1p10  ROCKNIX\n' ;;
      "-no NAME,LABEL,PARTLABEL /dev/nvme0n1p11") printf 'nvme0n1p11 THORCH_ROOT STORAGE\n' ;;
      *) return 1 ;;
    esac
  }

  find_thorch_internal_target
  [[ "${boot_device}" == "/dev/nvme0n1p10" ]] || fail "blank ROCKNIX boot was not selected"
  [[ "${root_device}" == "/dev/nvme0n1p11" ]] || fail "matching root was not selected"
)

test_partition_start_byte_conversion_for_adjacency() (
  load_installer_functions

  findmnt() {
    if [[ "$*" == "-n -o SOURCE /" ]]; then
      printf '/dev/mmcblk0p2\n'
      return 0
    fi
    return 1
  }

  readlink() {
    if [[ "$1" == "-f" ]]; then
      printf '%s\n' "$2"
      return 0
    fi
    command readlink "$@"
  }

  blockdev() {
    case "$*" in
      "--getsize64 /dev/nvme0n1p10"|"--getsize64 /dev/nvme0n1p12") printf '1048576\n' ;;
      *) return 1 ;;
    esac
  }

  blkid() {
    case "$*" in
      "-s LABEL -o value /dev/nvme0n1p10"|"-s LABEL -o value /dev/nvme0n1p12") printf 'ROCKNIX\n' ;;
      "-s LABEL -o value /dev/nvme0n1p11"|"-s LABEL -o value /dev/nvme0n1p13") printf 'THORCH_ROOT\n' ;;
      *) return 2 ;;
    esac
  }

  lsblk() {
    case "$*" in
      "-nrpo NAME,TYPE")
        printf '/dev/mmcblk0 disk\n/dev/mmcblk0p2 part\n/dev/nvme0n1 disk\n/dev/nvme0n1p10 part\n/dev/nvme0n1p11 part\n/dev/nvme0n1p12 part\n/dev/nvme0n1p13 part\n'
        ;;
      "-no PKNAME /dev/mmcblk0p2") printf 'mmcblk0\n' ;;
      "-no PKNAME /dev/nvme0n1p10"|"-no PKNAME /dev/nvme0n1p11"|"-no PKNAME /dev/nvme0n1p12"|"-no PKNAME /dev/nvme0n1p13") printf 'nvme0n1\n' ;;
      "-no FSTYPE /dev/nvme0n1p10"|"-no FSTYPE /dev/nvme0n1p12") printf 'vfat\n' ;;
      "-no FSTYPE /dev/nvme0n1p11"|"-no FSTYPE /dev/nvme0n1p13") printf 'ext4\n' ;;
      "-no PARTLABEL /dev/nvme0n1p10"|"-no PARTLABEL /dev/nvme0n1p12") printf 'ROCKNIX\n' ;;
      "-no PARTLABEL /dev/nvme0n1p11"|"-no PARTLABEL /dev/nvme0n1p13") printf 'STORAGE\n' ;;
      "-no NAME,LABEL,PARTLABEL "*) printf 'mock\n' ;;
      "-no START /dev/nvme0n1p10") printf '2048\n' ;;
      "-no START /dev/nvme0n1p11") printf '4096\n' ;;
      "-no START /dev/nvme0n1p12") printf '8192\n' ;;
      "-no START /dev/nvme0n1p13") printf '20000\n' ;;
      *) return 1 ;;
    esac
  }

  find_thorch_internal_target
  [[ "${boot_device}" == "/dev/nvme0n1p10" ]] || fail "adjacent boot was not selected"
  [[ "${root_device}" == "/dev/nvme0n1p11" ]] || fail "adjacent root was not selected"
)

test_btrfs_internal_target_detection() (
  load_installer_functions

  findmnt() {
    if [[ "$*" == "-n -o SOURCE /" ]]; then
      printf '/dev/mmcblk0p2\n'
      return 0
    fi
    return 1
  }

  blkid() {
    case "$*" in
      "-s LABEL -o value /dev/nvme0n1p10") printf 'ROCKNIX\n' ;;
      "-s LABEL -o value /dev/nvme0n1p11") printf 'THORCH_ROOT\n' ;;
      *) return 2 ;;
    esac
  }

  lsblk() {
    case "$*" in
      "-nrpo NAME,TYPE")
        printf '/dev/mmcblk0 disk\n/dev/mmcblk0p2 part\n/dev/nvme0n1 disk\n/dev/nvme0n1p10 part\n/dev/nvme0n1p11 part\n'
        ;;
      "-no PKNAME /dev/mmcblk0p2") printf 'mmcblk0\n' ;;
      "-no PKNAME /dev/nvme0n1p10"|"-no PKNAME /dev/nvme0n1p11") printf 'nvme0n1\n' ;;
      "-no FSTYPE /dev/nvme0n1p10") printf 'vfat\n' ;;
      "-no FSTYPE /dev/nvme0n1p11") printf 'btrfs\n' ;;
      "-no PARTLABEL /dev/nvme0n1p10") printf 'ROCKNIX\n' ;;
      "-no PARTLABEL /dev/nvme0n1p11") printf 'STORAGE\n' ;;
      "-no NAME,LABEL,PARTLABEL "*) printf 'mock\n' ;;
      *) return 1 ;;
    esac
  }

  find_thorch_internal_target
  [[ "${boot_device}" == "/dev/nvme0n1p10" ]] || fail "btrfs ROCKNIX boot was not selected"
  [[ "${root_device}" == "/dev/nvme0n1p11" ]] || fail "btrfs THORCH_ROOT was not selected"
)

test_installer_created_system_boot_is_allowed() (
  load_installer_functions

  created_boot_device=/dev/sda18
  lsblk() {
    if [[ "$*" == "-no NAME,LABEL,PARTLABEL /dev/sda18" ]]; then
      printf 'sda18  system\n'
      return 0
    fi
    return 1
  }

  reject_android_boot_partition /dev/sda18
)

test_existing_rocknix_system_boot_is_allowed() (
  load_installer_functions

  blkid() {
    if [[ "$*" == "-s LABEL -o value /dev/sda18" ]]; then
      printf 'ROCKNIX\n'
      return 0
    fi
    return 2
  }
  lsblk() {
    case "$*" in
      "-no FSTYPE /dev/sda18") printf 'vfat\n' ;;
      "-no NAME,LABEL,PARTLABEL /dev/sda18") printf 'sda18 ROCKNIX system\n' ;;
      *) return 1 ;;
    esac
  }

  reject_android_boot_partition /dev/sda18
)

test_untrusted_android_system_is_rejected() {
  set +e
  (
    load_installer_functions

    lsblk() {
      case "$*" in
        "-no FSTYPE /dev/sda18") printf 'ext4\n' ;;
        "-no NAME,LABEL,PARTLABEL /dev/sda18") printf 'sda18  system\n' ;;
        *) return 1 ;;
      esac
    }

    reject_android_boot_partition /dev/sda18
  ) >/dev/null 2>&1
  local rc=$?
  set -e
  [[ ${rc} -ne 0 ]] || fail "an untrusted Android system partition was accepted as a boot target"
}

test_unaligned_userdata_end_uses_next_free_mib() (
  load_installer_functions

  local boot_start="" cleanup_start=""
  assume_yes=1

  findmnt() { return 1; }
  blockdev() { printf '68719476736\n'; }
  parted() {
    if [[ "$*" == "-m -s /dev/nvme0n1 unit B print" ]]; then
      printf 'BYT;\n/dev/nvme0n1:68719476736B:gpt:512:512:gpt:mock:;\n1:1048576B:9534177279B:9533128704B:ext4:userdata:;\n'
      return 0
    fi
    return 1
  }
  delete_partitions_after_userdata() {
    cleanup_start="$2"
  }
  create_target_in_free_space_after_userdata() {
    boot_start="$2"
  }

  create_target_by_reusing_resized_userdata /dev/nvme0n1 >/dev/null
  [[ "${cleanup_start}" == "9534177280" ]] ||
    fail "stale partition cleanup did not use the exact first free byte: ${cleanup_start}"
  [[ "${boot_start}" == "9093" ]] ||
    fail "boot partition did not start at the first free whole MiB: ${boot_start}"
)

test_reuse_confirmation_precedes_deletion() {
  local log="${tmp}/reuse-mutating-commands.log"
  set +e
  (
    load_installer_functions

    findmnt() { return 1; }
    readlink() {
      if [[ "$1" == "-f" ]]; then
        printf '%s\n' "$2"
        return 0
      fi
      command readlink "$@"
    }
    blockdev() { printf '68719476736\n'; }
    lsblk() {
      case "$*" in
        "-no START "*) printf '67108864\n' ;;
        "-nrpo NAME,TYPE /dev/nvme0n1") printf '/dev/nvme0n1p1 part\n/dev/nvme0n1p2 part\n' ;;
        *) return 0 ;;
      esac
    }
    parted() {
      if [[ "$*" == "-m -s /dev/nvme0n1 unit B print" ]]; then
        printf 'BYT;\n/dev/nvme0n1:68719476736B:gpt:512:512:gpt:mock:;\n1:1048576B:34359738367B:34358689792B:ext4:userdata:;\n2:34359738368B:42949672959B:8589934592B:ext4:STORAGE:;\n'
        return 0
      fi
      case "$*" in
        *" rm "*|*" mkpart "*) printf '%s\n' "$*" >> "${log}" ;;
      esac
      return 0
    }

    printf 'NOPE\n' | create_target_by_reusing_resized_userdata /dev/nvme0n1
  ) >/dev/null 2>&1
  local rc=$?
  set -e
  [[ ${rc} -ne 0 ]] || fail "reuse path accepted a bad CREATE THORCH confirmation"
  [[ ! -s "${log}" ]] || fail "reuse path mutated partitions before confirmation: $(cat "${log}")"
}

test_shrink_confirmation_precedes_userdata_wipe() {
  local log="${tmp}/shrink-mutating-commands.log"
  set +e
  (
    load_installer_functions

    findmnt() { return 1; }
    readlink() {
      if [[ "$1" == "-f" ]]; then
        printf '%s\n' "$2"
        return 0
      fi
      command readlink "$@"
    }
    blockdev() { printf '68719476736\n'; }
    lsblk() { return 0; }
    parted() {
      if [[ "$*" == "-m -s /dev/nvme0n1 unit B print" ]]; then
        printf 'BYT;\n/dev/nvme0n1:68719476736B:gpt:512:512:gpt:mock:;\n1:1048576B:67645734912B:67644686336B:ext4:userdata:;\n'
        return 0
      fi
      case "$*" in
        *" rm "*|*" mkpart "*) printf '%s\n' "$*" >> "${log}" ;;
      esac
      return 0
    }
    dd() {
      printf 'dd %s\n' "$*" >> "${log}"
      return 0
    }

    printf 'SHRINK USERDATA\n8\nNOPE\n' | create_target_by_shrinking_userdata /dev/nvme0n1
  ) >/dev/null 2>&1
  local rc=$?
  set -e
  [[ ${rc} -ne 0 ]] || fail "shrink path accepted a bad CREATE THORCH confirmation"
  [[ ! -s "${log}" ]] || fail "shrink path mutated userdata before final confirmation: $(cat "${log}")"
}

test_cache_tmpfs_fstab_filter() (
  load_installer_functions

  local fstab="${tmp}/fstab"
  cat > "${fstab}" <<'EOF'
UUID=root / ext4 rw,relatime 0 1
UUID=boot /boot vfat rw,relatime 0 2
tmpfs /home/thorch/.cache tmpfs rw,nosuid,nodev,relatime,size=536870912,mode=0700,uid=1001,gid=1001 0 0
tmpfs /home/thorch/../../etc/.cache tmpfs rw,nosuid,nodev 0 0
tmpfs /tmp tmpfs rw,nosuid,nodev 0 0
EOF

  local expected actual
  expected='tmpfs /home/thorch/.cache tmpfs rw,nosuid,nodev,relatime,size=536870912,mode=0700,uid=1001,gid=1001 0 0'
  actual="$(source_cache_tmpfs_fstab_entries "${fstab}")"
  [[ "${actual}" == "${expected}" ]] || fail "cache tmpfs fstab filter returned: ${actual}"
)

test_cache_tmpfs_mountpoint_restore() (
  load_installer_functions

  target="${tmp}/target-cache"
  mkdir -p "${target}"
  ensure_cache_tmpfs_mountpoints $'tmpfs /home/thorch/.cache tmpfs rw,nosuid,nodev,relatime,size=536870912,mode=0700,uid=1001,gid=1001 0 0\ntmpfs /home/thorch/../../escaped/.cache tmpfs rw 0 0'
  [[ -d "${target}/home/thorch/.cache" ]] || fail "cache tmpfs mountpoint was not restored"
  [[ ! -e "${tmp}/escaped" ]] || fail "cache tmpfs mountpoint escaped the installer target"
)

grep -q -- '--one-file-system' "${script}" ||
  fail "internal installer root copy can cross into mounted tmpfs contents"
grep -q 'name "${boot_num}" system' "${script}" ||
  fail "internal installer does not use the ROCKNIX system partition name"
grep -q 'name "${root_num}" THORCH_ROOT' "${script}" ||
  fail "internal installer does not give its root a distinct GPT name"
if grep -q 'name "${root_num}" STORAGE' "${script}"; then
  fail "internal installer root still collides with the ROCKNIX external STORAGE name"
fi
grep -q 'set "${boot_num}" msftdata on' "${script}" ||
  fail "internal installer does not use the ROCKNIX Basic Data partition type"
grep -q 'set "${boot_num}" legacy_boot on' "${script}" ||
  fail "internal installer does not set the ROCKNIX legacy boot attribute"
if grep -q 'set "${boot_num}" boot on' "${script}"; then
  fail "internal installer still creates an EFI System Partition"
fi

test_blank_rocknix_partlabel_detection
test_partition_start_byte_conversion_for_adjacency
test_btrfs_internal_target_detection
test_installer_created_system_boot_is_allowed
test_existing_rocknix_system_boot_is_allowed
test_untrusted_android_system_is_rejected
test_unaligned_userdata_end_uses_next_free_mib
test_reuse_confirmation_precedes_deletion
test_shrink_confirmation_precedes_userdata_wipe
test_cache_tmpfs_fstab_filter
test_cache_tmpfs_mountpoint_restore

test_probe_json_reuse_post_userdata() (
  load_installer_functions

  root_fstype="btrfs"
  findmnt() {
    case "$*" in
      "-n -o SOURCE /") printf '/dev/mmcblk0p2\n' ;;
      "-n -o SOURCE /boot") printf '/dev/mmcblk0p1\n' ;;
      *) return 1 ;;
    esac
  }
  readlink() {
    if [[ "$1" == "-f" ]]; then
      printf '%s\n' "$2"
      return 0
    fi
    command readlink "$@"
  }
  blkid() {
    case "$*" in
      "-s LABEL -o value /dev/mmcblk0p2") printf 'THORCH_ROOT\n' ;;
      "-s LABEL -o value /dev/mmcblk0p1") printf 'THORCH\n' ;;
      "-s LABEL -o value /dev/sda19") printf 'THORCH_ROOT\n' ;;
      *) return 2 ;;
    esac
  }
  lsblk() {
    case "$*" in
      "-nrpo NAME,TYPE") printf '/dev/mmcblk0 disk\n/dev/mmcblk0p2 part\n/dev/sda disk\n/dev/sda17 part\n/dev/sda18 part\n/dev/sda19 part\n' ;;
      "-no PKNAME /dev/mmcblk0p2"|"-no PKNAME /dev/mmcblk0p1") printf 'mmcblk0\n' ;;
      "-no PKNAME /dev/sda"*) printf 'sda\n' ;;
      "-no PARTLABEL /dev/sda17") printf 'userdata\n' ;;
      "-no PARTLABEL /dev/sda18") printf 'system\n' ;;
      "-no PARTLABEL /dev/sda19") printf 'THORCH_ROOT\n' ;;
      "-no FSTYPE /dev/sda19") printf 'btrfs\n' ;;
      "-no NAME,LABEL,PARTLABEL /dev/sda19") printf 'sda19 THORCH_ROOT THORCH_ROOT\n' ;;
      *) return 0 ;;
    esac
  }
  blockdev() { printf '1010592382976\n'; }
  parted() {
    if [[ "$*" == "-m -s /dev/sda unit B print" ]]; then
      printf 'BYT;\n/dev/sda:1010592382976B:gpt:4096:4096:gpt:mock:;\n17:10737418240B:45097156607B:34359738368B:ext4:userdata:;\n'
      return 0
    fi
    return 1
  }

  out="$(probe_internal_json)"
  python3 - "${out}" <<'PY'
import json, sys
data = json.loads(sys.argv[1])
assert data["is_sd_boot"] is True
assert data["mode"] == "reuse_post_userdata", data
assert data["disk"] == "/dev/sda", data
assert data["post_userdata_free_mib"] > 10240, data
PY
)

test_probe_json_reuse_post_userdata

printf 'thorch internal installer partition safety tests passed\n'
