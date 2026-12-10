#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pkg="${root}/packages/thorch-tools"
desktop="${pkg}/payload/usr/share/applications/thorch-tools.desktop"
rules="${pkg}/payload/usr/share/polkit-1/rules.d/49-thorch-tools.rules"
manifest="${root}/manifests/packages.json"
firstboot_qml="${root}/packages/thorch-firstboot/qml/Main.qml"
firstboot_h="${root}/packages/thorch-firstboot/app/firstbootbackend.h"
kde_pkgbuild="${root}/packages/thorch-kde-defaults/PKGBUILD"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

desktop-file-validate "${desktop}" || fail "desktop-file-validate failed for ${desktop}"
grep -Fq -- '-DCMAKE_INSTALL_PREFIX=/usr' "${pkg}/PKGBUILD" ||
  fail "thorch-tools PKGBUILD does not install binary into /usr/bin"

grep -q 'command_line === "/usr/bin/thorch-install-internal --probe-json"' "${rules}" ||
  fail "49-thorch-tools.rules does not allow read-only --probe-json"
if grep -Eq 'program === "/usr/bin/thorch-install-internal"|program === "/usr/bin/thorch-update-abl"|--direct|--stage|--create-from-userdata' "${rules}"; then
  fail "49-thorch-tools.rules must never passwordlessly auto-approve destructive install/ABL flash actions"
fi

python3 - "${manifest}" <<'PY'
import json
import pathlib
import sys

data = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
pkgs = {entry["name"]: entry for entry in data["packages"]}
assert "thorch-tools" in pkgs, "thorch-tools missing from manifests/packages.json"
assert "image" in pkgs["thorch-tools"]["profiles"], "thorch-tools missing image profile"
PY

grep -q 'isSdBoot' "${firstboot_h}" || fail "firstboot backend missing isSdBoot"
grep -q 'thorch-tools' "${root}/packages/thorch-firstboot/app/firstbootbackend.cpp" ||
  fail "firstboot backend does not launch thorch-tools"
grep -q 'Install to Internal Storage' "${firstboot_qml}" ||
  fail "firstboot QML missing SD installer handoff action"

kde_depends="$(
  startdir="${root}/packages/thorch-kde-defaults"
  # shellcheck source=../packages/thorch-kde-defaults/PKGBUILD
  source "${kde_pkgbuild}"
  printf '%s\n' "${depends[@]}"
)"
grep -qx 'bazaar' <<<"${kde_depends}" || fail "bazaar missing from thorch-kde-defaults depends"
grep -qx 'flatpak' <<<"${kde_depends}" || fail "flatpak missing from thorch-kde-defaults depends"
if grep -qx 'qt6-webengine' <<<"${kde_depends}" || grep -qx 'spectacle' <<<"${kde_depends}"; then
  fail "thorch-kde-defaults re-introduced qt6-webengine bloat in depends"
fi

printf 'ok\n'
