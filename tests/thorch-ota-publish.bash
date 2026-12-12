#!/usr/bin/env bash
# End-to-end test for scripts/publish-repo.sh:
#   - Generates an ephemeral Ed25519 master + signing subkey (sec# master stripped)
#   - Tests initial --bootstrap publish across both shared and soc scopes
#   - Includes an epoch=1 package (thorch-kwin-1:6.8.4-6-aarch64.pkg.tar.zst)
#   - Proves identical pkgver-pkgrel keeps live bytes & signature untouched
#   - Proves bumped pkgrel swaps in new bytes, re-signs DB, and retains 1 previous
#     version (--keep-previous 1) while indexing only the newest in .db
#   - Proves DB symlinks are dereferenced into regular files on remote
#   - Proves every signature verifies cleanly against the public key
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
publish="${root}/scripts/publish-repo.sh"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

# Verify thorch-keyring matches config/thorch-repo.gpg, carries full trust (:5:),
# and thorch-revoked contains ONLY bare 40-char fingerprints (no '#' comments that break pacman-key).
cmp -s "${root}/config/thorch-repo.gpg" "${root}/packages/thorch-keyring/thorch.gpg" ||
  fail "packages/thorch-keyring/thorch.gpg drifted from config/thorch-repo.gpg"
grep -Eq '^[0-9A-F]{40}:5:$' "${root}/packages/thorch-keyring/thorch-trusted" ||
  fail "packages/thorch-keyring/thorch-trusted must grant full ownertrust (:5:) to the primary key"
if grep -Evq '^[0-9A-F]{40}$' "${root}/packages/thorch-keyring/thorch-revoked"; then
  fail "packages/thorch-keyring/thorch-revoked must contain only bare 40-char fingerprints (no comments/blank lines)"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

gnupg_gen="${tmp}/gnupg-gen"
gnupg_ci="${tmp}/gnupg-ci"
gnupg_ver="${tmp}/gnupg-ver"
mkdir -p -m 0700 "${gnupg_gen}" "${gnupg_ci}" "${gnupg_ver}"

pass_file="${tmp}/pass"
printf 'test-ci-passphrase\n' > "${pass_file}"
chmod 0600 "${pass_file}"

# Generate ephemeral master (cert) + signing subkey (sign)
GNUPGHOME="${gnupg_gen}" gpg --batch --pinentry-mode loopback \
  --passphrase-file "${pass_file}" \
  --quick-generate-key "Thorch Test <test@thorch.org>" ed25519 cert never >/dev/null 2>&1
master_fpr="$(GNUPGHOME="${gnupg_gen}" gpg --batch --with-colons --list-secret-keys | awk -F: '$1=="fpr"{print $10; exit}')"
GNUPGHOME="${gnupg_gen}" gpg --batch --pinentry-mode loopback \
  --passphrase-file "${pass_file}" \
  --quick-add-key "${master_fpr}" ed25519 sign 1y >/dev/null 2>&1
subkey_fpr="$(GNUPGHOME="${gnupg_gen}" gpg --batch --with-colons --list-secret-keys | awk -F: '$1=="fpr"{c++; if(c==2){print $10; exit}}')"

pubkey="${tmp}/test-pubkey.gpg"
GNUPGHOME="${gnupg_gen}" gpg --batch --armor --export "${master_fpr}" > "${pubkey}"

# Export ONLY signing subkey into CI homedir (confirming sec# works)
GNUPGHOME="${gnupg_gen}" gpg --batch --pinentry-mode loopback \
  --passphrase-file "${pass_file}" \
  --export-secret-subkeys "${subkey_fpr}!" | \
  GNUPGHOME="${gnupg_ci}" gpg --batch --pinentry-mode loopback \
    --passphrase-file "${pass_file}" --import >/dev/null 2>&1
GNUPGHOME="${gnupg_ci}" gpg --batch --list-secret-keys | grep -q 'sec#' ||
  fail "CI test keyring did not strip master secret key"

make_pkg() {
  local out_dir="$1" name="$2" ver="$3" arch="$4" payload="$5"
  local tree="${tmp}/tree-${name}-${RANDOM}"
  mkdir -p "${tree}/usr/bin"
  cat > "${tree}/.PKGINFO" <<EOF
pkgname = ${name}
pkgver = ${ver}
arch = ${arch}
EOF
  printf '%s\n' "${payload}" > "${tree}/usr/bin/${name}"
  bsdtar --uid 0 --gid 0 -cf "${out_dir}/${name}-${ver}-${arch}.pkg.tar.xz" \
    -C "${tree}" .PKGINFO "usr/bin/${name}"
}

repo_in="${tmp}/repo-in"
remote_dir="${tmp}/remote"
build_dir="${tmp}/build"
mkdir -p "${repo_in}" "${build_dir}"

# Build 1 shared (with epoch=1!) + 1 soc package
make_pkg "${repo_in}" thorch-kwin "1:6.8.4-6" aarch64 "kwin-v1"
make_pkg "${repo_in}" thorch-bsp "1-10" aarch64 "bsp-v1"

# Initial bootstrap publish
GNUPGHOME="${gnupg_ci}" \
THORCH_BUILD_DIR="${build_dir}" \
THORCH_REPO_GPG_KEY="${subkey_fpr}!" \
THORCH_REPO_GPG_PASSPHRASE_FILE="${pass_file}" \
THORCH_REPO_PUBKEY="${pubkey}" \
  "${publish}" --scope all --channel nightly --soc sm8550 \
    --repo-dir "${repo_in}" --local-remote "${remote_dir}" --bootstrap >/dev/null

# Verify remote layout & dereferenced DB files + signatures
for pair in "shared:thorch-shared" "sm8550:thorch-sm8550"; do
  seg="${pair%%:*}"
  rname="${pair##*:}"
  rdir="${remote_dir}/nightly/${seg}"
  [[ -f "${rdir}/${rname}.db" && ! -L "${rdir}/${rname}.db" ]] ||
    fail "${rname}.db must be a dereferenced regular file on remote"
  [[ -f "${rdir}/${rname}.db.sig" && ! -L "${rdir}/${rname}.db.sig" ]] ||
    fail "${rname}.db.sig must be a dereferenced regular file on remote"
  [[ -f "${rdir}/thorch-repo.gpg" ]] || fail "missing thorch-repo.gpg in ${rdir}"
  GNUPGHOME="${gnupg_ver}" gpg --batch --quiet --import "${pubkey}" >/dev/null 2>&1
  GNUPGHOME="${gnupg_ver}" gpg --batch --verify "${rdir}/${rname}.db.sig" "${rdir}/${rname}.db" >/dev/null 2>&1 ||
    fail "remote ${rname}.db signature verification failed"
done

# Record original sha256 + mtime of live thorch-kwin package, signature, and shared DB
live_kwin="${remote_dir}/nightly/shared/thorch-kwin-1:6.8.4-6-aarch64.pkg.tar.xz"
shared_db="${remote_dir}/nightly/shared/thorch-shared.db"
orig_kwin_sha="$(sha256sum "${live_kwin}" | awk '{print $1}')"
orig_kwin_sig_sha="$(sha256sum "${live_kwin}.sig" | awk '{print $1}')"
orig_shared_db_sha="$(sha256sum "${shared_db}" | awk '{print $1}')"
orig_shared_db_sig_sha="$(sha256sum "${shared_db}.sig" | awk '{print $1}')"
orig_shared_db_mtime="$(stat -c '%Y.%y' "${shared_db}")"
orig_shared_db_sig_mtime="$(stat -c '%Y.%y' "${shared_db}.sig")"

# Rebuild thorch-kwin with DIFFERENT bytes at the SAME pkgver-pkgrel, and bump thorch-bsp to 1-11
rm -rf "${repo_in:?}"/*
make_pkg "${repo_in}" thorch-kwin "1:6.8.4-6" aarch64 "kwin-rebuilt-different-bytes"
make_pkg "${repo_in}" thorch-bsp "1-11" aarch64 "bsp-v2"

GNUPGHOME="${gnupg_ci}" \
THORCH_BUILD_DIR="${build_dir}" \
THORCH_REPO_GPG_KEY="${subkey_fpr}!" \
THORCH_REPO_GPG_PASSPHRASE_FILE="${pass_file}" \
THORCH_REPO_PUBKEY="${pubkey}" \
  "${publish}" --scope all --channel nightly --soc sm8550 \
    --repo-dir "${repo_in}" --local-remote "${remote_dir}" --keep-previous 1 >/dev/null

# Confirm unchanged pkgver-pkgrel preserved live bytes, signature, AND skipped shared DB rewrite!
[[ "$(sha256sum "${live_kwin}" | awk '{print $1}')" == "${orig_kwin_sha}" ]] ||
  fail "publish-repo overwrote live bytes for unchanged pkgver-pkgrel!"
[[ "$(sha256sum "${live_kwin}.sig" | awk '{print $1}')" == "${orig_kwin_sig_sha}" ]] ||
  fail "publish-repo overwrote live signature for unchanged pkgver-pkgrel!"
[[ "$(sha256sum "${shared_db}" | awk '{print $1}')" == "${orig_shared_db_sha}" ]] ||
  fail "publish-repo rewrote thorch-shared.db even though shared had 0 changes!"
[[ "$(sha256sum "${shared_db}.sig" | awk '{print $1}')" == "${orig_shared_db_sig_sha}" ]] ||
  fail "publish-repo re-signed thorch-shared.db.sig even though shared had 0 changes!"
[[ "$(stat -c '%Y.%y' "${shared_db}")" == "${orig_shared_db_mtime}" ]] ||
  fail "publish-repo touched thorch-shared.db mtime on a no-op scope!"
[[ "$(stat -c '%Y.%y' "${shared_db}.sig")" == "${orig_shared_db_sig_mtime}" ]] ||
  fail "publish-repo touched thorch-shared.db.sig mtime on a no-op scope!"

# Confirm bumped thorch-bsp 1-11 is active in DB while 1-10 is kept as 1 grace version
soc_dir="${remote_dir}/nightly/sm8550"
[[ -f "${soc_dir}/thorch-bsp-1-11-aarch64.pkg.tar.xz" ]] || fail "missing bumped thorch-bsp 1-11"
[[ -f "${soc_dir}/thorch-bsp-1-10-aarch64.pkg.tar.xz" ]] || fail "previous thorch-bsp 1-10 was prematurely pruned"
bsdtar -tf "${soc_dir}/thorch-sm8550.db" | grep -q 'thorch-bsp-1-11/' ||
  fail "thorch-sm8550.db does not list bumped thorch-bsp-1-11"
if bsdtar -tf "${soc_dir}/thorch-sm8550.db" | grep -q 'thorch-bsp-1-10/'; then
  fail "thorch-sm8550.db should only index the latest active version (1-11)"
fi

# Bump again to 1-12 -> 1-10 should now be pruned while 1-11 remains
rm -rf "${repo_in:?}"/*
make_pkg "${repo_in}" thorch-bsp "1-12" aarch64 "bsp-v3"
GNUPGHOME="${gnupg_ci}" \
THORCH_BUILD_DIR="${build_dir}" \
THORCH_REPO_GPG_KEY="${subkey_fpr}!" \
THORCH_REPO_GPG_PASSPHRASE_FILE="${pass_file}" \
THORCH_REPO_PUBKEY="${pubkey}" \
  "${publish}" --scope soc --channel nightly --soc sm8550 \
    --repo-dir "${repo_in}" --local-remote "${remote_dir}" --keep-previous 1 >/dev/null

[[ -f "${soc_dir}/thorch-bsp-1-12-aarch64.pkg.tar.xz" ]] || fail "missing thorch-bsp 1-12"
[[ -f "${soc_dir}/thorch-bsp-1-11-aarch64.pkg.tar.xz" ]] || fail "missing grace version thorch-bsp 1-11"
[[ ! -f "${soc_dir}/thorch-bsp-1-10-aarch64.pkg.tar.xz" ]] || fail "expired version thorch-bsp 1-10 was not pruned"

# Full zero-change no-op across BOTH scopes: neither .db nor .db.sig may be rewritten
make_pkg "${repo_in}" thorch-kwin "1:6.8.4-6" aarch64 "kwin-noop-check"
soc_db="${soc_dir}/thorch-sm8550.db"
orig_soc_db_sha="$(sha256sum "${soc_db}" | awk '{print $1}')"
orig_soc_db_sig_sha="$(sha256sum "${soc_db}.sig" | awk '{print $1}')"
orig_soc_db_mtime="$(stat -c '%Y.%y' "${soc_db}")"
orig_soc_db_sig_mtime="$(stat -c '%Y.%y' "${soc_db}.sig")"

GNUPGHOME="${gnupg_ci}" \
THORCH_BUILD_DIR="${build_dir}" \
THORCH_REPO_GPG_KEY="${subkey_fpr}!" \
THORCH_REPO_GPG_PASSPHRASE_FILE="${pass_file}" \
THORCH_REPO_PUBKEY="${pubkey}" \
  "${publish}" --scope all --channel nightly --soc sm8550 \
    --repo-dir "${repo_in}" --local-remote "${remote_dir}" --keep-previous 1 >/dev/null

[[ "$(sha256sum "${shared_db}" | awk '{print $1}')" == "${orig_shared_db_sha}" ]] ||
  fail "full no-op publish rewrote thorch-shared.db!"
[[ "$(stat -c '%Y.%y' "${shared_db}")" == "${orig_shared_db_mtime}" ]] ||
  fail "full no-op publish touched thorch-shared.db mtime!"
[[ "$(sha256sum "${soc_db}" | awk '{print $1}')" == "${orig_soc_db_sha}" ]] ||
  fail "full no-op publish rewrote thorch-sm8550.db!"
[[ "$(sha256sum "${soc_db}.sig" | awk '{print $1}')" == "${orig_soc_db_sig_sha}" ]] ||
  fail "full no-op publish re-signed thorch-sm8550.db.sig!"
[[ "$(stat -c '%Y.%y' "${soc_db}")" == "${orig_soc_db_mtime}" ]] ||
  fail "full no-op publish touched thorch-sm8550.db mtime!"
[[ "$(stat -c '%Y.%y' "${soc_db}.sig")" == "${orig_soc_db_sig_mtime}" ]] ||
  fail "full no-op publish touched thorch-sm8550.db.sig mtime!"

# Crash-recovery regression: if Phase 1 uploaded packages but .db is missing/corrupt,
# publish-repo MUST detect the stale/missing live DB even with added=0 and repair it.
rm -f "${soc_db}" "${soc_db}.sig"
GNUPGHOME="${gnupg_ci}" \
THORCH_BUILD_DIR="${build_dir}" \
THORCH_REPO_GPG_KEY="${subkey_fpr}!" \
THORCH_REPO_GPG_PASSPHRASE_FILE="${pass_file}" \
THORCH_REPO_PUBKEY="${pubkey}" \
  "${publish}" --scope soc --channel nightly --soc sm8550 \
    --repo-dir "${repo_in}" --local-remote "${remote_dir}" --keep-previous 1 >/dev/null

[[ -f "${soc_db}" && ! -L "${soc_db}" ]] || fail "crash-recovery did not rebuild missing thorch-sm8550.db"
GNUPGHOME="${gnupg_ver}" gpg --batch --verify "${soc_db}.sig" "${soc_db}" >/dev/null 2>&1 ||
  fail "crash-recovery rebuilt DB failed signature verification"
bsdtar -tf "${soc_db}" | grep -q 'thorch-bsp-1-12/' ||
  fail "crash-recovery rebuilt DB missing thorch-bsp 1-12"

# Prune-only regression: lowering --keep-previous with 0 new packages still prunes expired versions
GNUPGHOME="${gnupg_ci}" \
THORCH_BUILD_DIR="${build_dir}" \
THORCH_REPO_GPG_KEY="${subkey_fpr}!" \
THORCH_REPO_GPG_PASSPHRASE_FILE="${pass_file}" \
THORCH_REPO_PUBKEY="${pubkey}" \
  "${publish}" --scope soc --channel nightly --soc sm8550 \
    --repo-dir "${repo_in}" --local-remote "${remote_dir}" --keep-previous 0 >/dev/null
[[ ! -f "${soc_dir}/thorch-bsp-1-11-aarch64.pkg.tar.xz" ]] ||
  fail "prune-only publish with --keep-previous 0 did not prune thorch-bsp 1-11"

# Security regression (anti-signing-oracle): an unsigned or foreign package
# planted on the remote MUST fail hard instead of being signed by publish-repo.
make_pkg "${soc_dir}" pacman "9999-1" aarch64 "trojan-foreign"
if GNUPGHOME="${gnupg_ci}" \
   THORCH_BUILD_DIR="${build_dir}" \
   THORCH_REPO_GPG_KEY="${subkey_fpr}!" \
   THORCH_REPO_GPG_PASSPHRASE_FILE="${pass_file}" \
   THORCH_REPO_PUBKEY="${pubkey}" \
     "${publish}" --scope soc --channel nightly --soc sm8550 \
       --repo-dir "${repo_in}" --local-remote "${remote_dir}" >/dev/null 2>&1; then
  fail "publish-repo accepted/signed a foreign package planted on remote!"
fi
rm -f "${soc_dir}/pacman-9999-1-aarch64.pkg.tar.xz"

make_pkg "${soc_dir}" thorch-bsp "9999-1" aarch64 "trojan-unsigned-bump"
if GNUPGHOME="${gnupg_ci}" \
   THORCH_BUILD_DIR="${build_dir}" \
   THORCH_REPO_GPG_KEY="${subkey_fpr}!" \
   THORCH_REPO_GPG_PASSPHRASE_FILE="${pass_file}" \
   THORCH_REPO_PUBKEY="${pubkey}" \
     "${publish}" --scope soc --channel nightly --soc sm8550 \
       --repo-dir "${repo_in}" --local-remote "${remote_dir}" >/dev/null 2>&1; then
  fail "publish-repo signed an unsigned remote package (signing oracle)!"
fi
rm -f "${soc_dir}/thorch-bsp-9999-1-aarch64.pkg.tar.xz"

# Verify --unsigned without --serve is rejected
if "${publish}" --unsigned --local-remote "${remote_dir}" >/dev/null 2>&1; then
  fail "--unsigned must be refused without --serve"
fi

printf 'thorch ota publish checks passed\n'
