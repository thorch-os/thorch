#!/usr/bin/env bash
# Behavioral tests for scripts/generate-release-notes.py and release workflows.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
gen="${root}/scripts/generate-release-notes.py"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_contains() {
  local haystack="$1" needle="$2" label="$3"
  if ! grep -Fq -- "${needle}" <<< "${haystack}"; then
    printf '--- OUTPUT ---\n%s\n--- END ---\n' "${haystack}" >&2
    fail "${label}: expected to contain ${needle}"
  fi
}

assert_not_contains() {
  local haystack="$1" needle="$2" label="$3"
  if grep -Fq -- "${needle}" <<< "${haystack}"; then
    printf '--- OUTPUT ---\n%s\n--- END ---\n' "${haystack}" >&2
    fail "${label}: expected NOT to contain ${needle}"
  fi
}

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

# Build a small synthetic git repo simulating Thorch's history:
# - base commit (tagged nightly-20261201-aaaa1111bbbb2222)
# - PR #10 merge commit from fork contributor (with unmapped email + co-author)
# - PR #11 squash commit
# - direct docs commit on main
# - bot commit (should be excluded from contributor thanks)
# - package version updates, additions, and removals in manifests/packages.json
repo="${tmp}/repo"
mkdir -p "${repo}"
git -C "${repo}" init -q -b main
git -C "${repo}" remote add origin "https://github.com/thorch-os/thorch.git"
git -C "${repo}" config user.name "Maintainer"
git -C "${repo}" config user.email "maint@users.noreply.github.com"

mkdir -p "${repo}/manifests" \
  "${repo}/packages/linux-thorch" \
  "${repo}/packages/thorch-bsp" \
  "${repo}/packages/thorch-old"

cat > "${repo}/manifests/packages.json" <<'JSON'
{
  "schema_version": 1,
  "packages": [
    {"name": "linux-thorch", "path": "packages/linux-thorch", "scope": "soc"},
    {"name": "thorch-bsp", "path": "packages/thorch-bsp", "scope": "soc"},
    {"name": "thorch-old", "path": "packages/thorch-old", "scope": "shared"}
  ]
}
JSON

cat > "${repo}/packages/linux-thorch/PKGBUILD" <<'EOF'
pkgname=linux-thorch
pkgver=7.3.5
pkgrel=1
EOF
cat > "${repo}/packages/thorch-bsp/PKGBUILD" <<'EOF'
pkgname=thorch-bsp
epoch=1
pkgver=1.0
pkgrel=1
EOF
cat > "${repo}/packages/thorch-old/PKGBUILD" <<'EOF'
pkgname=thorch-old
pkgver=0.1
pkgrel=1
EOF

git -C "${repo}" add -A
git -C "${repo}" commit -q -m "initial baseline"
base_sha="$(git -C "${repo}" rev-parse HEAD)"
git -C "${repo}" tag nightly-20261201-aaaa1111bbbb2222 "${base_sha}"

# Feature branch for PR #10 (external contributor with personal email + co-author)
git -C "${repo}" checkout -q -b feat/rgb
cat > "${repo}/packages/thorch-bsp/PKGBUILD" <<'EOF'
pkgname=thorch-bsp
epoch=1
pkgver=1.0
pkgrel=2
EOF
git -C "${repo}" add -A
GIT_AUTHOR_NAME="Alice Dev" \
GIT_AUTHOR_EMAIL="alice@example.org" \
GIT_COMMITTER_NAME="Alice Dev" \
GIT_COMMITTER_EMAIL="alice@example.org" \
  git -C "${repo}" commit -q -m "feat(bsp): add rainbow mode" -m "Co-authored-by: Bob Helper <12345+bob-helper@users.noreply.github.com>"
pr10_tip="$(git -C "${repo}" rev-parse HEAD)"

git -C "${repo}" checkout -q main
git -C "${repo}" merge -q --no-ff "${pr10_tip}" \
  -m "Merge pull request #10 from alice-gh/feat/rgb" \
  -m "feat(bsp): add rainbow mode"

# Direct commit by unlinked contributor email (must NEVER become @Unlinked)
mkdir -p "${repo}/packages/thorch-new"
cat > "${repo}/packages/thorch-new/PKGBUILD" <<'EOF'
pkgname=thorch-new
pkgver=0.2.0
pkgrel=1
EOF
cat > "${repo}/manifests/packages.json" <<'JSON'
{
  "schema_version": 1,
  "packages": [
    {"name": "linux-thorch", "path": "packages/linux-thorch", "scope": "soc"},
    {"name": "thorch-bsp", "path": "packages/thorch-bsp", "scope": "soc"},
    {"name": "thorch-new", "path": "packages/thorch-new", "scope": "shared"}
  ]
}
JSON
git -C "${repo}" rm -qr packages/thorch-old
git -C "${repo}" add -A
GIT_AUTHOR_NAME="Unlinked Author" \
GIT_AUTHOR_EMAIL="unlinked@example.net" \
  git -C "${repo}" commit -q -m "fix(kernel): avoid sleep race (#11)"
pr11_sha="$(git -C "${repo}" rev-parse HEAD)"

# Direct docs commit by maintainer
mkdir -p "${repo}/docs"
printf '# Guide\n' > "${repo}/docs/guide.md"
git -C "${repo}" add docs/guide.md
git -C "${repo}" commit -q -m "docs: add quickstart guide"
docs_sha="$(git -C "${repo}" rev-parse HEAD)"

# Bump kernel pkgrel in a direct fix commit
cat > "${repo}/packages/linux-thorch/PKGBUILD" <<'EOF'
pkgname=linux-thorch
pkgver=7.3.5
pkgrel=2
EOF
git -C "${repo}" add packages/linux-thorch/PKGBUILD
git -C "${repo}" commit -q -m "fix(kernel): power down MCU on probe failure"
head_sha="$(git -C "${repo}" rev-parse HEAD)"

# 1. Online-fixture test: generate-notes JSON + compare JSON + releases JSON + provenance
cat > "${tmp}/releases.json" <<JSON
[
  {
    "tag_name": "nightly-20261210-aaaa1111bbbb2222",
    "prerelease": true,
    "draft": false,
    "target_commitish": "${head_sha}",
    "assets": [{"name": "thorch-nightly-aaaa1111bbbb2222.build-manifest"}]
  },
  {
    "tag_name": "nightly-20261209-draft",
    "prerelease": true,
    "draft": true,
    "target_commitish": "${head_sha}",
    "assets": [{"name": "thorch-nightly-aaaa1111bbbb2222.build-manifest"}]
  },
  {
    "tag_name": "nightly-20261201-aaaa1111bbbb2222",
    "prerelease": true,
    "draft": false,
    "target_commitish": "${base_sha}",
    "assets": [{"name": "thorch-nightly-aaaa1111bbbb2222.build-manifest"}]
  }
]
JSON

cat > "${tmp}/generate-notes.json" <<'JSON'
{
  "name": "nightly-20261210-aaaa1111bbbb2222",
  "body": "## What's Changed\n### Features & Enhancements\n* feat(bsp): add rainbow mode by @alice-gh in https://github.com/thorch-os/thorch/pull/10\n### Fixes & Improvements\n* fix(kernel): avoid sleep race by @carol-dev in https://github.com/thorch-os/thorch/pull/11\n* chore(deps): bump action by @dependabot[bot] in https://github.com/thorch-os/thorch/pull/12\n\n## New Contributors\n* @alice-gh made their first contribution in https://github.com/thorch-os/thorch/pull/10\n* @dependabot[bot] made their first contribution in https://github.com/thorch-os/thorch/pull/12\n\n**Full Changelog**: https://github.com/thorch-os/thorch/compare/nightly-20261201-aaaa1111bbbb2222...nightly-20261210-aaaa1111bbbb2222"
}
JSON

cat > "${tmp}/compare.json" <<JSON
{
  "base_commit": {"sha": "${base_sha}"},
  "commits": [
    {
      "sha": "${pr10_tip}",
      "author": {"login": "alice-gh"},
      "commit": {
        "author": {"name": "Alice Dev", "email": "alice@example.org"},
        "message": "feat(bsp): add rainbow mode\n\nCo-authored-by: Bob Helper <12345+bob-helper@users.noreply.github.com>"
      }
    },
    {
      "sha": "${pr11_sha}",
      "author": {"login": "carol-dev"},
      "commit": {
        "author": {"name": "Unlinked Author", "email": "unlinked@example.net"},
        "message": "fix(kernel): avoid sleep race (#11)"
      }
    },
    {
      "sha": "${docs_sha}",
      "author": {"login": "maint"},
      "commit": {
        "author": {"name": "Maintainer", "email": "maint@users.noreply.github.com"},
        "message": "docs: add quickstart guide"
      }
    },
    {
      "sha": "${head_sha}",
      "author": {"login": "maint"},
      "commit": {
        "author": {"name": "Maintainer", "email": "maint@users.noreply.github.com"},
        "message": "fix(kernel): power down MCU on probe failure"
      }
    }
  ]
}
JSON

cat > "${tmp}/PROVENANCE" <<'EOF'
THORCH_KERNEL_SOURCE=source-built
THORCH_KERNEL_REF=v7.3.5
THORCH_KERNEL_RELEASE=7.3.5-thorch2
EOF

out="$(
  python3 "${gen}" \
    --repo-root "${repo}" \
    --repo thorch-os/thorch \
    --tag nightly-20261210-aaaa1111bbbb2222 \
    --channel nightly \
    --head-commit "${head_sha}" \
    --source-ref main \
    --build-date 20261210 \
    --rocknix-ref 0f1d94dfd7b871a1ba0ca9f3fe3f90e952739558 \
    --kernel-ref v7.3.5 \
    --root-fstype btrfs \
    --builder-image ghcr.io/thorch-os/thorch-build@sha256:1234 \
    --asset-name thorch-arch-aarch64-nightly-20261210-aaaa1111bbbb2222.img.zst \
    --asset-size-bytes 1409000000 \
    --asset-sha256 abcdef0123456789 \
    --kernel-provenance "${tmp}/PROVENANCE" \
    --releases-json "${tmp}/releases.json" \
    --manifest-asset thorch-nightly-aaaa1111bbbb2222.build-manifest \
    --compare-json "${tmp}/compare.json" \
    --generate-notes-json "${tmp}/generate-notes.json"
)"

# Same-day rerun excluded itself + draft, selected nightly-20261201
assert_contains "${out}" "compare/nightly-20261201-aaaa1111bbbb2222...nightly-20261210-aaaa1111bbbb2222" "same-day rerun compare"
assert_contains "${out}" "### Features & Enhancements" "features heading"
assert_contains "${out}" "feat(bsp): add rainbow mode by @alice-gh in https://github.com/thorch-os/thorch/pull/10" "PR 10 bullet"
assert_contains "${out}" "### Fixes & Improvements" "fixes heading"
assert_contains "${out}" "fix(kernel): avoid sleep race by @carol-dev in https://github.com/thorch-os/thorch/pull/11" "PR 11 bullet"
assert_contains "${out}" "fix(kernel): power down MCU on probe failure by @maint" "direct fix commit"
assert_contains "${out}" "### Documentation" "docs heading"
assert_contains "${out}" "docs: add quickstart guide by @maint" "direct docs commit"
assert_contains "${out}" "| \`linux-thorch\` | \`sm8550\` | \`7.3.5-1\` → \`7.3.5-2\` |" "kernel pkg bump"
assert_contains "${out}" "| \`thorch-bsp\` | \`sm8550\` | \`1:1.0-1\` → \`1:1.0-2\` |" "bsp pkg bump"
assert_contains "${out}" "| \`thorch-new\` | \`shared\` | \`0.2.0-1\` *(new)* |" "added pkg"
assert_contains "${out}" "| \`thorch-old\` | \`shared\` | \`0.1-1\` *(removed)* |" "removed pkg"
assert_contains "${out}" "Thank you to everyone who contributed to this release: @alice-gh, @bob-helper, @carol-dev, @maint!" "contributor thanks with co-author"
assert_contains "${out}" "@alice-gh made their first contribution in https://github.com/thorch-os/thorch/pull/10" "new contributor"
assert_not_contains "${out}" "@dependabot[bot]" "bot excluded from mentions"
assert_not_contains "${out}" "Unlinked Author" "mapped PR11 author not duplicated"
assert_contains "${out}" "(1.31 GiB)" "formatted asset size"
assert_contains "${out}" "THORCH_KERNEL_RELEASE=7.3.5-thorch2" "kernel provenance"
assert_contains "${out}" "<summary>Build & Kernel Provenance</summary>" "collapsible provenance"

# 2. Offline fallback test (no compare.json, no generate-notes.json):
#    - Fork owner @alice-gh still detected and Alice Dev NOT duplicated
#    - Unlinked email on PR #11 does NOT fabricate an @mention
#    - Co-author @bob-helper still extracted from noreply email
offline_out="$(
  python3 "${gen}" \
    --repo-root "${repo}" \
    --repo thorch-os/thorch \
    --tag nightly-20261210-aaaa1111bbbb2222 \
    --channel nightly \
    --head-commit "${head_sha}" \
    --prev-tag nightly-20261201-aaaa1111bbbb2222 \
    --prev-commit "${base_sha}" \
    --build-date 20261210
)"

assert_contains "${offline_out}" "feat(bsp): add rainbow mode by @alice-gh in https://github.com/thorch-os/thorch/pull/10" "offline PR 10"
assert_contains "${offline_out}" "fix(kernel): avoid sleep race by Unlinked Author in https://github.com/thorch-os/thorch/pull/11" "offline squash PR 11 without fabricated @"
assert_contains "${offline_out}" "@alice-gh, @bob-helper, @maint, Unlinked Author!" "offline contributors list"
assert_not_contains "${offline_out}" "Alice Dev" "offline no duplicate real name for @alice-gh"
assert_not_contains "${offline_out}" "@Unlinked" "never fabricate @mention for unverified author"

# 3. Config-hash change fallback: new manifest_asset not in releases.json falls back to latest prior prerelease
config_bump_out="$(
  python3 "${gen}" \
    --repo-root "${repo}" \
    --repo thorch-os/thorch \
    --tag nightly-20261211-ffff9999eeee8888 \
    --channel nightly \
    --head-commit "${head_sha}" \
    --releases-json "${tmp}/releases.json" \
    --manifest-asset thorch-nightly-ffff9999eeee8888.build-manifest \
    --build-date 20261211
)"
assert_contains "${config_bump_out}" "compare/nightly-20261210-aaaa1111bbbb2222...nightly-20261211-ffff9999eeee8888" "config-change fallback tag"

# 4. Stable release test: ignores prereleases, renders stable copy + summary note
cat > "${tmp}/stable-releases.json" <<JSON
[
  {
    "tag_name": "nightly-20261210-aaaa1111bbbb2222",
    "prerelease": true,
    "draft": false,
    "target_commitish": "${head_sha}",
    "assets": []
  },
  {
    "tag_name": "v2026.12.01",
    "prerelease": false,
    "draft": false,
    "target_commitish": "${base_sha}",
    "assets": []
  }
]
JSON

stable_out="$(
  python3 "${gen}" \
    --repo-root "${repo}" \
    --repo thorch-os/thorch \
    --tag v2026.12.10 \
    --channel stable \
    --head-commit "${head_sha}" \
    --releases-json "${tmp}/stable-releases.json" \
    --summary-note "Highlights: RGB effects and kernel probe fixes!" \
    --build-date 2026-12-10
)"
assert_contains "${stable_out}" "Stable Thorch release **v2026.12.10** (2026-12-10)" "stable intro"
assert_contains "${stable_out}" "Already running Thorch on \`stable\`?" "stable OTA banner"
assert_contains "${stable_out}" "Highlights: RGB effects and kernel probe fixes!" "summary note"
assert_contains "${stable_out}" "compare/v2026.12.01...v2026.12.10" "stable ignores prerelease"

# 5. Forced rebuild (prev == head) produces clean message without empty headings
rebuild_out="$(
  python3 "${gen}" \
    --repo-root "${repo}" \
    --repo thorch-os/thorch \
    --tag nightly-20261211-aaaa1111bbbb2222 \
    --channel nightly \
    --head-commit "${head_sha}" \
    --prev-tag nightly-20261210-aaaa1111bbbb2222 \
    --prev-commit "${head_sha}" \
    --build-date 20261211
)"
assert_contains "${rebuild_out}" "No new commits since \`nightly-20261210-aaaa1111bbbb2222\`" "forced rebuild message"
assert_not_contains "${rebuild_out}" "## Updated Packages" "no empty package table"
assert_not_contains "${rebuild_out}" "## Contributors" "no empty contributors section"

# 6. Verify release config and workflow wiring exist
[[ -f "${root}/.github/release.yml" ]] || fail "missing .github/release.yml"
grep -Fq "scripts/generate-release-notes.py" "${root}/.github/workflows/nightly.yml" ||
  fail "nightly.yml does not invoke scripts/generate-release-notes.py"
grep -Fq "fetch-depth: 0" "${root}/.github/workflows/nightly.yml" ||
  fail "nightly.yml does not checkout full history for release notes and package diffs"
grep -Fq "scripts/generate-release-notes.py" "${root}/.github/workflows/release.yml" ||
  fail "release.yml does not invoke scripts/generate-release-notes.py"
grep -Fq "THORCH_REPO_CHANNEL: stable" "${root}/.github/workflows/release.yml" ||
  fail "release.yml does not configure stable OTA channel"

printf 'thorch release notes checks passed\n'
