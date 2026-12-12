#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cli="${root}/scripts/package-manifest.py"
builder="${root}/scripts/build-packages.sh"
# shellcheck source=../scripts/lib/package-repo.sh
source "${root}/scripts/lib/package-repo.sh"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

python3 "${cli}" --repo "${root}" validate >/dev/null
[[ "$(python3 "${cli}" --repo "${root}" version thorch-inputplumber)" == \
  "1:0.86.0-7" ]] ||
  fail "manifest CLI did not derive the current static package version"
[[ "$(python3 "${cli}" --repo "${root}" version thorch-fex-bin)" == "2610.20261012.896a8691-3" ]] ||
  fail "manifest CLI did not resolve aliases while deriving package versions"

build_packages=()
while IFS= read -r package; do
  build_packages+=("${package}")
done < <(python3 "${cli}" --repo "${root}" profile build)
image_packages=()
while IFS= read -r package; do
  image_packages+=("${package}")
done < <(python3 "${cli}" --repo "${root}" profile image)
release_packages=()
while IFS= read -r package; do
  release_packages+=("${package}")
done < <(python3 "${cli}" --repo "${root}" profile release)
[[ "${#build_packages[@]}" -gt 0 ]] || fail "build profile is empty"
[[ "${#image_packages[@]}" -gt 0 ]] || fail "image profile is empty"
[[ "${#release_packages[@]}" -gt 0 ]] || fail "release profile is empty"
for package in "${image_packages[@]}"; do
  [[ " ${build_packages[*]} " == *" ${package} "* ]] || \
    fail "image package is missing from the build profile: ${package}"
done
for package in "${release_packages[@]}"; do
  [[ " ${build_packages[*]} " == *" ${package} "* ]] ||
    fail "release package is missing from the build profile: ${package}"
done
[[ " ${image_packages[*]} " != *" thorch-waydroid-installer "* ]] ||
  fail "optional waydroid installer should not be in the base image profile"
for package in "${build_packages[@]}"; do
  [[ " ${release_packages[*]} " == *" ${package} "* ]] ||
    fail "package is missing from the release profile: ${package}"
  if [[ "${package}" == thorch-waydroid-installer ]]; then
    continue
  fi
  [[ " ${image_packages[*]} " == *" ${package} "* ]] ||
    fail "core package is missing from the image profile: ${package}"
done
[[ "${build_packages[0]} ${build_packages[1]} ${build_packages[2]} ${build_packages[3]}" == \
  "linux-thorch thorch-openabl thorch-firmware-sm8550 thorch-bsp" ]] ||
  fail "boot packages are not ordered kernel, openabl, firmware, then BSP"

package_dirs=()
while IFS= read -r package_dir; do
  package_dirs+=("${package_dir}")
done < <(
  for package_dir in "${root}"/packages/*; do
    [[ -f "${package_dir}/PKGBUILD" ]] || continue
    printf 'packages/%s\n' "${package_dir##*/}"
  done | LC_ALL=C sort
)
manifest_dirs=()
while IFS= read -r package_dir; do
  manifest_dirs+=("${package_dir}")
done < <(
  for package in "${build_packages[@]}"; do
    python3 "${cli}" --repo "${root}" inputs "${package}" | head -n1
  done | LC_ALL=C sort
)
[[ "${package_dirs[*]}" == "${manifest_dirs[*]}" ]] || \
  fail "manifest does not cover exactly the PKGBUILD directories"

selection="$(
  python3 "${cli}" --repo "${root}" select \
    --packages thorch-gaming-installers,thorch-fex-bin,linux-thorch,thorch-firmware-rocknix,plasma-keyboard,kwin --format csv
)"
[[ "${selection}" == "linux-thorch,thorch-firmware-sm8550,thorch-kwin,thorch-plasma-keyboard,thorch-fex,thorch-gaming-installers" ]] || \
  fail "package selection was not alias-resolved and put in manifest order: ${selection}"

if find "${root}/packages" -type f \
    \( -name '.thorch-build-inputs' -o -name '.thorch-build-pacman-deps' \) |
    grep -q .; then
  fail "legacy sidecar package input/dependency manifests remain"
fi

srcinfo_fixture="$(mktemp -d)"
for package in "${build_packages[@]}"; do
  printf 'pkgbase = %s\n\tpkgname = %s\n' "${package}" "${package}" > \
    "${srcinfo_fixture}/${package}.SRCINFO"
done
printf '\tdepends = thorch-openabl>=1.3\n' >> \
  "${srcinfo_fixture}/thorch-bsp.SRCINFO"
python3 "${cli}" --repo "${root}" validate-dependencies \
  --srcinfo-dir "${srcinfo_fixture}" >/dev/null || \
  fail "dependency validator rejected a provider ordered before its consumer"
printf '\tmakedepends = thorch-kwin\n' >> \
  "${srcinfo_fixture}/thorch-bsp.SRCINFO"
if python3 "${cli}" --repo "${root}" validate-dependencies \
    --srcinfo-dir "${srcinfo_fixture}" >"${srcinfo_fixture}/failure" 2>&1; then
  fail "dependency validator accepted a provider ordered after its consumer"
fi
grep -q 'provider thorch-kwin must precede consumer' \
  "${srcinfo_fixture}/failure" || \
  fail "dependency-order failure did not identify the late provider"

cat > "${srcinfo_fixture}/dependency-list.SRCINFO" <<'EOF'
pkgbase = dependency-list
	pkgname = dependency-list
	depends = bash>=5
	depends_aarch64 = thorch-bsp
	makedepends = python
	makedepends_x86_64 = x86-only-tool
	checkdepends = shellcheck
EOF
dependency_list="$(
  python3 "${cli}" --repo "${root}" dependencies \
    --srcinfo "${srcinfo_fixture}/dependency-list.SRCINFO" \
    --arch aarch64 --format space
)"
[[ "${dependency_list}" == "bash python shellcheck thorch-bsp" ]] || \
  fail "aarch64 dependency extraction was not exact: ${dependency_list}"
cat >"${srcinfo_fixture}/dependency-free.SRCINFO" <<'EOF'
pkgbase = dependency-free
	pkgver = 1
	pkgrel = 1

pkgname = dependency-free
EOF
mapfile -t dependency_free_list < <(
  python3 "${cli}" --repo "${root}" dependencies \
    --srcinfo "${srcinfo_fixture}/dependency-free.SRCINFO" \
    --arch aarch64
)
(( ${#dependency_free_list[@]} == 0 )) || \
  fail "dependency-free package produced an empty dependency entry"
grep -Fq "pacman -S --noconfirm --needed -- \${package_dependencies[*]}" \
  "${builder}" || \
  fail "package builder does not install generated .SRCINFO dependencies as root"
if grep -Fq 'makepkg --syncdeps' "${builder}"; then
  fail "package builder still relies on emulated setuid sudo through makepkg --syncdeps"
fi
grep -Fq 'if ! python3 "${script_dir}/check-package-repo.py" "${repo_dir}" \' \
  "${builder}" || \
  fail "legacy package trust does not reject a failed repository validation"
grep -Fq 'cached ${artifact_version} does not match PKGBUILD ${expected_version}' \
  "${builder}" ||
  fail "package cache reuse does not reject stale embedded package versions"
grep -Fq 'built artifact ${artifact_version} does not match PKGBUILD ${expected_version}' \
  "${builder}" ||
  fail "package builder does not verify the version emitted by makepkg"
package_version_preferred "1-1" "2-1" "1-1" ||
  fail "an expected rollback version did not outrank a newer cached version"
if package_version_preferred "2-1" "1-1" "1-1"; then
  fail "a newer cached version outranked the expected rollback version"
fi
package_version_preferred "2-1" "1-1" "" ||
  fail "ordinary package pruning did not retain the newest version"
grep -Fq 'validate_selected_repo_versions' "${builder}" ||
  fail "final repository validation does not check selected package versions"
rm -rf "${srcinfo_fixture}"

bad_manifest="$(mktemp)"
if [[ "${THORCH_BUILD_DIR:-}" = /* ]]; then
  path_fixture_parent="${THORCH_BUILD_DIR}"
else
  path_fixture_parent="${root}/${THORCH_BUILD_DIR:-build}"
fi
install -d "${path_fixture_parent}"
path_fixture="$(mktemp -d "${path_fixture_parent}/package-paths.XXXXXX")"
trap 'rm -f "${bad_manifest}"; rm -rf "${path_fixture}"' EXIT
python3 - "${root}/manifests/packages.json" "${bad_manifest}" <<'PY'
import json
import pathlib
import sys

data = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
data["packages"].append(dict(data["packages"][0]))
pathlib.Path(sys.argv[2]).write_text(json.dumps(data), encoding="utf-8")
PY
if python3 "${cli}" --repo "${root}" --manifest "${bad_manifest}" validate >/dev/null 2>&1; then
  fail "manifest validator accepted a duplicate package"
fi

assert_bad_build_input() {
  local value="$1" expected="$2"

  python3 - "${root}/manifests/packages.json" "${bad_manifest}" "${value}" <<'PY'
import json
import pathlib
import sys

data = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
data["packages"][0]["build_inputs"] = [sys.argv[3]]
pathlib.Path(sys.argv[2]).write_text(json.dumps(data), encoding="utf-8")
PY
  if python3 "${cli}" --repo "${root}" --manifest "${bad_manifest}" \
      validate >"${path_fixture}/manifest-failure" 2>&1; then
    fail "manifest validator accepted unsafe build input: ${value}"
  fi
  grep -q "${expected}" "${path_fixture}/manifest-failure" ||
    fail "unsafe build-input error was not actionable: ${value}"
}

assert_bad_build_input 'THORCH_ROCKNIX_DIR/../outside' 'traversal component'
assert_bad_build_input 'THORCH_ROCKNIX_DIR/./outside' 'traversal component'

"${builder}" --validate-input-paths --packages thorch-bsp >/dev/null ||
  fail "rootless package input-path validation rejected the default configuration"
if THORCH_ROCKNIX_DIR='../outside' \
    "${builder}" --validate-input-paths --packages thorch-bsp \
    >"${path_fixture}/config-traversal" 2>&1; then
  fail "package builder accepted a traversing configured input root"
fi
grep -q 'unsafe path component' "${path_fixture}/config-traversal" ||
  fail "configured input traversal did not produce an actionable error"
if THORCH_ROCKNIX_DIR='/tmp/outside' \
    "${builder}" --validate-input-paths --packages thorch-bsp \
    >"${path_fixture}/config-absolute" 2>&1; then
  fail "package builder accepted an absolute configured input root"
fi
grep -q 'must be repository-relative' "${path_fixture}/config-absolute" ||
  fail "absolute configured input did not produce an actionable error"
if THORCH_LOCAL_REPO_DIR='../outside' \
    "${builder}" --validate-input-paths --packages thorch-bsp \
    >"${path_fixture}/repo-traversal" 2>&1; then
  fail "package builder accepted a traversing local repository path"
fi
grep -q 'unsafe path component' "${path_fixture}/repo-traversal" ||
  fail "local repository traversal did not produce an actionable error"

outside="$(mktemp -d)"
trap 'rm -f "${bad_manifest}"; rm -rf "${path_fixture}" "${outside}"' EXIT
install -d "${path_fixture}/build/pkg-root/thorch-input"
ln -s "${outside}" "${path_fixture}/build/pkg-root/thorch-input/build"
if THORCH_BUILD_DIR="${path_fixture}/build" \
    "${builder}" --validate-input-paths --packages linux-thorch \
    >"${path_fixture}/destination-escape" 2>&1; then
  fail "package builder accepted a symlinked input destination outside its root"
fi
grep -q 'package input destination escapes' "${path_fixture}/destination-escape" ||
  fail "canonical destination escape did not produce an actionable error"

printf 'thorch package manifest checks passed\n'
