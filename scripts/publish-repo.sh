#!/usr/bin/env bash
# publish-repo.sh — stage, GPG-sign, verify, and atomically publish Thorch's
# multi-SoC Pacman repositories ([thorch-<soc>] and [thorch-shared]) to R2.
#
# Security & reliability invariants:
#   - NEVER signs any package mirrored from R2 (defeats R2-to-GPG signing oracle):
#     every mirrored file is verified against the committed public key and checked
#     against manifests/packages.json scope membership; ONLY newly staged local
#     builds are ever passed to gpg --detach-sign.
#   - Never overwrites an existing live (pkgname, pkgver, arch) with different bytes.
#   - Never swallows R2 transport/auth errors under --bootstrap.
#   - Stages & verifies ALL requested scopes BEFORE uploading packages-first across
#     all scopes, then mutable DBs last across all scopes, then prunes.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${script_dir}/lib/common.sh"
load_thorch_config

usage() {
  cat >&2 <<'EOF'
usage: scripts/publish-repo.sh [options]

Options:
  --scope <all|shared|soc>  Repository scope to publish (default: all)
  --channel <nightly|stable> Target channel (default: THORCH_REPO_CHANNEL)
  --soc <soc>               Target SoC name (default: THORCH_SOC)
  --repo-dir <dir>          Local built package directory (default: output/repo)
  --local-remote <dir>      Publish into a local directory tree instead of rclone R2 (tests)
  --keep-previous <N>       Keep N superseded versions per package on remote (default: 1)
  --bootstrap               Allow initializing an empty remote prefix
  --serve                   Serve local packages on HTTP :8000 for LAN testing (never uploads)
  --unsigned                Skip GPG signing (ONLY allowed with --serve)
  --dry-run                 Stage, sign, and verify locally without uploading
  -h, --help                Show this help
EOF
}

scope="all"
channel="${THORCH_REPO_CHANNEL:-nightly}"
soc="${THORCH_SOC:-sm8550}"
repo_dir=""
local_remote=""
keep_previous=1
bootstrap=0
serve=0
unsigned=0
dry_run=0

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --scope)
      [[ "$#" -ge 2 ]] || die "--scope requires a value"
      scope="$2"
      shift 2
      ;;
    --channel)
      [[ "$#" -ge 2 ]] || die "--channel requires a value"
      channel="$2"
      shift 2
      ;;
    --soc)
      [[ "$#" -ge 2 ]] || die "--soc requires a value"
      soc="$2"
      shift 2
      ;;
    --repo-dir)
      [[ "$#" -ge 2 ]] || die "--repo-dir requires a directory"
      repo_dir="$2"
      shift 2
      ;;
    --local-remote)
      [[ "$#" -ge 2 ]] || die "--local-remote requires a directory"
      local_remote="$2"
      shift 2
      ;;
    --keep-previous)
      [[ "$#" -ge 2 ]] || die "--keep-previous requires a non-negative integer"
      keep_previous="$2"
      shift 2
      ;;
    --bootstrap)
      bootstrap=1
      shift
      ;;
    --serve)
      serve=1
      shift
      ;;
    --unsigned)
      unsigned=1
      shift
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage
      die "unknown argument: $1"
      ;;
  esac
done

case "${scope}" in
  all|shared|soc) ;;
  *) die "invalid --scope: ${scope} (expected all, shared, or soc)" ;;
esac
case "${channel}" in
  nightly|stable) ;;
  *) die "invalid --channel: ${channel} (expected nightly or stable)" ;;
esac
[[ "${soc}" =~ ^[a-z0-9][a-z0-9_-]*$ ]] || die "invalid --soc: ${soc}"
[[ "${keep_previous}" =~ ^[0-9]+$ ]] || die "invalid --keep-previous: ${keep_previous}"
if [[ "${unsigned}" -eq 1 && "${serve}" -ne 1 ]]; then
  die "--unsigned is only permitted with --serve for LAN testing"
fi

root="$(repo_root)"
build_dir="$(resolve_thorch_build_dir "${root}" "${THORCH_BUILD_DIR}")"
manifest_cli="${script_dir}/package-manifest.py"
[[ -n "${repo_dir}" ]] || repo_dir="${root}/${THORCH_LOCAL_REPO_DIR}"
[[ -d "${repo_dir}" ]] || die "local package directory not found: ${repo_dir}"

require_cmd bsdtar python3 repo-add vercmp rsync
if [[ "${unsigned}" -eq 0 ]]; then
  require_cmd gpg
fi
if [[ "${serve}" -eq 0 && "${dry_run}" -eq 0 && -z "${local_remote}" ]]; then
  require_cmd rclone
  [[ -n "${THORCH_REPO_RCLONE_REMOTE:-}" ]] || die "THORCH_REPO_RCLONE_REMOTE is unset"
fi

passphrase_tmp=""
verify_gnupg=""
live_meta_tmp=""
cleanup() {
  if [[ -n "${passphrase_tmp}" ]]; then
    rm -f "${passphrase_tmp}"
  fi
  if [[ -n "${verify_gnupg}" ]]; then
    gpgconf --homedir "${verify_gnupg}" --kill all >/dev/null 2>&1 || true
    rm -rf "${verify_gnupg}"
  fi
  if [[ -n "${live_meta_tmp}" ]]; then
    rm -rf "${live_meta_tmp}"
  fi
}
trap cleanup EXIT

pubkey_src=""
gpg_sign_args=(gpg --batch --yes --pinentry-mode loopback --detach-sign --no-armor)
if [[ "${unsigned}" -eq 0 ]]; then
  signing_key="${THORCH_REPO_GPG_KEY:-}"
  [[ -n "${signing_key}" ]] || die "THORCH_REPO_GPG_KEY must be set (fingerprint/subkey ID)"
  gpg_sign_args+=(-u "${signing_key}")
  if [[ -n "${THORCH_REPO_GPG_PASSPHRASE_FILE:-}" ]]; then
    [[ -r "${THORCH_REPO_GPG_PASSPHRASE_FILE}" ]] || die "unreadable THORCH_REPO_GPG_PASSPHRASE_FILE"
    gpg_sign_args+=(--passphrase-file "${THORCH_REPO_GPG_PASSPHRASE_FILE}")
  elif [[ -n "${THORCH_REPO_GPG_PASSPHRASE:-}" ]]; then
    passphrase_tmp="$(mktemp)"
    chmod 0600 "${passphrase_tmp}"
    printf '%s\n' "${THORCH_REPO_GPG_PASSPHRASE}" > "${passphrase_tmp}"
    gpg_sign_args+=(--passphrase-file "${passphrase_tmp}")
  fi

  pubkey_src="$(thorch_repo_pubkey_path "${root}" 2>/dev/null || true)"
  [[ -n "${pubkey_src}" && -f "${pubkey_src}" ]] || \
    die "committed public signing key not found (THORCH_REPO_PUBKEY=${THORCH_REPO_PUBKEY:-unset})"
  verify_gnupg="$(mktemp -d)"
  chmod 0700 "${verify_gnupg}"
  GNUPGHOME="${verify_gnupg}" gpg --batch --quiet --import "${pubkey_src}" || \
    die "failed to import verification public key ${pubkey_src}"
fi

pkginfo_triple() {
  local archive="$1"
  bsdtar -xOqf "${archive}" .PKGINFO 2>/dev/null | awk -F ' = ' '
    $1 == "pkgname" { n=$2 }
    $1 == "pkgver"  { v=$2 }
    $1 == "arch"    { a=$2 }
    END { if (n != "" && v != "" && a != "") print n "\t" v "\t" a }
  '
}

sign_file() {
  local target="$1"
  "${gpg_sign_args[@]}" "${target}" || die "GPG signing failed for ${target}"
  [[ -s "${target}.sig" ]] || die "GPG produced no signature for ${target}"
}

verify_sig() {
  local payload="$1"
  [[ -f "${payload}.sig" ]] || die "missing signature: ${payload}.sig"
  thorch_gpg_verify_strict "${verify_gnupg}" "${payload}.sig" "${payload}" || \
    die "GPG signature verification failed (or signing subkey revoked/expired) for $(basename "${payload}")"
}

# Verify whether live remote metadata (.db, .files, .sig, pubkey) already matches
# active_pkgs byte-for-byte with valid signatures. Returns 0 ONLY when skipping
# DB rebuild + re-signing + upload is strictly lossless.
remote_metadata_is_current() {
  local repo_name="$1"
  local remote_dest="$2"
  shift 2
  local -a expected_pkgs=("$@")

  if [[ -z "${live_meta_tmp}" ]]; then
    live_meta_tmp="$(mktemp -d)"
  fi
  local meta_dir="${live_meta_tmp}/${repo_name}"
  rm -rf "${meta_dir}"
  mkdir -p "${meta_dir}"

  if [[ -n "${local_remote}" ]]; then
    rsync -a \
      --include="${repo_name}.db" \
      --include="${repo_name}.db.sig" \
      --include="${repo_name}.db.tar.gz" \
      --include="${repo_name}.db.tar.gz.sig" \
      --include="${repo_name}.files" \
      --include="${repo_name}.files.sig" \
      --include="${repo_name}.files.tar.gz" \
      --include="${repo_name}.files.tar.gz.sig" \
      --include='thorch-repo.gpg' \
      --exclude='*' \
      "${remote_dest}/" "${meta_dir}/"
  else
    rclone copy \
      --include "${repo_name}.db" \
      --include "${repo_name}.db.sig" \
      --include "${repo_name}.db.tar.gz" \
      --include "${repo_name}.db.tar.gz.sig" \
      --include "${repo_name}.files" \
      --include "${repo_name}.files.sig" \
      --include "${repo_name}.files.tar.gz" \
      --include "${repo_name}.files.tar.gz.sig" \
      --include 'thorch-repo.gpg' \
      "${remote_dest}" "${meta_dir}" || die "failed fetching live metadata from ${remote_dest}"
  fi

  local base
  for base in "${repo_name}.db" "${repo_name}.files"; do
    [[ -f "${meta_dir}/${base}" && ! -L "${meta_dir}/${base}" ]] || return 1
    [[ -f "${meta_dir}/${base}.tar.gz" && ! -L "${meta_dir}/${base}.tar.gz" ]] || return 1
    cmp -s "${meta_dir}/${base}" "${meta_dir}/${base}.tar.gz" || return 1
    if [[ "${unsigned}" -eq 0 ]]; then
      [[ -f "${meta_dir}/${base}.sig" && ! -L "${meta_dir}/${base}.sig" ]] || return 1
      [[ -f "${meta_dir}/${base}.tar.gz.sig" && ! -L "${meta_dir}/${base}.tar.gz.sig" ]] || return 1
      cmp -s "${meta_dir}/${base}.sig" "${meta_dir}/${base}.tar.gz.sig" || return 1
      thorch_gpg_verify_strict "${verify_gnupg}" \
        "${meta_dir}/${base}.sig" "${meta_dir}/${base}" || return 1
    fi
  done

  if [[ "${unsigned}" -eq 0 ]]; then
    [[ -f "${meta_dir}/thorch-repo.gpg" && ! -L "${meta_dir}/thorch-repo.gpg" ]] || return 1
    cmp -s "${meta_dir}/thorch-repo.gpg" "${pubkey_src}" || return 1
  fi

  python3 - "${meta_dir}/${repo_name}.db" "${meta_dir}/${repo_name}.files" "${unsigned}" "${expected_pkgs[@]}" <<'PY'
import hashlib, pathlib, sys, tarfile

db_path = pathlib.Path(sys.argv[1])
files_path = pathlib.Path(sys.argv[2])
unsigned = int(sys.argv[3])
pkg_paths = [pathlib.Path(p) for p in sys.argv[4:]]

def parse_desc(text: str) -> dict[str, list[str]]:
    fields: dict[str, list[str]] = {}
    key = None
    for line in text.splitlines():
        if line.startswith("%") and line.endswith("%"):
            key = line.strip("%")
            fields[key] = []
        elif key and line.strip():
            fields[key].append(line.strip())
    return fields

try:
    db_entries: dict[str, tuple[str, str]] = {}
    with tarfile.open(db_path, "r:*") as tf:
        for member in tf.getmembers():
            if not member.isfile() or not member.name.endswith("/desc"):
                continue
            pkg_dir = member.name.rsplit("/", 1)[0]
            extracted = tf.extractfile(member)
            if extracted is None:
                sys.exit(1)
            fields = parse_desc(extracted.read().decode("utf-8", errors="replace"))
            fn = (fields.get("FILENAME") or [""])[0]
            sha = (fields.get("SHA256SUM") or [""])[0]
            pgpsig = (fields.get("PGPSIG") or [""])[0]
            if not fn or not sha:
                sys.exit(1)
            if unsigned == 0 and not pgpsig:
                sys.exit(1)
            db_entries[pkg_dir] = (fn, sha)

    files_dirs: set[str] = set()
    with tarfile.open(files_path, "r:*") as tf:
        for member in tf.getmembers():
            if member.isfile() and member.name.endswith("/desc"):
                files_dirs.add(member.name.rsplit("/", 1)[0])
except (OSError, tarfile.TarError):
    sys.exit(1)

if files_dirs != set(db_entries.keys()):
    sys.exit(1)

expected: set[tuple[str, str]] = set()
for p in pkg_paths:
    h = hashlib.sha256()
    with p.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    expected.add((p.name, h.hexdigest()))

if len(db_entries) != len(expected) or set(db_entries.values()) != expected:
    sys.exit(1)
PY
}

declare -a STAGED_SCOPES=()
declare -A SCOPE_STAGE_DIR=()
declare -A SCOPE_REPO_NAME=()
declare -A SCOPE_REMOTE_DEST=()

stage_one_scope() {
  local one_scope="$1"
  local seg repo_name stage_dir remote_dest
  if [[ "${one_scope}" == "shared" ]]; then
    seg="shared"
    repo_name="thorch-shared"
  else
    seg="${soc}"
    repo_name="thorch-${soc}"
  fi

  stage_dir="${build_dir}/repo-stage/${channel}/${seg}"
  rm -rf "${stage_dir}"
  install -d "${stage_dir}"

  # Resolve packages belonging to this scope from manifests/packages.json
  local -A scope_pkgs=()
  local p
  while IFS= read -r p; do
    [[ -n "${p}" ]] && scope_pkgs["${p}"]=1
  done < <(python3 "${manifest_cli}" --repo "${root}" scope "${one_scope}" --profile release)
  (( ${#scope_pkgs[@]} > 0 )) || die "no packages found for scope '${one_scope}'"

  # Mirror live remote into stage_dir (never swallowing transport/auth errors)
  local remote_exists=0
  if [[ "${serve}" -eq 0 ]]; then
    if [[ -n "${local_remote}" ]]; then
      remote_dest="${local_remote%/}/${channel}/${seg}"
      if [[ -d "${remote_dest}" ]]; then
        remote_exists=1
        rsync -a \
          --exclude="${repo_name}.db*" \
          --exclude="${repo_name}.files*" \
          --exclude='*.old*' \
          --exclude='*.lck' \
          "${remote_dest}/" "${stage_dir}/"
      elif [[ "${bootstrap}" -ne 1 ]]; then
        die "remote directory ${remote_dest} does not exist (pass --bootstrap for initial publish)"
      fi
    else
      remote_dest="${THORCH_REPO_RCLONE_REMOTE%/}/${channel}/${seg}"
      log "checking live ${remote_dest}"
      local existing_listing
      if ! existing_listing="$(rclone lsf --max-depth 1 "${remote_dest}" 2>&1)"; then
        # rclone on S3/R2 returns non-zero only on auth/transport error or missing bucket;
        # an empty prefix returns exit 0 with empty output. Never swallow transport errors.
        die "failed querying remote ${remote_dest}: ${existing_listing}"
      fi
      if [[ -z "${existing_listing}" ]]; then
        if [[ "${bootstrap}" -ne 1 ]]; then
          die "remote ${remote_dest} is empty (pass --bootstrap for first-ever publish)"
        fi
        log "remote ${remote_dest} is empty; initializing via --bootstrap"
      else
        remote_exists=1
        log "mirroring live ${remote_dest} -> ${stage_dir}"
        rclone sync \
          --exclude "${repo_name}.db*" \
          --exclude "${repo_name}.files*" \
          --exclude '*.old*' \
          --exclude '*.lck' \
          "${remote_dest}" "${stage_dir}"
      fi
    fi
  fi

  # Security check (anti-signing-oracle + strict allowlist): reject any stray
  # files, subdirectories, or orphan .sig files mirrored from remote, and verify
  # EVERY mirrored package against the committed public key + manifest scope.
  local -A live_by_id=()
  local -A live_versions=()
  local f triple pname pver parch id entry_name
  shopt -s nullglob
  for f in "${stage_dir}"/*; do
    entry_name="$(basename "${f}")"
    if [[ -d "${f}" || -L "${f}" ]]; then
      die "[${repo_name}] refusing unexpected directory/symlink mirrored from live remote: ${entry_name}"
    fi
    if [[ "${entry_name}" == "thorch-repo.gpg" ]]; then
      continue
    elif [[ "${entry_name}" == *.pkg.tar.*.sig ]]; then
      [[ -f "${f%.sig}" ]] || die "[${repo_name}] refusing orphan signature mirrored from live remote: ${entry_name}"
      continue
    elif [[ "${entry_name}" != *.pkg.tar.* ]]; then
      die "[${repo_name}] refusing unexpected stray file mirrored from live remote: ${entry_name}"
    fi
  done
  for f in "${stage_dir}"/*.pkg.tar.*; do
    [[ "${f}" == *.sig ]] && continue
    triple="$(pkginfo_triple "${f}")"
    [[ -n "${triple}" ]] || die "[${repo_name}] mirrored remote package has invalid .PKGINFO: $(basename "${f}")"
    IFS=$'\t' read -r pname pver parch <<< "${triple}"
    [[ -n "${scope_pkgs[${pname}]:-}" ]] || \
      die "[${repo_name}] refusing unexpected foreign package '${pname}' mirrored from live remote ($(basename "${f}"))"
    if [[ "${unsigned}" -eq 0 ]]; then
      verify_sig "${f}"
    fi
    id="${pname}|${pver}|${parch}"
    live_by_id["${id}"]="${f}"
    live_versions["${pname}"]+="${pver}"$'\t'"${f}"$'\n'
  done

  # Pick the newest local built package per pkgname in this scope
  local -A local_best_ver=()
  local -A local_best_file=()
  local -A local_best_arch=()
  for f in "${repo_dir}"/*.pkg.tar.*; do
    [[ "${f}" == *.sig ]] && continue
    triple="$(pkginfo_triple "${f}")"
    [[ -n "${triple}" ]] || continue
    IFS=$'\t' read -r pname pver parch <<< "${triple}"
    [[ -n "${scope_pkgs[${pname}]:-}" ]] || continue
    if [[ -z "${local_best_ver[${pname}]:-}" ]] ||
       (( $(vercmp "${pver}" "${local_best_ver[${pname}]}") > 0 )); then
      local_best_ver["${pname}"]="${pver}"
      local_best_file["${pname}"]="${f}"
      local_best_arch["${pname}"]="${parch}"
    fi
  done
  shopt -u nullglob

  # Reconcile local candidates against verified live packages.
  # Track newly staged local files explicitly so ONLY local builds are ever signed.
  local -A newly_staged=()
  local added=0 kept_live=0
  for pname in "${!local_best_file[@]}"; do
    pver="${local_best_ver[${pname}]}"
    parch="${local_best_arch[${pname}]}"
    f="${local_best_file[${pname}]}"
    id="${pname}|${pver}|${parch}"

    if [[ -n "${live_by_id[${id}]:-}" ]]; then
      log "[${repo_name}] unchanged: ${pname} ${pver} (preserving verified live bytes + signature)"
      kept_live=$((kept_live + 1))
      continue
    fi

    local live_newest="" lv lf
    if [[ -n "${live_versions[${pname}]:-}" ]]; then
      while IFS=$'\t' read -r lv lf; do
        [[ -n "${lv}" ]] || continue
        if [[ -z "${live_newest}" ]] || (( $(vercmp "${lv}" "${live_newest}") > 0 )); then
          live_newest="${lv}"
        fi
      done <<< "${live_versions[${pname}]}"
    fi
    if [[ -n "${live_newest}" ]]; then
      local cmp_rc
      cmp_rc="$(vercmp "${pver}" "${live_newest}")"
      if (( cmp_rc < 0 )); then
        warn "[${repo_name}] local ${pname} ${pver} is older than verified live ${live_newest}; keeping live"
        continue
      elif (( cmp_rc == 0 )); then
        die "[${repo_name}] local ${pname} ${pver} (${parch}) collides with live ${live_newest} of a different arch; bump pkgrel before changing arch"
      fi
    fi

    local dest_pkg="${stage_dir}/${f##*/}"
    cp -f "${f}" "${dest_pkg}"
    rm -f "${dest_pkg}.sig"
    newly_staged["${dest_pkg}"]=1
    log "[${repo_name}] staged: $(basename "${f}")"
    added=$((added + 1))
  done

  # Collect all packages in stage_dir, pick latest active version per pkgname,
  # and prune versions beyond (1 active + keep_previous grace versions).
  local -A all_by_name=()
  shopt -s nullglob
  for f in "${stage_dir}"/*.pkg.tar.*; do
    [[ "${f}" == *.sig ]] && continue
    triple="$(pkginfo_triple "${f}")"
    [[ -n "${triple}" ]] || continue
    IFS=$'\t' read -r pname pver parch <<< "${triple}"
    all_by_name["${pname}"]+="${pver}"$'\t'"${f}"$'\n'
  done
  shopt -u nullglob

  local -a active_pkgs=()
  local pruned=0
  for pname in $(printf '%s\n' "${!all_by_name[@]}" | sort); do
    local -a sorted_files=()
    mapfile -t sorted_files < <(
      python3 - "${all_by_name[${pname}]}" <<'PY'
import functools, subprocess, sys
entries = []
for line in sys.argv[1].splitlines():
    if not line.strip():
        continue
    ver, path = line.split("\t", 1)
    entries.append((ver, path))

def cmp_ver(a, b):
    rc = int(subprocess.check_output(["vercmp", a[0], b[0]], text=True).strip())
    return -rc

entries.sort(key=functools.cmp_to_key(cmp_ver))
for _, path in entries:
    print(path)
PY
    )
    (( ${#sorted_files[@]} > 0 )) || continue
    active_pkgs+=("${sorted_files[0]}")

    local max_keep=$((1 + keep_previous))
    local idx
    for (( idx=max_keep; idx<${#sorted_files[@]}; idx++ )); do
      rm -f "${sorted_files[$idx]}" "${sorted_files[$idx]}.sig"
      pruned=$((pruned + 1))
    done
  done

  (( ${#active_pkgs[@]} > 0 )) || die "[${repo_name}] no packages available to publish"

  # True no-op short-circuit: when zero new packages were staged, zero expired
  # versions were pruned, and live remote metadata (.db/.files/.sig/pubkey) already
  # matches active_pkgs with valid signatures, skip rebuilding, re-signing, and uploading.
  if [[ "${serve}" -eq 0 && "${remote_exists}" -eq 1 && "${added}" -eq 0 && "${pruned}" -eq 0 ]]; then
    if remote_metadata_is_current "${repo_name}" "${remote_dest}" "${active_pkgs[@]}"; then
      log "[${repo_name}] no changes (${#active_pkgs[@]} active package(s) already live & verified); skipping DB rebuild and upload"
      return 0
    fi
    log "[${repo_name}] live metadata missing, stale, or drifted despite 0 new packages; rebuilding DB"
  fi

  # Sign ONLY newly staged local packages (NEVER sign a file mirrored from remote),
  # and verify EVERY remaining package in stage_dir (active + kept grace versions).
  if [[ "${unsigned}" -eq 0 ]]; then
    local pkg
    for pkg in "${active_pkgs[@]}"; do
      if [[ -n "${newly_staged[${pkg}]:-}" ]]; then
        sign_file "${pkg}"
      fi
      verify_sig "${pkg}"
    done
    shopt -s nullglob
    for pkg in "${stage_dir}"/*.pkg.tar.*; do
      [[ "${pkg}" == *.sig ]] && continue
      verify_sig "${pkg}"
    done
    shopt -u nullglob
  fi

  # Build fresh repo DB & files index containing ONLY the active latest packages
  rm -f "${stage_dir}/${repo_name}".db* "${stage_dir}/${repo_name}".files*
  if [[ "${unsigned}" -eq 0 ]]; then
    ( cd "${stage_dir}" && repo-add --include-sigs -q "${repo_name}.db.tar.gz" "${active_pkgs[@]}" )
    sign_file "${stage_dir}/${repo_name}.db.tar.gz"
    sign_file "${stage_dir}/${repo_name}.files.tar.gz"
    ln -sfn "${repo_name}.db.tar.gz.sig" "${stage_dir}/${repo_name}.db.sig"
    ln -sfn "${repo_name}.files.tar.gz.sig" "${stage_dir}/${repo_name}.files.sig"
    rm -f "${stage_dir}/${repo_name}".*.old*
    cp -f "${pubkey_src}" "${stage_dir}/thorch-repo.gpg"

    verify_sig "${stage_dir}/${repo_name}.db.tar.gz"
    verify_sig "${stage_dir}/${repo_name}.files.tar.gz"
    log "[${repo_name}] signed & verified ${#active_pkgs[@]} active package(s) (${added} new, ${kept_live} preserved)"
  else
    ( cd "${stage_dir}" && repo-add -q "${repo_name}.db.tar.gz" "${active_pkgs[@]}" )
    rm -f "${stage_dir}/${repo_name}".*.old*
    warn "[${repo_name}] built UNSIGNED database for LAN testing (${#active_pkgs[@]} package(s))"
  fi

  STAGED_SCOPES+=("${one_scope}")
  SCOPE_STAGE_DIR["${one_scope}"]="${stage_dir}"
  SCOPE_REPO_NAME["${one_scope}"]="${repo_name}"
  SCOPE_REMOTE_DEST["${one_scope}"]="${remote_dest:-}"
}

# Stage & cryptographically verify ALL requested scopes before uploading any byte
if [[ "${scope}" == "all" ]]; then
  stage_one_scope shared
  stage_one_scope soc
else
  stage_one_scope "${scope}"
fi

if [[ "${serve}" -eq 1 ]]; then
  serve_root="${build_dir}/repo-stage/${channel}"
  log "serving ${serve_root} on http://0.0.0.0:8000 (Ctrl-C to stop)"
  log "  [thorch-${soc}]   Server = http://<host-ip>:8000/${soc}"
  log "  [thorch-shared]   Server = http://<host-ip>:8000/shared"
  exec python3 -m http.server 8000 --directory "${serve_root}"
fi

if [[ "${dry_run}" -eq 1 ]]; then
  exit 0
fi

if (( ${#STAGED_SCOPES[@]} == 0 )); then
  log "all requested scopes are already up to date on remote; nothing to upload"
  exit 0
fi

# Cross-scope atomic 3-phase upload:
#   Phase 1: Upload immutable packages+sigs for ALL scopes first
#   Phase 2: Upload mutable DBs+sigs+pubkey for ALL scopes next
#   Phase 3: Prune expired packages beyond keep-previous for ALL scopes last
# Use --checksum (-c) so fixed-size Ed25519 .sig updates within the same second
# are never skipped by mtime+size heuristics.
for s in "${STAGED_SCOPES[@]}"; do
  stage_dir="${SCOPE_STAGE_DIR[${s}]}"
  repo_name="${SCOPE_REPO_NAME[${s}]}"
  remote_dest="${SCOPE_REMOTE_DEST[${s}]}"
  if [[ -n "${local_remote}" ]]; then
    install -d "${remote_dest}"
    rsync -ac --include='*.pkg.tar.*' --exclude='*' "${stage_dir}/" "${remote_dest}/"
  else
    log "[${repo_name}] uploading packages+sigs -> ${remote_dest}"
    rclone copy \
      --checksum \
      --filter '- *.old*' \
      --filter '+ *.pkg.tar.*' \
      --filter '- *' \
      --header-upload 'Cache-Control: public, max-age=31536000, immutable' \
      "${stage_dir}" "${remote_dest}"
  fi
done

for s in "${STAGED_SCOPES[@]}"; do
  stage_dir="${SCOPE_STAGE_DIR[${s}]}"
  repo_name="${SCOPE_REPO_NAME[${s}]}"
  remote_dest="${SCOPE_REMOTE_DEST[${s}]}"
  if [[ -n "${local_remote}" ]]; then
    rsync -acL \
      --include="${repo_name}.db" \
      --include="${repo_name}.db.sig" \
      --include="${repo_name}.db.tar.gz" \
      --include="${repo_name}.db.tar.gz.sig" \
      --include="${repo_name}.files" \
      --include="${repo_name}.files.sig" \
      --include="${repo_name}.files.tar.gz" \
      --include="${repo_name}.files.tar.gz.sig" \
      --include='thorch-repo.gpg' \
      --exclude='*' \
      "${stage_dir}/" "${remote_dest}/"
  else
    log "[${repo_name}] uploading signed repo metadata -> ${remote_dest}"
    rclone copy -L \
      --checksum \
      --include "${repo_name}.db" \
      --include "${repo_name}.db.sig" \
      --include "${repo_name}.db.tar.gz" \
      --include "${repo_name}.db.tar.gz.sig" \
      --include "${repo_name}.files" \
      --include "${repo_name}.files.sig" \
      --include "${repo_name}.files.tar.gz" \
      --include "${repo_name}.files.tar.gz.sig" \
      --include 'thorch-repo.gpg' \
      --header-upload 'Cache-Control: no-cache, max-age=0, must-revalidate' \
      "${stage_dir}" "${remote_dest}"
  fi
done

for s in "${STAGED_SCOPES[@]}"; do
  stage_dir="${SCOPE_STAGE_DIR[${s}]}"
  repo_name="${SCOPE_REPO_NAME[${s}]}"
  remote_dest="${SCOPE_REMOTE_DEST[${s}]}"
  if [[ -n "${local_remote}" ]]; then
    rsync -acL --delete --exclude='*.old*' --exclude='*.lck' "${stage_dir}/" "${remote_dest}/"
    log "[${repo_name}] published to local remote ${remote_dest}"
  else
    log "[${repo_name}] pruning expired packages beyond keep-previous=${keep_previous}"
    rclone sync -L --checksum --exclude '*.old*' --exclude '*.lck' "${stage_dir}" "${remote_dest}"
    log "[${repo_name}] published to ${remote_dest}"
  fi
done
