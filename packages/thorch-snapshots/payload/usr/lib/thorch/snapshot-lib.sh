# shellcheck shell=bash
# snapshot-lib.sh — shared helpers for thorch-snapshots hooks and CLIs (sourced).

# When running as root, ignore test-override path environment variables so
# env-preserving invocations (e.g. sudo -E) cannot redirect privileged operations.
if [[ "${EUID}" -eq 0 ]]; then
  SNAP_DIR="/.snapshots"
  SNAP_CONF="/etc/thorch/snapshots.conf"
  BOOT_DIR="/boot"
  RUN_DIR="/run/thorch"
  STATE_DIR="/var/lib/thorch"
  ROOT_MOUNT="/"
  OTA_LOCK="/run/thorch/ota.lock"
  ROLLBACK_LOCK="/run/thorch/rollback.lock"
  THORCH_SNAP_TEST_SUPPORTED=""
  THORCH_SNAP_TEST_MOUNTED_ID=""
  THORCH_SNAP_TEST_DEFAULT_ID=""
  THORCH_TEST_UNAME_R=""
  THORCH_TEST_UNIT_RUNNING=""
else
  SNAP_DIR="${THORCH_SNAP_DIR:-/.snapshots}"
  SNAP_CONF="${THORCH_SNAP_CONF:-/etc/thorch/snapshots.conf}"
  BOOT_DIR="${THORCH_BOOT_DIR:-/boot}"
  RUN_DIR="${THORCH_RUN_DIR:-/run/thorch}"
  STATE_DIR="${THORCH_STATE_DIR:-/var/lib/thorch}"
  ROOT_MOUNT="${THORCH_ROOT_MOUNT:-/}"
  OTA_LOCK="${RUN_DIR}/ota.lock"
  ROLLBACK_LOCK="${RUN_DIR}/rollback.lock"
fi

THORCH_SNAPSHOT_KEEP=5
THORCH_SNAPSHOT_MIN_FREE_MIB=1024
THORCH_SNAPSHOT_WARN_FREE_MIB=5120

# Strict allowlisted KEY=VALUE reader (never executes shell from mutable config).
if [[ -r "${SNAP_CONF}" ]]; then
  while IFS= read -r _line || [[ -n "${_line}" ]]; do
    _line="${_line%%#*}"
    _line="${_line#"${_line%%[![:space:]]*}"}"
    _line="${_line%"${_line##*[![:space:]]}"}"
    [[ "${_line}" == *=* ]] || continue
    _k="${_line%%=*}"
    _v="${_line#*=}"
    _v="${_v%\"}"
    _v="${_v#\"}"
    _v="${_v%\'}"
    _v="${_v#\'}"
    case "${_k}" in
      THORCH_SNAPSHOT_KEEP)
        [[ "${_v}" =~ ^[0-9]+$ ]] && THORCH_SNAPSHOT_KEEP="${_v}"
        ;;
      THORCH_SNAPSHOT_MIN_FREE_MIB)
        [[ "${_v}" =~ ^[0-9]+$ ]] && THORCH_SNAPSHOT_MIN_FREE_MIB="${_v}"
        ;;
      THORCH_SNAPSHOT_WARN_FREE_MIB)
        [[ "${_v}" =~ ^[0-9]+$ ]] && THORCH_SNAPSHOT_WARN_FREE_MIB="${_v}"
        ;;
    esac
  done < "${SNAP_CONF}"
fi

thorch_snap_supported() {
  if [[ "${EUID}" -ne 0 && -n "${THORCH_SNAP_TEST_SUPPORTED:-}" ]]; then
    [[ "${THORCH_SNAP_TEST_SUPPORTED}" == "1" ]]
    return
  fi
  [[ "$(findmnt -no FSTYPE "${ROOT_MOUNT}" 2>/dev/null || true)" == "btrfs" ]] || return 1
  mountpoint -q "${SNAP_DIR}" 2>/dev/null || return 1
  return 0
}

snap_free_mib() {
  local target_mount="${1:-${ROOT_MOUNT}}"
  local est_bytes avail_mib
  if command -v btrfs >/dev/null 2>&1; then
    est_bytes="$(
      btrfs filesystem usage -b "${target_mount}" 2>/dev/null |
        awk -F: '/Free \(estimated\):/ { gsub(/[^0-9]/, "", $2); if ($2 != "") { print $2; exit } }'
    )"
    if [[ "${est_bytes:-}" =~ ^[0-9]+$ && "${est_bytes}" -gt 0 ]]; then
      printf '%s\n' "$((est_bytes / 1024 / 1024))"
      return 0
    fi
  fi
  avail_mib="$(df --output=avail -m "${target_mount}" 2>/dev/null | tail -n1 | tr -d ' ')"
  printf '%s\n' "${avail_mib:-0}"
}

snap_next_id() {
  local snaps_dir="${1:-${SNAP_DIR}}"
  local last=0 d base num
  shopt -s nullglob
  for d in "${snaps_dir}"/*; do
    [[ -d "${d}" ]] || continue
    base="${d##*/}"
    [[ "${base}" =~ ^[0-9]{4,}$ ]] || continue
    num=$((10#${base}))
    if (( num > last )); then
      last="${num}"
    fi
  done
  shopt -u nullglob
  printf '%04d\n' "$((last + 1))"
}

snap_root_dev() {
  local src
  src="$(findmnt -no SOURCE "${ROOT_MOUNT}" 2>/dev/null || true)"
  printf '%s\n' "${src%%\[*}"
}

snap_mounted_subvol_id() {
  if [[ "${EUID}" -ne 0 && -n "${THORCH_SNAP_TEST_MOUNTED_ID:-}" ]]; then
    printf '%s\n' "${THORCH_SNAP_TEST_MOUNTED_ID}"
    return 0
  fi
  { btrfs subvolume show "${ROOT_MOUNT}" 2>/dev/null || true; } |
    awk -F: '/Subvolume ID:/ { gsub(/[^0-9]/, "", $2); print $2; exit }'
}

snap_default_subvol_id() {
  if [[ "${EUID}" -ne 0 && -n "${THORCH_SNAP_TEST_DEFAULT_ID:-}" ]]; then
    printf '%s\n' "${THORCH_SNAP_TEST_DEFAULT_ID}"
    return 0
  fi
  { btrfs subvolume get-default "${ROOT_MOUNT}" 2>/dev/null || true; } |
    awk '{ for (i = 1; i <= NF; i++) if ($i == "ID") { print $(i+1); exit } }'
}

snap_update_service_running() {
  if [[ "${EUID}" -ne 0 && -n "${THORCH_TEST_UNIT_RUNNING:-}" ]]; then
    [[ "${THORCH_TEST_UNIT_RUNNING}" == "1" ]]
    return
  fi
  local st
  st="$(systemctl is-active thorch-update.service 2>/dev/null || true)"
  [[ "${st}" == "active" || "${st}" == "activating" || "${st}" == "deactivating" ]]
}

snap_rollback_pending() {
  local mounted_id default_id
  thorch_snap_supported || return 1
  mounted_id="$(snap_mounted_subvol_id)"
  default_id="$(snap_default_subvol_id)"
  if [[ "${mounted_id}" =~ ^[0-9]+$ && "${default_id}" =~ ^[0-9]+$ ]]; then
    [[ "${mounted_id}" != "${default_id}" ]]
    return
  fi
  # Unprivileged callers cannot read Btrfs subvol IDs (requires CAP_SYS_ADMIN);
  # fall back to the root-owned tmpfs marker written by thorch-rollback on commit.
  [[ -f "${RUN_DIR}/rollback-pending" ]]
}

snap_reboot_required() {
  local running installed
  if [[ -f "${RUN_DIR}/reboot-required" ]]; then
    return 0
  fi
  if snap_rollback_pending; then
    return 0
  fi
  if [[ -r "${ROOT_MOUNT%/}/usr/lib/thorch/kernel/kernelrelease" ]]; then
    installed="$(tr -d '[:space:]' < "${ROOT_MOUNT%/}/usr/lib/thorch/kernel/kernelrelease")"
    running="${THORCH_TEST_UNAME_R:-$(uname -r)}"
    if [[ -n "${installed}" && -n "${running}" && "${installed}" != "${running}" ]]; then
      return 0
    fi
  fi
  return 1
}

snap_delete_subvol_recursive() {
  local target="$1"
  [[ -e "${target}" ]] || return 0
  # Clear read-only flag on parent BEFORE attempting recursive or nested deletion.
  btrfs property set -ts "${target}" ro false >/dev/null 2>&1 || true
  if btrfs subvolume delete -R "${target}" >/dev/null 2>&1; then
    return 0
  fi
  # Fallback for older btrfs-progs or read-only nested subvolumes: list all
  # descendants (not -o, which only lists direct children) and delete bottom-up.
  local target_subpath rel candidate
  target_subpath="$(btrfs subvolume show "${target}" 2>/dev/null | sed -n '1p')"
  if [[ -n "${target_subpath}" ]]; then
    while IFS= read -r rel; do
      [[ -n "${rel}" ]] || continue
      candidate="${target%/}/${rel}"
      [[ -d "${candidate}" ]] || continue
      btrfs property set -ts "${candidate}" ro false >/dev/null 2>&1 || true
      btrfs subvolume delete "${candidate}" >/dev/null 2>&1 || true
    done < <(
      btrfs subvolume list "${target}" 2>/dev/null |
        awk -v pfx="${target_subpath}/" '{
          idx = index($0, " path ")
          if (idx > 0) {
            path = substr($0, idx + 6)
            if (index(path, pfx) == 1) {
              rel = substr(path, length(pfx) + 1)
              print length(rel), rel
            }
          }
        }' |
        sort -rn |
        cut -d' ' -f2-
    )
  fi
  btrfs subvolume delete "${target}" >/dev/null 2>&1
}

snap_list_json() {
  local snaps_dir="${1:-${SNAP_DIR}}"
  local -a infos=()
  local d base
  shopt -s nullglob
  for d in "${snaps_dir}"/*; do
    [[ -d "${d}" && -f "${d}/info.json" ]] || continue
    base="${d##*/}"
    [[ "${base}" =~ ^[0-9]{4,}$ ]] || continue
    jq -e 'type == "object" and (.id | tostring | length > 0)' "${d}/info.json" >/dev/null 2>&1 || continue
    infos+=("${d}/info.json")
  done
  shopt -u nullglob
  if (( ${#infos[@]} == 0 )); then
    printf '[]\n'
    return 0
  fi
  jq -s 'sort_by(.id | tonumber) | [.[] | {
    id,
    created,
    ok: (.transaction_ok // false),
    kernel: (.kernel_in_transaction // false),
    pre_rollback: (.pre_rollback // false),
    kernel_pkg: (.kernel_pkg // ""),
    targets: (.targets_head // []),
    more: ([((.targets_count // 0) - ((.targets_head // []) | length)), 0] | max)
  }]' "${infos[@]}"
}

snap_staged_boot_files() {
  local boot="${1:-${BOOT_DIR}}"
  local f
  shopt -s nullglob
  for f in \
    "${boot}/Image.new" \
    "${boot}"/dtbs/*.dtb.new \
    "${boot}"/loader/entries/*.conf.new \
    "${boot}/loader/loader.conf.new"; do
    [[ -f "${f}" ]] && printf '%s\n' "${f}"
  done
  shopt -u nullglob
}

snap_prune() {
  local snaps_dir="${1:-${SNAP_DIR}}"
  local keep="${THORCH_SNAPSHOT_KEEP:-5}"
  local -a ids=()
  local d base id newest_kernel="" newest_good_update="" keep_count=0

  # Never prune snapshots or abandoned @rb-* roots while thorch-rollback is active.
  # Uses a dedicated rollback.lock (NOT OTA_LOCK, which callers legitimately hold).
  mkdir -p "${RUN_DIR}" 2>/dev/null || true
  (
    exec 8>"${ROLLBACK_LOCK}"
    flock -n 8 || exit 0

    [[ "${keep}" =~ ^[0-9]+$ ]] || keep=5
    (( keep >= 1 )) || keep=1

    shopt -s nullglob
    for d in "${snaps_dir}"/*; do
      [[ -d "${d}" && -f "${d}/info.json" ]] || continue
      base="${d##*/}"
      [[ "${base}" =~ ^[0-9]{4,}$ ]] || continue
      ids+=("${base}")
    done
    shopt -u nullglob

    if (( ${#ids[@]} > 0 )); then
      mapfile -t ids < <(printf '%s\n' "${ids[@]}" | sort -rn)
      for id in "${ids[@]}"; do
        if [[ -z "${newest_kernel}" ]] &&
           [[ "$(jq -r '.kernel_in_transaction // false' "${snaps_dir}/${id}/info.json" 2>/dev/null)" == "true" ]]; then
          newest_kernel="${id}"
        fi
        if [[ -z "${newest_good_update}" ]] &&
           [[ "$(jq -r '(.transaction_ok // false) and ((.pre_rollback // false) | not)' "${snaps_dir}/${id}/info.json" 2>/dev/null)" == "true" ]]; then
          newest_good_update="${id}"
        fi
      done

      for id in "${ids[@]}"; do
        if (( keep_count < keep )); then
          keep_count=$((keep_count + 1))
          continue
        fi
        if [[ -n "${newest_kernel}" && "${id}" == "${newest_kernel}" ]]; then
          continue
        fi
        if [[ -n "${newest_good_update}" && "${id}" == "${newest_good_update}" ]]; then
          continue
        fi
        if [[ -d "${snaps_dir}/${id}/snapshot" ]]; then
          if ! snap_delete_subvol_recursive "${snaps_dir}/${id}/snapshot"; then
            printf 'thorch-snapshots: warning: failed to delete snapshot %s; retaining metadata for retry\n' "${id}" >&2
            continue
          fi
        fi
        rm -rf "${snaps_dir}/${id}"
      done
    fi

    # Prune abandoned root subvolumes (@ or @rb-*) that are neither mounted nor default.
    local mounted_id default_id top_mount root_dev sub_id sub_path
    mounted_id="$(snap_mounted_subvol_id)"
    default_id="$(snap_default_subvol_id)"
    root_dev="$(snap_root_dev)"
    if [[ -n "${root_dev}" && "${mounted_id}" =~ ^[0-9]+$ && "${default_id}" =~ ^[0-9]+$ ]]; then
      top_mount="$(mktemp -d "${RUN_DIR}/prune-top.XXXXXX" 2>/dev/null || mktemp -d)"
      if mount -o subvolid=5 "${root_dev}" "${top_mount}" 2>/dev/null; then
        while read -r sub_id sub_path; do
          # Only direct top-level root subvolumes (top level == 5, no '/'), never nested
          # subvolumes (e.g. /var/lib/machines) inside a live rolled-back @rb-* root!
          [[ "${sub_path}" != */* ]] || continue
          case "${sub_path}" in
            @|@rb-*)
              if [[ "${sub_id}" != "${mounted_id}" && "${sub_id}" != "${default_id}" ]]; then
                snap_delete_subvol_recursive "${top_mount}/${sub_path}" || true
              fi
              ;;
          esac
        done < <(btrfs subvolume list -t "${top_mount}" 2>/dev/null | awk 'NR > 2 && $3 == 5 && $4 !~ /\// {print $1, $4}')
        umount "${top_mount}" >/dev/null 2>&1 || true
      fi
      rmdir "${top_mount}" 2>/dev/null || true
    fi
  )
}
