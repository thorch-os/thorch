#!/usr/bin/env bash
# snapshot-base.sh — harvest a verified, GPG-signed frozen Arch Linux ARM base
# repository ([thorch-base]) from built Thorch roots, Thorch build dependencies,
# and config/base-extras.list.
#
# Security & ABI invariants:
#   - Validates %FILENAME% against strict basename regex (zero path traversal)
#     and downloads into temp files before SHA-256 + GPG verification.
#   - Verifies BOTH sync-db %SHA256SUM% AND upstream ALARM .sig against a full
#     pacman-key populated archlinuxarm keyring (enforcing -trusted & -revoked,
#     requiring VALIDSIG + TRUST_FULL/TRUST_ULTIMATE with no REVKEYSIG/EXPKEYSIG)
#     BEFORE signing any mirrored package with Thorch's key.
#   - Includes all non-Thorch depends/makedepends/checkdepends + distcc so
#     subsequent package builds against THORCH_BASE_SNAPSHOT succeed cleanly.
#   - Publishes into immutable versioned paths (base/snapshots/<id>/); advance
#     live base/<channel>/ only via --promote-channel after full verification.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${script_dir}/lib/common.sh"
load_thorch_config

usage() {
  cat >&2 <<'EOF'
usage:
  scripts/snapshot-base.sh [--snapshot <YYYYMMDD[.N]>] [--harvest-dir <dir>] [--stamp] [--dry-run]
  scripts/snapshot-base.sh --promote-channel <nightly|stable> --snapshot <YYYYMMDD[.N]>
EOF
}

snapshot_id=""
harvest_dir=""
promote_channel=""
stamp=0
dry_run=0

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --snapshot)
      [[ "$#" -ge 2 ]] || die "--snapshot requires an ID (e.g. 20261212.1)"
      snapshot_id="$2"
      shift 2
      ;;
    --harvest-dir)
      [[ "$#" -ge 2 ]] || die "--harvest-dir requires a directory"
      harvest_dir="$2"
      shift 2
      ;;
    --promote-channel)
      [[ "$#" -ge 2 ]] || die "--promote-channel requires nightly or stable"
      promote_channel="$2"
      shift 2
      ;;
    --stamp)
      stamp=1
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

root="$(repo_root)"
build_dir="$(resolve_thorch_build_dir "${root}" "${THORCH_BUILD_DIR}")"

if [[ -n "${promote_channel}" ]]; then
  case "${promote_channel}" in
    nightly|stable) ;;
    *) die "invalid --promote-channel: ${promote_channel}" ;;
  esac
  [[ -n "${snapshot_id}" ]] || die "--promote-channel requires --snapshot <id>"
  [[ "${snapshot_id}" =~ ^[0-9]{8}(\.[0-9]+)?$ ]] || die "invalid snapshot ID: ${snapshot_id}"
  require_cmd rclone gpg python3 sha256sum
  [[ -n "${THORCH_BASE_RCLONE_REMOTE:-}" ]] || die "THORCH_BASE_RCLONE_REMOTE is unset"

  src="${THORCH_BASE_RCLONE_REMOTE%/}/snapshots/${snapshot_id}"
  dst="${THORCH_BASE_RCLONE_REMOTE%/}/${promote_channel}"
  tmp_verify="$(mktemp -d)"
  trap 'rm -rf "${tmp_verify}"' EXIT

  log "downloading & verifying immutable snapshot ${src} before promoting -> ${dst}"
  stage_promote="${tmp_verify}/stage"
  mkdir -p "${stage_promote}"
  rclone sync --exclude '*.old*' --exclude '*.lck' "${src}" "${stage_promote}"

  pubkey="$(thorch_repo_pubkey_path "${root}")"
  [[ -f "${pubkey}" ]] || die "missing public key ${pubkey}"
  GNUPGHOME="${tmp_verify}/gnupg"
  mkdir -p -m 0700 "${GNUPGHOME}"
  export GNUPGHOME
  gpg --batch --quiet --import "${pubkey}"

  # Verify BOTH dereferenced .db/.files AND .db.tar.gz/.files.tar.gz + byte equality
  for base in thorch-base.db thorch-base.files; do
    [[ -f "${stage_promote}/${base}" && -f "${stage_promote}/${base}.sig" ]] || \
      die "missing ${base} or ${base}.sig in ${src}"
    [[ -f "${stage_promote}/${base}.tar.gz" && -f "${stage_promote}/${base}.tar.gz.sig" ]] || \
      die "missing ${base}.tar.gz or ${base}.tar.gz.sig in ${src}"
    cmp -s "${stage_promote}/${base}" "${stage_promote}/${base}.tar.gz" || \
      die "${base} and ${base}.tar.gz bytes differ in ${src}"
    cmp -s "${stage_promote}/${base}.sig" "${stage_promote}/${base}.tar.gz.sig" || \
      die "${base}.sig and ${base}.tar.gz.sig bytes differ in ${src}"
    gpg --batch --verify "${stage_promote}/${base}.sig" "${stage_promote}/${base}" >/dev/null 2>&1 || \
      die "snapshot ${snapshot_id} ${base} signature verification failed"
  done

  [[ -f "${stage_promote}/thorch-repo.gpg" ]] && cmp -s "${stage_promote}/thorch-repo.gpg" "${pubkey}" || \
    die "snapshot ${snapshot_id} thorch-repo.gpg missing or drifted from ${pubkey}"

  # Verify every package referenced in thorch-base.db AND reject any extraneous
  # unreferenced *.pkg.tar.* files in the snapshot directory.
  python3 - "${stage_promote}" "${stage_promote}/thorch-base.db" <<'PY'
import hashlib, pathlib, re, subprocess, sys, tarfile

stage = pathlib.Path(sys.argv[1])
db = pathlib.Path(sys.argv[2])
fn_re = re.compile(r"^[A-Za-z0-9@._+:-]+\.pkg\.tar\.[A-Za-z0-9]+$")
sha_re = re.compile(r"^[0-9a-f]{64}$")

expected_fns = set()
with tarfile.open(db, "r:*") as tf:
    for m in tf.getmembers():
        if not m.name.endswith("/desc"):
            continue
        text = tf.extractfile(m).read().decode("utf-8", errors="replace")
        sec = None
        fields = {}
        for line in text.splitlines():
            if line.startswith("%") and line.endswith("%"):
                sec = line.strip("%")
                fields.setdefault(sec, [])
            elif sec and line.strip():
                fields[sec].append(line.strip())
        fn = (fields.get("FILENAME") or [""])[0]
        sha = (fields.get("SHA256SUM") or [""])[0]
        if not fn_re.fullmatch(fn) or not sha_re.fullmatch(sha):
            raise SystemExit(f"invalid FILENAME or SHA256SUM in thorch-base.db: {fn!r} / {sha!r}")
        pkg = stage / fn
        sig = stage / f"{fn}.sig"
        if not pkg.is_file() or not sig.is_file():
            raise SystemExit(f"missing package or sig referenced by thorch-base.db: {fn}")
        digest = hashlib.sha256()
        with pkg.open("rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                digest.update(chunk)
        if digest.hexdigest() != sha:
            raise SystemExit(f"SHA-256 mismatch for {fn}")
        subprocess.run(["gpg", "--batch", "--verify", str(sig), str(pkg)], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        expected_fns.add(fn)
if not expected_fns:
    raise SystemExit("thorch-base.db contains 0 packages")
for pkg in sorted(stage.glob("*.pkg.tar.*")):
    if pkg.name.endswith(".sig"):
        continue
    if pkg.name not in expected_fns:
        raise SystemExit(f"unreferenced extraneous package in snapshot directory: {pkg.name}")
print(f"Verified {len(expected_fns)} packages in thorch-base snapshot")
PY

  log "promoting verified ${src} -> ${dst} (packages first, DB last)"
  rclone copy --checksum --filter '- *.old*' --filter '+ *.pkg.tar.*' --filter '- *' \
    --header-upload 'Cache-Control: public, max-age=31536000, immutable' \
    "${stage_promote}" "${dst}"
  rclone copy -L --checksum \
    --include 'thorch-base.db' --include 'thorch-base.db.sig' \
    --include 'thorch-base.db.tar.gz' --include 'thorch-base.db.tar.gz.sig' \
    --include 'thorch-base.files' --include 'thorch-base.files.sig' \
    --include 'thorch-base.files.tar.gz' --include 'thorch-base.files.tar.gz.sig' \
    --include 'thorch-repo.gpg' \
    --header-upload 'Cache-Control: no-cache, max-age=0, must-revalidate' \
    "${stage_promote}" "${dst}"
  rclone sync -L --checksum --exclude '*.old*' --exclude '*.lck' "${stage_promote}" "${dst}"
  log "promoted [thorch-base] snapshot ${snapshot_id} -> ${dst}"
  exit 0
fi

if [[ -z "${snapshot_id}" ]]; then
  snapshot_id="$(date -u +%Y%m%d).1"
fi
[[ "${snapshot_id}" =~ ^[0-9]{8}(\.[0-9]+)?$ ]] || die "invalid snapshot ID: ${snapshot_id}"

require_root
require_cmd bsdtar curl gpg makepkg pacman-key python3 repo-add runuser sha256sum
if [[ "${dry_run}" -eq 0 ]]; then
  require_cmd rclone
  [[ -n "${THORCH_BASE_RCLONE_REMOTE:-}" ]] || die "THORCH_BASE_RCLONE_REMOTE is unset"
fi
[[ -n "${THORCH_REPO_GPG_KEY:-}" ]] || die "THORCH_REPO_GPG_KEY must be set to sign [thorch-base]"

if [[ -n "${harvest_dir}" ]]; then
  image_rootfs="${harvest_dir}/image-rootfs"
  pkg_base_root="${harvest_dir}/pkg-base-root"
else
  image_rootfs="${build_dir}/image-rootfs"
  pkg_base_root="${build_dir}/pkg-base-root"
fi
[[ -d "${image_rootfs}/var/lib/pacman/local" ]] || die "missing ${image_rootfs}/var/lib/pacman/local (run make build first)"

sources=("${image_rootfs}")
[[ -d "${pkg_base_root}/var/lib/pacman/local" ]] && sources+=("${pkg_base_root}")

extras_file="${root}/config/base-extras.list"
[[ -f "${extras_file}" ]] || die "missing ${extras_file}"

stage_dir="${build_dir}/base-snapshot/${snapshot_id}"
rm -rf "${stage_dir}"
install -d "${stage_dir}"

tmp_work="$(mktemp -d)"
chmod 0755 "${tmp_work}"
passphrase_tmp=""
cleanup() {
  rm -rf "${tmp_work}"
  if [[ -n "${passphrase_tmp}" ]]; then
    rm -f "${passphrase_tmp}"
  fi
}
trap cleanup EXIT

# Collect Thorch-owned package names + all declared depends/makedepends/checkdepends
# so rebuilding Thorch packages against this frozen [thorch-base] always succeeds.
# makepkg refuses root even for --printsrcinfo, so copy PKGBUILD into a 0755 dir
# and drop privileges via runuser (works both in Docker and under host sudo).
srcinfo_user="${SUDO_USER:-nobody}"
[[ "${srcinfo_user}" != "root" ]] || srcinfo_user="nobody"
manifest_pkgs="$(python3 "${script_dir}/package-manifest.py" --repo "${root}" profile build --format csv)"
build_deps_file="${tmp_work}/build-deps.list"
: > "${build_deps_file}"
printf 'distcc\n' >> "${build_deps_file}"
while IFS= read -r pkg_name; do
  [[ -n "${pkg_name}" ]] || continue
  pkg_dir="$(python3 "${script_dir}/package-manifest.py" --repo "${root}" inputs "${pkg_name}" | head -n1)"
  srcinfo_file="${tmp_work}/${pkg_name}.SRCINFO"
  pkg_tmp="${tmp_work}/srcinfo-${pkg_name}"
  mkdir -p "${pkg_tmp}"
  cp -f "${root}/${pkg_dir}/PKGBUILD" "${pkg_tmp}/PKGBUILD"
  chmod 0755 "${pkg_tmp}"
  chmod 0644 "${pkg_tmp}/PKGBUILD"
  runuser -u "${srcinfo_user}" -- env HOME=/tmp bash -c 'cd "$1" && makepkg --printsrcinfo' _ "${pkg_tmp}" > "${srcinfo_file}"
  rm -rf "${pkg_tmp}"
  python3 "${script_dir}/package-manifest.py" --repo "${root}" dependencies \
    --srcinfo "${srcinfo_file}" --arch aarch64 >> "${build_deps_file}"
done < <(python3 "${script_dir}/package-manifest.py" --repo "${root}" profile build)
sort -u -o "${build_deps_file}" "${build_deps_file}"

# Resolve exact ALARM package filenames, repos, and SHA-256 sums via Python
plan_tsv="${tmp_work}/plan.tsv"
python3 - "${manifest_pkgs}" "${extras_file}" "${build_deps_file}" "${plan_tsv}" "${sources[@]}" <<'PY'
import pathlib, re, sys, tarfile

thorch_pkgs = set(filter(None, sys.argv[1].split(",")))
extras_path = pathlib.Path(sys.argv[2])
build_deps_path = pathlib.Path(sys.argv[3])
plan_out = pathlib.Path(sys.argv[4])
sources = [pathlib.Path(p) for p in sys.argv[5:]]

fn_re = re.compile(r"^[A-Za-z0-9@._+:-]+\.pkg\.tar\.[A-Za-z0-9]+$")
sha_re = re.compile(r"^[0-9a-f]{64}$")

extras = []
for raw in extras_path.read_text(encoding="utf-8").splitlines():
    line = raw.split("#", 1)[0].strip()
    if line:
        extras.append(line)
for raw in build_deps_path.read_text(encoding="utf-8").splitlines():
    line = raw.strip()
    if line and line not in thorch_pkgs and not line.startswith("thorch-") and line != "linux-thorch":
        extras.append(line)

# 1. Union of installed packages across build roots (excluding Thorch packages)
want = {}
want_src = {}
conflicts = []
for src in sources:
    local_dir = src / "var/lib/pacman/local"
    for entry in sorted(local_dir.iterdir()):
        if not entry.is_dir() or entry.name == "ALPM_DB_VERSION":
            continue
        parts = entry.name.rsplit("-", 2)
        if len(parts) != 3:
            continue
        name, ver = parts[0], f"{parts[1]}-{parts[2]}"
        if name in thorch_pkgs:
            continue
        if name in want and want[name] != ver:
            conflicts.append(f"  {name}: {want[name]} ({want_src[name]}) vs {ver} ({src.name})")
            continue
        want[name] = ver
        want_src[name] = src.name

if conflicts:
    sys.stderr.write("error: version conflicts between harvest roots:\n" + "\n".join(conflicts) + "\n")
    sys.exit(1)

# 2. Parse ALARM sync DBs (core, extra, alarm, aur) for %FILENAME%, %SHA256SUM%, %DEPENDS%, %PROVIDES%
by_name_ver = {}
repo_latest = {}
provides = {}
deps_map = {}

for src in sources:
    sync_dir = src / "var/lib/pacman/sync"
    for repo in ("core", "extra", "alarm", "aur"):
        db_path = sync_dir / f"{repo}.db"
        if not db_path.is_file():
            continue
        with tarfile.open(db_path, "r:*") as tf:
            for member in tf.getmembers():
                if not member.name.endswith("/desc"):
                    continue
                fobj = tf.extractfile(member)
                if fobj is None:
                    continue
                text = fobj.read().decode("utf-8", errors="replace")
                sec = None
                fields = {}
                for line in text.splitlines():
                    if line.startswith("%") and line.endswith("%"):
                        sec = line.strip("%")
                        fields.setdefault(sec, [])
                    elif sec and line.strip():
                        fields[sec].append(line.strip())
                name = (fields.get("NAME") or [""])[0]
                ver = (fields.get("VERSION") or [""])[0]
                fn = (fields.get("FILENAME") or [""])[0]
                sha = (fields.get("SHA256SUM") or [""])[0]
                if not (name and ver and fn and sha):
                    continue
                if not fn_re.fullmatch(fn) or not sha_re.fullmatch(sha):
                    raise SystemExit(f"error: unsafe FILENAME or SHA256SUM in {repo}.db for {name}: {fn!r}")
                by_name_ver.setdefault((name, ver), (repo, fn, sha))
                repo_latest.setdefault(name, (ver, repo, fn, sha))
                deps_map.setdefault(name, [re.split(r"[<>=]", d, 1)[0] for d in fields.get("DEPENDS", [])])
                provides.setdefault(name, name)
                for prov in fields.get("PROVIDES", []):
                    provides.setdefault(re.split(r"[<>=]", prov, 1)[0], name)

# 3. Expand transitive dependencies of extras + build dependencies
explicit_extras = set(extras)
queue = list(dict.fromkeys(extras))
seen = set(want.keys()) | set(thorch_pkgs)
while queue:
    item = queue.pop(0)
    pkg = item if item in repo_latest else provides.get(item)
    if not pkg or pkg not in repo_latest:
        if item in explicit_extras and item not in thorch_pkgs:
            sys.stderr.write(f"warning: extra/build package '{item}' not found in ALARM sync DBs; skipping\n")
        continue
    if pkg in seen or pkg in thorch_pkgs:
        continue
    seen.add(pkg)
    want[pkg] = repo_latest[pkg][0]
    for dep in deps_map.get(pkg, []):
        if dep not in seen:
            queue.append(dep)

missing = []
rows = []
for name in sorted(want):
    ver = want[name]
    rec = by_name_ver.get((name, ver))
    if rec is None:
        missing.append(f"  {name} {ver}")
        continue
    repo, fn, sha = rec
    rows.append(f"{name}\t{ver}\t{repo}\t{fn}\t{sha}\n")

if missing:
    sys.stderr.write("error: packages missing from sync DBs:\n" + "\n".join(missing) + "\n")
    sys.exit(1)

plan_out.write_text("".join(rows), encoding="utf-8")
print(f"Resolved {len(rows)} ALARM packages (runtime + build deps + extras) for [thorch-base]")
PY

# Set up a full pacman-key populated ALARM keyring (enforcing -trusted & -revoked!)
alarm_gnupg="${tmp_work}/alarm-gnupg"
alarm_keyrings_dir=""
for cand in \
  "${image_rootfs}/usr/share/pacman/keyrings" \
  /usr/share/pacman/keyrings; do
  if [[ -f "${cand}/archlinuxarm.gpg" ]]; then
    alarm_keyrings_dir="${cand}"
    break
  fi
done
[[ -n "${alarm_keyrings_dir}" ]] || die "unable to find archlinuxarm.gpg keyring directory for upstream signature verification"
mkdir -p -m 0700 "${alarm_gnupg}"
pacman-key --gpgdir "${alarm_gnupg}" --init >/dev/null 2>&1
pacman-key --gpgdir "${alarm_gnupg}" --populate-from "${alarm_keyrings_dir}" --populate archlinuxarm >/dev/null 2>&1 || \
  die "failed populating isolated archlinuxarm keyring from ${alarm_keyrings_dir}"

gpg_sign_args=(gpg --batch --yes --pinentry-mode loopback --detach-sign --no-armor -u "${THORCH_REPO_GPG_KEY}")
if [[ -n "${THORCH_REPO_GPG_PASSPHRASE_FILE:-}" ]]; then
  gpg_sign_args+=(--passphrase-file "${THORCH_REPO_GPG_PASSPHRASE_FILE}")
elif [[ -n "${THORCH_REPO_GPG_PASSPHRASE:-}" ]]; then
  passphrase_tmp="$(mktemp)"
  chmod 0600 "${passphrase_tmp}"
  printf '%s\n' "${THORCH_REPO_GPG_PASSPHRASE}" > "${passphrase_tmp}"
  gpg_sign_args+=(--passphrase-file "${passphrase_tmp}")
fi

mirror="${ALARM_MIRROR%/}/aarch64"
lock_lines="# thorch-base snapshot ${snapshot_id}"$'\n'
pkg_files=()

while IFS=$'\t' read -r name ver repo fn sha; do
  [[ "${fn}" =~ ^[A-Za-z0-9@._+:-]+\.pkg\.tar\.[A-Za-z0-9]+$ ]] || die "unsafe package filename: ${fn}"
  [[ "${sha}" =~ ^[0-9a-f]{64}$ ]] || die "invalid sha256 for ${fn}: ${sha}"

  dest="${stage_dir}/${fn}"
  tmp_dl="${tmp_work}/dl-${fn}"
  upstream_sig="${tmp_work}/sig-${fn}.sig"
  url="${mirror}/${repo}/${fn}"

  curl -fsSL --retry 3 -o "${tmp_dl}" "${url}" || die "failed downloading ${url}"
  actual_sha="$(sha256sum "${tmp_dl}" | awk '{print $1}')"
  [[ "${actual_sha}" == "${sha}" ]] || die "SHA-256 mismatch for ${fn}: got ${actual_sha}, expected ${sha}"

  # Verify upstream ALARM signature with full trust & revocation checks BEFORE signing!
  curl -fsSL --retry 3 -o "${upstream_sig}" "${url}.sig" || \
    die "missing upstream ALARM signature for ${fn}"
  gpg_status="$(GNUPGHOME="${alarm_gnupg}" gpg --batch --status-fd 1 --verify "${upstream_sig}" "${tmp_dl}" 2>/dev/null || true)"
  if ! grep -q '^\[GNUPG:\] VALIDSIG ' <<<"${gpg_status}" ||
     ! grep -Eq '^\[GNUPG:\] TRUST_(FULL|ULTIMATE)' <<<"${gpg_status}" ||
     grep -Eq '^\[GNUPG:\] (REVKEYSIG|EXPKEYSIG|BADSIG)' <<<"${gpg_status}"; then
    die "upstream ALARM GPG signature/trust verification FAILED for ${fn}"
  fi

  mv -f "${tmp_dl}" "${dest}"
  rm -f "${upstream_sig}"

  # Sign verified package with Thorch signing subkey
  "${gpg_sign_args[@]}" "${dest}" || die "failed signing ${fn} with Thorch key"
  [[ -s "${dest}.sig" ]] || die "missing Thorch signature for ${fn}"

  pkg_files+=("${dest}")
  lock_lines+="${name} ${ver} ${sha}"$'\n'
done < "${plan_tsv}"

log "building signed thorch-base database (${#pkg_files[@]} packages)"
( cd "${stage_dir}" && repo-add --include-sigs -q thorch-base.db.tar.gz "${pkg_files[@]}" )
"${gpg_sign_args[@]}" "${stage_dir}/thorch-base.db.tar.gz"
"${gpg_sign_args[@]}" "${stage_dir}/thorch-base.files.tar.gz"
ln -sfn thorch-base.db.tar.gz.sig "${stage_dir}/thorch-base.db.sig"
ln -sfn thorch-base.files.tar.gz.sig "${stage_dir}/thorch-base.files.sig"
rm -f "${stage_dir}/thorch-base".*.old*

pubkey="$(thorch_repo_pubkey_path "${root}")"
[[ -f "${pubkey}" ]] || die "missing public key ${pubkey}"
cp -f "${pubkey}" "${stage_dir}/thorch-repo.gpg"

verify_gnupg="${tmp_work}/verify-gnupg"
mkdir -p -m 0700 "${verify_gnupg}"
GNUPGHOME="${verify_gnupg}" gpg --batch --quiet --import "${pubkey}"
GNUPGHOME="${verify_gnupg}" gpg --batch --verify "${stage_dir}/thorch-base.db.tar.gz.sig" "${stage_dir}/thorch-base.db.tar.gz" >/dev/null 2>&1 || \
  die "thorch-base.db.tar.gz signature self-check failed"
GNUPGHOME="${verify_gnupg}" gpg --batch --verify "${stage_dir}/thorch-base.files.tar.gz.sig" "${stage_dir}/thorch-base.files.tar.gz" >/dev/null 2>&1 || \
  die "thorch-base.files.tar.gz signature self-check failed"

if [[ "${stamp}" -eq 1 ]]; then
  printf '%s' "${lock_lines}" > "${root}/packages/thorch-base-lock/thorch-base.lock"
  sed -i -E "s/^pkgver=.*/pkgver=${snapshot_id}/" "${root}/packages/thorch-base-lock/PKGBUILD"
  python3 - "${root}/config/thorch.conf" "${snapshot_id}" <<'PY'
import pathlib, re, sys
path = pathlib.Path(sys.argv[1])
snap = sys.argv[2]
text = path.read_text(encoding="utf-8")
new_text, count = re.subn(
    r'(?m)^THORCH_BASE_SNAPSHOT="\$\{THORCH_BASE_SNAPSHOT:?-[^}]*\}"$',
    f'THORCH_BASE_SNAPSHOT="${{THORCH_BASE_SNAPSHOT-{snap}}}"',
    text,
)
if count != 1:
    raise SystemExit(f"expected to update exactly 1 THORCH_BASE_SNAPSHOT line in {path}, matched {count}")
path.write_text(new_text, encoding="utf-8")
PY
  log "stamped packages/thorch-base-lock (pkgver=${snapshot_id}) and config/thorch.conf"
fi

if [[ "${dry_run}" -eq 1 ]]; then
  log "dry-run complete; immutable base staged at ${stage_dir}"
  exit 0
fi

dest_remote="${THORCH_BASE_RCLONE_REMOTE%/}/snapshots/${snapshot_id}"
log "uploading immutable snapshot -> ${dest_remote}"
rclone copy --checksum --filter '- *.old*' --filter '+ *.pkg.tar.*' --filter '- *' \
  --header-upload 'Cache-Control: public, max-age=31536000, immutable' \
  "${stage_dir}" "${dest_remote}"
rclone copy -L --checksum \
  --include 'thorch-base.db' --include 'thorch-base.db.sig' \
  --include 'thorch-base.db.tar.gz' --include 'thorch-base.db.tar.gz.sig' \
  --include 'thorch-base.files' --include 'thorch-base.files.sig' \
  --include 'thorch-base.files.tar.gz' --include 'thorch-base.files.tar.gz.sig' \
  --include 'thorch-repo.gpg' \
  --header-upload 'Cache-Control: no-cache, max-age=0, must-revalidate' \
  "${stage_dir}" "${dest_remote}"

rootfs_tar="${build_dir}/cache/ArchLinuxARM-aarch64-latest.tar.gz"
if [[ -f "${rootfs_tar}" ]]; then
  tar_copy="${tmp_work}/ArchLinuxARM-aarch64-${snapshot_id}.tar.gz"
  cp -f "${rootfs_tar}" "${tar_copy}"
  sha256sum "${tar_copy}" | awk '{print $1 "  ArchLinuxARM-aarch64-'"${snapshot_id}"'.tar.gz"}' > "${tar_copy}.sha256"
  rclone copy "${tar_copy}" "${THORCH_BASE_RCLONE_REMOTE%/}/tarballs"
  rclone copy "${tar_copy}.sha256" "${THORCH_BASE_RCLONE_REMOTE%/}/tarballs"
fi

log "immutable base snapshot published at ${dest_remote}"
log "next: rebuild all Thorch packages against THORCH_BASE_SNAPSHOT=${snapshot_id}, then run:"
log "  ./scripts/snapshot-base.sh --promote-channel nightly --snapshot ${snapshot_id}"
