#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
kbd_dir="${root}/packages/thorch-plasma-keyboard"
desktop="${root}/packages/thorch-kde-defaults/payload/usr/share/applications/thorch-plasma-keyboard.desktop"
kwinrc="${root}/packages/thorch-kde-defaults/payload/etc/skel/.config/kwinrc"
defaults_pkgbuild="${root}/packages/thorch-kde-defaults/PKGBUILD"
manifest="${root}/manifests/packages.json"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

kbd_metadata="$(
  source "${kbd_dir}/PKGBUILD" >/dev/null
  declare -p pkgname epoch pkgver provides conflicts replaces
)"

grep -Fq 'pkgname="thorch-plasma-keyboard"' <<<"${kbd_metadata}" ||
  fail "keyboard package does not use protected name thorch-plasma-keyboard"
grep -Fq 'epoch="1"' <<<"${kbd_metadata}" ||
  fail "keyboard package does not set epoch=1"
grep -Fq 'pkgver="6.8.4"' <<<"${kbd_metadata}" ||
  fail "keyboard package does not track Plasma 6.8.4"
grep -Eq 'provides=.*plasma-keyboard=[^" ]+' <<<"${kbd_metadata}" ||
  fail "keyboard package does not provide versioned plasma-keyboard"
grep -Eq 'conflicts=.*plasma-keyboard' <<<"${kbd_metadata}" ||
  fail "keyboard package does not conflict with plasma-keyboard"
grep -Eq 'replaces=.*plasma-keyboard' <<<"${kbd_metadata}" ||
  fail "keyboard package does not replace plasma-keyboard"

for p in \
  0001-forward-sticky-modifier-chords.patch \
  0002-thorch-settings-layout-and-oled-style.patch \
  0003-headless-compositor-and-layout-smoke-test.patch \
  0004-native-lra-haptics-and-strength.patch; do
  [[ -f "${kbd_dir}/${p}" ]] || fail "missing keyboard patch: ${p}"
  grep -Fq "${p}" "${kbd_dir}/PKGBUILD" || fail "PKGBUILD does not apply ${p}"
done
patch4_sha="$(sha256sum "${kbd_dir}/0004-native-lra-haptics-and-strength.patch" | awk '{print $1}')"
grep -Fq "${patch4_sha}" "${kbd_dir}/PKGBUILD" ||
  fail "PKGBUILD sha256sums does not match 0004-native-lra-haptics-and-strength.patch"
grep -Fq 'vibrationStrength' "${kbd_dir}/0004-native-lra-haptics-and-strength.patch" ||
  fail "0004 patch does not expose vibrationStrength setting"
grep -Fq 'qcom-hv-haptics' "${kbd_dir}/0004-native-lra-haptics-and-strength.patch" ||
  fail "0004 patch does not wire native qcom-hv-haptics LRA support"
grep -Fq 'FF_CONSTANT' "${kbd_dir}/0004-native-lra-haptics-and-strength.patch" ||
  fail "0004 patch must drive qcom-hv-haptics via FF_CONSTANT"
[[ ! -e "${kbd_dir}/0001-target-thorch-bottom-display.patch" ]] ||
  fail "obsolete display-routing patch should not be carried in thorch-plasma-keyboard"

for q in \
  layouts/main.qml \
  layouts/ThorchHideKey.qml \
  layouts/ThorchKey.qml \
  layouts/ThorchModifierKey.qml \
  layouts/ThorchPageKey.qml \
  layouts/ThorchSettingsKey.qml \
  layouts/ThorchSwapScreenKey.qml \
  layouts/ThorchShiftKey.qml \
  layouts/ThorchUtilityRow.qml \
  tests/ThorchLayoutSmoke.qml; do
  [[ -f "${kbd_dir}/${q}" ]] || fail "missing Thorch keyboard QML file: ${q}"
done

grep -q 'thorch-kwin' "${defaults_pkgbuild}" || fail "thorch-kde-defaults missing thorch-kwin depend"
grep -q 'thorch-plasma-keyboard' "${defaults_pkgbuild}" || fail "thorch-kde-defaults missing thorch-plasma-keyboard depend"
grep -q '^Exec=env THORCH_VIRTUAL_KEYBOARD_CONNECTOR=DSI-1 ' "${desktop}" ||
  fail "virtual keyboard desktop entry missing DSI-1 connector"
! grep -q 'PLASMA_KEYBOARD_OUTPUT' "${desktop}" ||
  fail "virtual keyboard desktop entry still passes obsolete PLASMA_KEYBOARD_OUTPUT"
grep -q '^VirtualKeyboardEnabled=true$' "${kwinrc}" ||
  fail "kwinrc does not enable virtual keyboard"
grep -q '^VirtualKeyboardMode=2$' "${kwinrc}" ||
  fail "kwinrc does not set mouse-triggered virtual keyboard mode"
! grep -q 'InputPanelPlacement=' "${kwinrc}" ||
  fail "kwinrc still contains stale InputPanelPlacement"

desktop-file-validate "${desktop}" || fail "invalid desktop entry: ${desktop}"

python3 - "${manifest}" <<'PY' || fail "manifest missing thorch-plasma-keyboard identity/alias or wrong order"
import json
import pathlib
import sys

m = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
names = [p["name"] for p in m["packages"]]
if "thorch-plasma-keyboard" not in names or "plasma-keyboard" in names:
    raise SystemExit(1)
if m["aliases"].get("plasma-keyboard") != "thorch-plasma-keyboard":
    raise SystemExit(1)
if not (names.index("thorch-kwin") < names.index("thorch-plasma-keyboard") < names.index("thorch-kde-defaults")):
    raise SystemExit(1)
PY

grep -Fq 'Math.min(Screen.height, Screen.desktopAvailableHeight)' "${kbd_dir}/0002-thorch-settings-layout-and-oled-style.patch" ||
  fail "keyboard style does not clamp desktopAvailableHeight to Screen.height for stacked dual displays"
grep -Fq 'Opposite of active screen' "${kbd_dir}/0002-thorch-settings-layout-and-oled-style.patch" ||
  fail "keyboard KCM missing Opposite of active screen option"
kwin_patch="${root}/packages/thorch-kwin/0001-input-panel-allow-configuring-output-by-env.patch"
grep -Fq '"opposite"' "${kwin_patch}" ||
  fail "thorch-kwin input panel patch missing opposite-of-active output routing"
kwin_sha="$(sha256sum "${kwin_patch}" | awk '{print $1}')"
grep -Fq "${kwin_sha}" "${root}/packages/thorch-kwin/PKGBUILD" ||
  fail "thorch-kwin PKGBUILD sha256sums does not match 0001-input-panel-allow-configuring-output-by-env.patch"

printf 'ok\n'
