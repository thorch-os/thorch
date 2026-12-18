#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
image_builder="${root}/scripts/build-image.sh"
bsp_preset="${root}/packages/thorch-bsp/payload/usr/lib/systemd/system-preset/80-thorch.preset"
bsp_install="${root}/packages/thorch-bsp/thorch-bsp.install"
bsp_pkgbuild="${root}/packages/thorch-bsp/PKGBUILD"
bsp_sudoers="${root}/packages/thorch-bsp/payload/etc/sudoers.d/20-thorch-wheel"
bsp_mkinitcpio="${root}/packages/thorch-bsp/payload/etc/mkinitcpio.conf.d/90-thorch.conf"
gaming_pkgbuild="${root}/packages/thorch-gaming-installers/PKGBUILD"
gaming_preset="${root}/packages/thorch-gaming-installers/payload/usr/lib/systemd/system-preset/81-thorch-gaming.preset"
desktop_preset="${root}/packages/thorch-kde-defaults/payload/usr/lib/systemd/system-preset/80-thorch-desktop.preset"
user_preset="${root}/packages/thorch-kde-defaults/payload/usr/lib/systemd/user-preset/80-thorch-desktop.preset"
input_preset="${root}/packages/thorch-inputplumber/payload/usr/lib/systemd/system-preset/80-thorch-input.preset"
installer_preset="${root}/packages/thorch-installer/payload/usr/lib/systemd/system-preset/80-thorch-installer.preset"
gpcal_preset="${root}/packages/thorch-gamepadcalibration/payload/usr/lib/systemd/system-preset/80-thorch-gamepadcalibration.preset"
magnetic_user_preset="${root}/packages/thorch-magnetic-mouse/payload/usr/lib/systemd/user-preset/80-thorch-magnetic-mouse.preset"
snapshots_preset="${root}/packages/thorch-snapshots/payload/usr/lib/systemd/system-preset/80-thorch-snapshots.preset"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

for specification in \
  "${bsp_preset}:wpa_supplicant.service" \
  "${bsp_preset}:thorch-fancontrol.service" \
  "${bsp_preset}:thorch-hw-defaults.service" \
  "${bsp_preset}:thorch-inputd.service" \
  "${bsp_preset}:thorch-lavd.service" \
  "${bsp_preset}:thorch-rgb.service" \
  "${bsp_preset}:thorch-rgb-battery.service" \
  "${bsp_preset}:thorch-rgb-effect.service" \
  "${bsp_preset}:thorch-rgb-effect-resume.service" \
  "${bsp_preset}:thorch-rgb-poweroff.service" \
  "${gaming_preset}:udisks2.service" \
  "${desktop_preset}:NetworkManager.service" \
  "${desktop_preset}:sddm.service" \
  "${desktop_preset}:thorch-session-recovery.service" \
  "${user_preset}:thorch-audio-init.service" \
  "${input_preset}:inputplumber.service" \
  "${installer_preset}:thorch-expand-root.service" \
  "${gpcal_preset}:thorch-gamepad-calibration.service" \
  "${magnetic_user_preset}:thorch-a11y-indexer.service" \
  "${snapshots_preset}:thorch-rollback-repair.service"; do
  preset="${specification%%:*}"
  service="${specification#*:}"
  grep -qx "enable ${service}" "${preset}" ||
    fail "$(basename "${preset}") does not own the ${service} default"
done

for unit in \
  iwd.service \
  systemd-networkd.service \
  systemd-networkd-wait-online.service \
  systemd-networkd.socket \
  systemd-networkd-varlink.socket \
  systemd-networkd-varlink-metrics.socket \
  systemd-networkd-resolve-hook.socket; do
  grep -qx "disable ${unit}" "${bsp_preset}" ||
    fail "$(basename "${bsp_preset}") does not disable ${unit}"
done
grep -q '^configure_network_policy()' "${bsp_install}" ||
  fail "BSP upgrade migration does not maintain the NetworkManager-only policy"
[[ "$(grep -c '^  configure_lavd_default$' "${bsp_install}")" -eq 1 ]] ||
  fail "BSP upgrades can reset the user's LAVD/regular scheduler selection"
grep -q '%wheel ALL=(ALL:ALL) ALL' "${bsp_sudoers}" ||
  fail "BSP does not own the wheel sudo policy"
grep -q 'etc/sudoers.d/20-thorch-wheel' "${bsp_pkgbuild}" ||
  fail "administrator sudo policy is not declared as package backup configuration"
grep -Fq 'chmod 0750 "${pkgdir}/etc/sudoers.d"' "${bsp_pkgbuild}" ||
  fail "BSP package does not preserve the protected sudoers directory mode"
grep -Fq 'chmod 750 "${pkgdir}/etc/sudoers.d"' "${gaming_pkgbuild}" ||
  fail "gaming package does not preserve the protected sudoers directory mode"
grep -q '^migrate_legacy_sudoers()' "${bsp_install}" ||
  fail "BSP does not migrate the formerly image-owned sudo policy"
[[ ! -e "${bsp_mkinitcpio}" ]] ||
  fail "obsolete mkinitcpio policy remains in OpenABL EFI-stub build"

sudo_migration="$(mktemp -d)"
trap 'rm -rf "${sudo_migration}"' EXIT
install -d "${sudo_migration}/etc/sudoers.d"
printf '%%wheel ALL=(ALL:ALL) ALL\n' > \
  "${sudo_migration}/etc/sudoers.d/10-thorch-wheel"
THORCH_INSTALL_ROOT="${sudo_migration}" bash -c \
  'source "$1"; migrate_legacy_sudoers' _ "${bsp_install}"
[[ ! -e "${sudo_migration}/etc/sudoers.d/10-thorch-wheel" ]] ||
  fail "exact legacy image sudo policy was not migrated"
printf '%%wheel ALL=(ALL:ALL) NOPASSWD: ALL\n' > \
  "${sudo_migration}/etc/sudoers.d/10-thorch-wheel"
THORCH_INSTALL_ROOT="${sudo_migration}" bash -c \
  'source "$1"; migrate_legacy_sudoers' _ "${bsp_install}" 2>/dev/null
grep -q 'NOPASSWD' "${sudo_migration}/etc/sudoers.d/10-thorch-wheel" ||
  fail "modified administrator sudo policy was not preserved"

sleep_hook_migration="${sudo_migration}/usr/lib/systemd/system-sleep"
install -d "${sleep_hook_migration}"
for hook in \
  thorch-powerkey-wake-guard \
  thorch-rgb \
  thorch-sleep-powersave \
  thorch-usb-role-suspend; do
  : >"${sleep_hook_migration}/${hook}"
done
THORCH_INSTALL_ROOT="${sudo_migration}" bash -c \
  'source "$1"; remove_legacy_sleep_hooks' _ "${bsp_install}"
if compgen -G "${sleep_hook_migration}/thorch-*" >/dev/null; then
  fail "legacy pre-suspend hooks were not removed"
fi

grep -q 'systemctl --root "${rootfs_dir}" preset-all' "${image_builder}" ||
  fail "image composition does not apply packaged system presets"
grep -q 'systemctl --root "${rootfs_dir}" --global preset-all' "${image_builder}" ||
  fail "image composition does not apply packaged user presets"
! grep -q 'rootfs_services=' "${image_builder}" ||
  fail "image composition still duplicates the package service inventory"
! grep -Eq 'systemctl --root .* enable ' "${image_builder}" ||
  fail "image composition directly enables updateable package services"
! grep -Eq 'systemctl (disable|mask) systemd-networkd' "${image_builder}" ||
  fail "image composition still embeds the package-owned network policy"
! grep -q 'etc/sudoers.d/10-thorch-wheel' "${image_builder}" ||
  fail "image composition still writes package-owned sudo policy"
! grep -q 'prepare_mkinitcpio_config' "${image_builder}" ||
  fail "image composition still rewrites package-owned mkinitcpio policy"

printf 'thorch package-owned service preset checks passed\n'
