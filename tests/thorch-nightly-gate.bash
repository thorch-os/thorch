#!/usr/bin/env bash
# Behavioral tests for scripts/check-nightly-changes.py (nightly publishable-path gate).
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
checker="${root}/scripts/check-nightly-changes.py"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

sha_a="1111111111111111111111111111111111111111"
sha_b="2222222222222222222222222222222222222222"

assert_case() {
  local label="$1" prev="$2" head="$3" json_body="$4" expect_changed="$5" expect_reason="$6"
  local cf="${tmp}/compare.json"
  rm -f "${cf}"
  if [[ -n "${json_body}" ]]; then
    printf '%s\n' "${json_body}" > "${cf}"
  fi
  local out
  out="$(python3 "${checker}" --prev-commit "${prev}" --head-commit "${head}" --compare-json "${cf}")"
  local got_changed got_reason
  read -r got_changed got_reason < <(
    python3 -c '
import json, sys
d = json.loads(sys.argv[1])
print("true" if d["changed"] else "false", d["reason"])
' "${out}"
  )
  [[ "${got_changed}" == "${expect_changed}" ]] ||
    fail "${label}: expected changed=${expect_changed}, got ${got_changed} (full: ${out})"
  [[ "${got_reason}" == "${expect_reason}" ]] ||
    fail "${label}: expected reason=${expect_reason}, got ${got_reason} (full: ${out})"
}

# 1. Exact same commit -> skip
assert_case "same commit" "${sha_a}" "${sha_a}" "" "false" "same-commit"

# 2. Docs/tests/CI/meta-only changes -> skip
assert_case "non-publishable only" "${sha_a}" "${sha_b}" '{
  "status": "ahead",
  "total_commits": 3,
  "files": [
    {"filename": "README.md"},
    {"filename": "docs/ota.md"},
    {"filename": "tests/thorch-ota-publish.bash"},
    {"filename": ".github/release.yml"},
    {"filename": ".github/workflows/ci.yml"},
    {"filename": ".github/workflows/promote-stable.yml"},
    {"filename": ".github/workflows/release.yml"},
    {"filename": "scripts/ci.sh"},
    {"filename": "scripts/audit-release.sh"},
    {"filename": "scripts/generate-release-notes.py"},
    {"filename": "Dockerfile"},
    {"filename": ".gitignore"}
  ]
}' "false" "non-publishable-only"

# 3. Package edit mixed with docs -> build
assert_case "package change" "${sha_a}" "${sha_b}" '{
  "status": "ahead",
  "total_commits": 1,
  "files": [
    {"filename": "docs/ota.md"},
    {"filename": "packages/thorch-updater/PKGBUILD"}
  ]
}' "true" "publishable-changes"

# 4. Config/nightly workflow/build script -> build
assert_case "config change" "${sha_a}" "${sha_b}" '{
  "status": "ahead",
  "total_commits": 1,
  "files": [{"filename": "config/thorch.conf"}]
}' "true" "publishable-changes"

assert_case "nightly workflow change" "${sha_a}" "${sha_b}" '{
  "status": "ahead",
  "total_commits": 1,
  "files": [{"filename": ".github/workflows/nightly.yml"}]
}' "true" "publishable-changes"

assert_case "build script change" "${sha_a}" "${sha_b}" '{
  "status": "ahead",
  "total_commits": 1,
  "files": [{"filename": "scripts/build-image.sh"}]
}' "true" "publishable-changes"

assert_case "publish-repo script change" "${sha_a}" "${sha_b}" '{
  "status": "ahead",
  "total_commits": 1,
  "files": [{"filename": "scripts/publish-repo.sh"}]
}' "true" "publishable-changes"

# 5. Rename moving a file OUT of packages/ into docs/ -> build (previous_filename checked)
assert_case "rename out of packages" "${sha_a}" "${sha_b}" '{
  "status": "ahead",
  "total_commits": 1,
  "files": [{"status": "renamed", "previous_filename": "packages/thorch-bsp/foo", "filename": "docs/foo"}]
}' "true" "publishable-changes"

# 6. Unknown new top-level directory -> fail-open build
assert_case "unknown future directory fail-open" "${sha_a}" "${sha_b}" '{
  "status": "ahead",
  "total_commits": 1,
  "files": [{"filename": "profiles/sm8650.conf"}]
}' "true" "publishable-changes"

# 7. Empty tree diff (empty commit or exact revert) -> skip
assert_case "empty tree diff" "${sha_a}" "${sha_b}" '{
  "status": "ahead",
  "total_commits": 2,
  "files": []
}' "false" "empty-tree-diff"

# 8. Missing/corrupt compare payload -> fail-open build
assert_case "missing compare payload" "${sha_a}" "${sha_b}" "" "true" "compare-api-unavailable"
assert_case "corrupt compare payload" "${sha_a}" "${sha_b}" "{not-json" "true" "compare-api-unavailable"

# 9. Non-linear / diverged history (force-push) -> fail-open build
assert_case "diverged history" "${sha_a}" "${sha_b}" '{
  "status": "diverged",
  "total_commits": 1,
  "files": [{"filename": "README.md"}]
}' "true" "non-linear-history:diverged"

# 10. Truncated 300-file compare response -> fail-open build even if all 300 are docs
trunc_json="$(python3 -c '
import json
print(json.dumps({
    "status": "ahead",
    "total_commits": 5,
    "files": [{"filename": f"docs/f{i}.md"} for i in range(300)]
}))
')"
assert_case "truncated 300 files" "${sha_a}" "${sha_b}" "${trunc_json}" "true" "compare-truncated"

# 11. Missing/invalid prev_commit -> fail-open build
assert_case "missing prev commit" "" "${sha_b}" "" "true" "missing-prev-commit"

printf 'thorch nightly gate checks passed\n'
