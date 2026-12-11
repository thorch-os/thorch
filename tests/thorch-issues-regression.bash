#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
kwin_dir="${root}/packages/thorch-kwin"
kde_dir="${root}/packages/thorch-kde-defaults"
bsp_dir="${root}/packages/thorch-bsp"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

# Issue #34 / PR #31: virtual keyboard pinned to bottom display in constructor + resetPosition
vkbd_patch="${kwin_dir}/0001-input-panel-allow-configuring-output-by-env.patch"
[[ -f "${vkbd_patch}" ]] || fail "Issue #34 patch missing"
grep -q 'thorch-vkbd-output' "${vkbd_patch}" ||
  fail "Issue #34 patch does not honor runtime thorch-vkbd-output override"
grep -q 'THORCH_VIRTUAL_KEYBOARD_CONNECTOR' "${vkbd_patch}" ||
  fail "Issue #34 patch does not read THORCH_VIRTUAL_KEYBOARD_CONNECTOR"
grep -q 'resetPosition()' "${vkbd_patch}" ||
  fail "Issue #34 patch does not preserve configured output in resetPosition()"
grep -qx 'THORCH_VIRTUAL_KEYBOARD_CONNECTOR=DSI-1' "${kde_dir}/payload/usr/lib/environment.d/60-thorch-kwin.conf" ||
  fail "Issue #34 default KWin vkbd env is not set to DSI-1"

# Issue #35: KWin gamecontroller /proc fd leak reconciliation + inputd never grabs gamepads
gc_patch="${kwin_dir}/0003-gamecontroller-reconcile-usage-count-from-proc.patch"
[[ -f "${gc_patch}" ]] || fail "Issue #35 KWin gamecontroller patch missing"
grep -q '0003-gamecontroller-reconcile-usage-count-from-proc.patch' "${kwin_dir}/PKGBUILD" ||
  fail "Issue #35 patch not wired into thorch-kwin PKGBUILD"
grep -q 'matches!(name, "InputPlumber Keyboard" | "gpio-keys" | "pmic_resin")' "${bsp_dir}/inputd/thorch-inputd.rs" ||
  fail "Issue #35 thorch-inputd can_grab_device may grab gamepad or system devices"

# Issue #36: KDE activity wallpaper + portal on first launch
grep -qx 'currentActivity=13154e3b-b7ed-4b2c-84d5-5928e5cad640' "${kde_dir}/payload/etc/skel/.config/kactivitymanagerdrc" ||
  fail "Issue #36 kactivitymanagerdrc does not pin currentActivity"
[[ "$(grep -c 'Image=file:///usr/share/wallpapers/ThorchCobalt/' "${kde_dir}/payload/etc/skel/.config/plasma-org.kde.plasma.desktop-appletsrc")" -ge 2 ]] ||
  fail "Issue #36 appletsrc does not assign ThorchCobalt wallpaper to both panels"
for wp in ThorchAurora ThorchCobalt ThorchIris ThorchCrimson ThorchEmber ThorchFrost; do
  [[ -f "${kde_dir}/payload/usr/share/wallpapers/${wp}/metadata.json" ]] ||
    fail "Adaptive wallpaper metadata missing: ${wp}"
  [[ -f "${kde_dir}/payload/usr/share/wallpapers/${wp}/contents/images/1920x1080.jpg" ]] ||
    fail "Adaptive wallpaper light variant missing: ${wp}"
  [[ -f "${kde_dir}/payload/usr/share/wallpapers/${wp}/contents/images_dark/1920x1080.jpg" ]] ||
    fail "Adaptive wallpaper dark OLED variant missing: ${wp}"
done
grep -q '^repair_activity_config()' "${kde_dir}/thorch-kde-defaults.install" ||
  fail "Issue #36 upgrade repair hook missing"
grep -q 'xdg-desktop-portal-kde' "${kde_dir}/PKGBUILD" ||
  fail "Issue #36 xdg-desktop-portal-kde missing from thorch-kde-defaults"

# Issue #30: Thorch OS branding, bottom-screen controls, shortcuts, speaker EQ
grep -qx 'ID=thorch' "${bsp_dir}/payload/usr/lib/thorch/os-release" ||
  fail "Issue #30 os-release ID=thorch missing"
grep -q 'Exec = /usr/bin/install -Dm0644 /usr/lib/thorch/os-release /etc/os-release' "${bsp_dir}/payload/usr/share/libalpm/hooks/92-thorch-os-release.hook" ||
  fail "Issue #30 os-release ALPM hook missing"
[[ -x "${kde_dir}/payload/usr/bin/thorch-screenctl" ]] ||
  fail "Issue #30 thorch-screenctl missing"
[[ -x "${kde_dir}/payload/usr/bin/thorch-run-bottom" ]] ||
  fail "Issue #30 thorch-run-bottom missing"
for act in move-top move-bottom swap-window toggle-bottom-screen; do
  desktop-file-validate "${kde_dir}/payload/usr/share/applications/thorch-action-${act}.desktop" ||
    fail "Issue #30 action desktop invalid: ${act}"
done
grep -q 'thorch-action-swap-window.desktop' "${kde_dir}/payload/etc/skel/.config/kglobalshortcutsrc" ||
  fail "Issue #30 configurable shortcuts missing from kglobalshortcutsrc"
grep -q 'thorch_speaker_eq' "${kde_dir}/payload/usr/share/pipewire/pipewire.conf.d/91-thorch-speaker-eq.conf" ||
  fail "Issue #30 speaker EQ PipeWire filter missing"

printf 'ok\n'
