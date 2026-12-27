#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
kde_dir="${root}/packages/thorch-kde-defaults"
appletsrc="${kde_dir}/payload/etc/skel/.config/plasma-org.kde.plasma.desktop-appletsrc"
kdeglobals="${kde_dir}/payload/etc/skel/.config/kdeglobals"
plasmarc="${kde_dir}/payload/etc/skel/.config/plasmarc"
breezerc="${kde_dir}/payload/etc/skel/.config/breezerc"
install_script="${kde_dir}/thorch-kde-defaults.install"
main_cpp="${kde_dir}/controlcenter/main.cpp"
ctl_script="${kde_dir}/payload/usr/bin/thorch-bottom-shell-ctl"
themectl_script="${kde_dir}/payload/usr/bin/thorch-themectl"
autostart_desktop="${kde_dir}/payload/etc/xdg/autostart/org.thorch.BottomShell.desktop"
plasmoid_meta="${kde_dir}/payload/usr/share/plasma/plasmoids/org.thorch.controlcenter/metadata.json"
plasmoid_qml="${kde_dir}/payload/usr/share/plasma/plasmoids/org.thorch.controlcenter/contents/ui/main.qml"

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

file_mode() {
  stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"
}

[[ ! -e "${kde_dir}/actiondrawer" ]] ||
  fail "legacy actiondrawer directory must be removed"
[[ ! -e "${kde_dir}/payload/etc/xdg/autostart/org.thorch.DesktopActionDrawer.desktop" ]] ||
  fail "legacy DesktopActionDrawer autostart entry must be removed"

[[ -f "${autostart_desktop}" ]] || fail "missing org.thorch.BottomShell.desktop"
grep -Fqx 'Exec=/usr/lib/thorch-bottom-shell' "${autostart_desktop}" ||
  fail "org.thorch.BottomShell.desktop does not exec /usr/lib/thorch-bottom-shell"

[[ -x "${ctl_script}" ]] || fail "thorch-bottom-shell-ctl must be executable"
bash -n "${ctl_script}" || fail "thorch-bottom-shell-ctl has bash syntax errors"
[[ -x "${themectl_script}" ]] || fail "thorch-themectl must be executable"
PYTHONPYCACHEPREFIX="${tmp}/pycache" python3 -m py_compile "${themectl_script}" || fail "thorch-themectl has syntax errors"
screenshot_script="${kde_dir}/payload/usr/bin/thorch-screenshot"
[[ -x "${screenshot_script}" ]] || fail "thorch-screenshot must be executable"
PYTHONPYCACHEPREFIX="${tmp}/pycache" python3 -m py_compile "${screenshot_script}" || fail "thorch-screenshot has syntax errors"

# Verify 3-theme color schemes & touch defaults
for scheme in ThorchSlateDark.colors ThorchPaperLight.colors ThorchOLED.colors; do
  [[ -f "${kde_dir}/payload/usr/share/color-schemes/${scheme}" ]] ||
    fail "missing color scheme ${scheme}"
done
grep -Fqx 'ColorScheme=ThorchSlateDark' "${kdeglobals}" ||
  fail "default kdeglobals should use ThorchSlateDark"
grep -Fqx 'SingleClick=true' "${kdeglobals}" ||
  fail "default kdeglobals should enable touch-friendly SingleClick"
grep -Fqx 'name=default' "${plasmarc}" ||
  fail "default plasmarc must use adaptive default theme"
grep -Fqx 'ButtonSize=ButtonVeryLarge' "${breezerc}" ||
  fail "default breezerc should configure touch-friendly ButtonVeryLarge titlebar buttons"

[[ -f "${plasmoid_meta}" && -f "${plasmoid_qml}" ]] ||
  fail "org.thorch.controlcenter Plasma widget files are missing"
grep -Fq '"Id": "org.thorch.controlcenter"' "${plasmoid_meta}" ||
  fail "controlcenter metadata.json missing widget Id"
grep -Fq 'import org.thorch.controlcenter 1.0' "${plasmoid_qml}" ||
  fail "controlcenter Plasma widget does not import org.thorch.controlcenter"

if grep -Fq 'plugin=org.kde.plasma.mobile.panel' "${appletsrc}"; then
  fail "desktop appletsrc still references org.kde.plasma.mobile.panel"
fi
if grep -Fq 'plugin=org.thorch.controlcenter' "${appletsrc}"; then
  fail "desktop appletsrc must not embed floating org.thorch.controlcenter over LayerBottom dashboard"
fi

grep -Fq 'LayerShellQt::Shell::useLayerShell()' "${main_cpp}" ||
  fail "thorch-bottom-shell must initialize LayerShellQt before QGuiApplication"
grep -Fq 'THORCH_BOTTOM_SHELL_CONNECTOR' "${main_cpp}" ||
  fail "thorch-bottom-shell must support DSI-1 connector targeting"
grep -Fq 'QStringLiteral("DSI-1")' "${main_cpp}" ||
  fail "thorch-bottom-shell default target connector must be DSI-1"
grep -Fq 'LayerShellQt::Window::LayerTop' "${main_cpp}" ||
  fail "status bar must use LayerTop"
grep -Fq 'LayerShellQt::Window::LayerBottom' "${main_cpp}" ||
  fail "persistent bottom dashboard must use LayerBottom"
grep -Fq 'LayerShellQt::Window::LayerOverlay' "${main_cpp}" ||
  fail "control center overlay must use LayerOverlay"
if grep -Fq 'KeyboardInteractivityOnDemand' "${main_cpp}"; then
  fail "thorch-bottom-shell surfaces must use KeyboardInteractivityNone so taps never steal focus from open apps"
fi

windowctl_script="${kde_dir}/payload/usr/bin/thorch-windowctl"
[[ -x "${windowctl_script}" ]] || fail "thorch-windowctl must be executable"
bash -n "${windowctl_script}" || fail "thorch-windowctl has bash syntax errors"
gen_js="$(XDG_RUNTIME_DIR="${tmp}/wctl-rt" THORCH_WINDOWCTL_GENERATE_ONLY=1 "${windowctl_script}" swap-screens)"
grep -Fq 'thorch-bottom-shell' "${gen_js}" ||
  fail "thorch-windowctl must exclude hyphenated thorch-bottom-shell utility surfaces"
grep -Fq 'steam_app_' "${gen_js}" ||
  fail "thorch-windowctl must never hijack steam_app_ game windows onto bottom screen"
XDG_RUNTIME_DIR="${tmp}/wctl-rt" THORCH_WINDOWCTL_GENERATE_ONLY=1 "${windowctl_script}" minimize-bottom >/dev/null ||
  fail "thorch-windowctl minimize-bottom generation failed"

if command -v qmlscene6 >/dev/null 2>&1; then
  for qml_file in GlyphIcon.qml LaptopInputView.qml VitalsView.qml SystemSettingsView.qml; do
    qml_out="$(QT_QPA_PLATFORM=offscreen timeout 5 qmlscene6 "${kde_dir}/controlcenter/qml/${qml_file}" --quit 2>&1 || true)"
    if printf '%s\n' "${qml_out}" | grep -Eiq 'file:.*:.*is not installed|module .* is not installed|SyntaxError|ReferenceError'; then
      fail "${qml_file} load failure: ${qml_out}"
    fi
  done
fi

# Verify the Bottom Deck sends the complete RGB state and keeps the active mode when a color changes
if command -v qmlscene6 >/dev/null 2>&1; then
  cat > "${tmp}/rgb.qml" <<EOF
import QtQuick

Loader {
    id: loader

    property QtObject fake: QtObject {
        property string rgbMode: "off"
        property int rgbBrightness: 32
        property string rgbStaticHex: "#010203"
        property string rgbGradientHex: "#040506"
        property string rgbEffect: "wave"
        property int rgbEffectSpeed: 7

        function setRgbState(mode, brightness, color, color2, effect, speed) {
            console.log("rgb-state", mode, brightness, color, color2, effect, speed);
            rgbMode = mode;
        }
    }

    source: "file://${kde_dir}/controlcenter/qml/SystemSettingsView.qml"
    onLoaded: {
        item.backend = fake;
        item.applyRgbColor("#112233");
        item.applyRgb({
            "mode": "gradient"
        });
        item.rgbEditSecond = true;
        item.applyRgbColor("#445566");
        item.applyRgb({
            "mode": "effect",
            "effect": "spiral",
            "speed": 2
        });
        Qt.callLater(Qt.quit);
    }
}
EOF
  rgb_out="$(QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen timeout 5 qmlscene6 "${tmp}/rgb.qml" 2>&1 || true)"
  for expected in 'static 64 #112233 #040506 wave 7' 'gradient 32 #010203 #040506 wave 7' \
    'gradient 64 #010203 #445566 wave 7' 'effect 32 #010203 #040506 spiral 2'; do
    grep -Fq "rgb-state ${expected}" <<< "${rgb_out}" ||
      fail "Bottom Deck did not send rgb-state ${expected}: ${rgb_out}"
  done
fi

# Verify HapticEngine, VirtualInput, Laptop Keyboard+Trackpad tab, and haptics udev rule
haptics_rule="${root}/packages/thorch-bsp/payload/usr/lib/udev/rules.d/90-thorch-haptics.rules"
[[ -f "${haptics_rule}" ]] || fail "missing 90-thorch-haptics.rules"
grep -Fq 'ATTRS{name}=="qcom-hv-haptics"' "${haptics_rule}" ||
  fail "90-thorch-haptics.rules does not match qcom-hv-haptics"
grep -Fq 'TAG+="uaccess"' "${haptics_rule}" ||
  fail "90-thorch-haptics.rules does not grant uaccess to desktop session"

for src_file in hapticengine.h hapticengine.cpp virtualinput.h virtualinput.cpp qml/LaptopInputView.qml qml/VitalsView.qml qml/SystemSettingsView.qml; do
  [[ -f "${kde_dir}/controlcenter/${src_file}" ]] ||
    fail "missing Bottom Shell file: ${src_file}"
done
grep -Fq 'qBound(0, tab, 6)' "${main_cpp}" ||
  fail "ShellController::setCurrentTab must allow all 7 tabs (including Trackpad & Keyboard)"
grep -Fq 'LaptopInputView' "${kde_dir}/controlcenter/qml/ControlDashboard.qml" ||
  fail "ControlDashboard.qml does not embed LaptopInputView"
grep -Fq 'VitalsView' "${kde_dir}/controlcenter/qml/ControlDashboard.qml" ||
  fail "ControlDashboard.qml does not embed VitalsView"
grep -Fq 'SystemSettingsView' "${kde_dir}/controlcenter/qml/ControlDashboard.qml" ||
  fail "ControlDashboard.qml does not embed SystemSettingsView"
grep -Fq 'toggleLaptopLayoutOrder' "${kde_dir}/controlcenter/qml/LaptopInputView.qml" ||
  fail "LaptopInputView.qml does not expose configurable keyboard/trackpad layout flip"
grep -Fq 'FF_CONSTANT' "${kde_dir}/controlcenter/hapticengine.cpp" ||
  fail "HapticEngine must drive qcom-hv-haptics using FF_CONSTANT"

# Verify thorch-themectl live theme, accent & wallpaper sync in isolated XDG_CONFIG_HOME
theme_cfg="${tmp}/theme-cfg"
mkdir -p "${theme_cfg}"
cp "${kde_dir}/payload/etc/skel/.config/plasma-org.kde.plasma.desktop-appletsrc" \
  "${theme_cfg}/plasma-org.kde.plasma.desktop-appletsrc"

THORCH_THEMECTL_NO_PLASMA=1 \
THORCH_COLOR_SCHEMES_DIR="${kde_dir}/payload/usr/share/color-schemes" \
THORCH_WALLPAPERS_DIR="${kde_dir}/payload/usr/share/wallpapers" \
XDG_CONFIG_HOME="${theme_cfg}" \
  "${themectl_script}" set-theme paper-light
grep -Fqx 'ColorScheme=ThorchPaperLight' "${theme_cfg}/kdeglobals" ||
  fail "thorch-themectl failed to apply paper-light"
grep -Fqx 'Theme=breeze' "${theme_cfg}/kdeglobals" ||
  fail "thorch-themectl did not switch to light breeze icons"

THORCH_THEMECTL_NO_PLASMA=1 \
THORCH_COLOR_SCHEMES_DIR="${kde_dir}/payload/usr/share/color-schemes" \
THORCH_WALLPAPERS_DIR="${kde_dir}/payload/usr/share/wallpapers" \
XDG_CONFIG_HOME="${theme_cfg}" \
  "${themectl_script}" set-accent '#E54D6E'
grep -Fqx 'AccentColor=229,77,110' "${theme_cfg}/kdeglobals" ||
  fail "thorch-themectl failed to apply custom accent"
grep -Fq 'ThorchCrimson/' "${theme_cfg}/plasma-org.kde.plasma.desktop-appletsrc" ||
  fail "thorch-themectl did not sync built-in wallpaper to ThorchCrimson"

status_json="$(
  THORCH_THEMECTL_NO_PLASMA=1 \
  XDG_CONFIG_HOME="${theme_cfg}" \
    "${themectl_script}" status-json
)"
printf '%s\n' "${status_json}" | grep -Fq '"theme": "paper-light"' ||
  fail "thorch-themectl status-json missing theme: ${status_json}"
printf '%s\n' "${status_json}" | grep -Fq '"accent": "#E54D6E"' ||
  fail "thorch-themectl status-json missing accent: ${status_json}"
printf '%s\n' "${status_json}" | grep -Fq '"wallpaper": "ThorchCrimson"' ||
  fail "thorch-themectl status-json missing wallpaper: ${status_json}"

# Verify custom user wallpapers (including filenames starting with "Thorch") and
# non-image wallpaper plugins are never overwritten by thorch-themectl
sed -i 's|Image=.*|Image=file:///home/thorch/Pictures/ThorchPhoto.jpg|' \
  "${theme_cfg}/plasma-org.kde.plasma.desktop-appletsrc"
THORCH_THEMECTL_NO_PLASMA=1 \
THORCH_COLOR_SCHEMES_DIR="${kde_dir}/payload/usr/share/color-schemes" \
THORCH_WALLPAPERS_DIR="${kde_dir}/payload/usr/share/wallpapers" \
XDG_CONFIG_HOME="${theme_cfg}" \
  "${themectl_script}" set-accent '#12B59A'
grep -Fq 'Image=file:///home/thorch/Pictures/ThorchPhoto.jpg' "${theme_cfg}/plasma-org.kde.plasma.desktop-appletsrc" ||
  fail "thorch-themectl overwrote a custom user wallpaper matching Thorch*"

# Verify KConfig tombstones (Key[$d]) and leading bare keys do not wipe kdeglobals
cat > "${theme_cfg}/kdeglobals.tombstone" <<'EOF'
LeadingKey=preserve-me
[KScreen]
ScaleFactor=2
DeletedKey[$d]
EOF
mv -f "${theme_cfg}/kdeglobals.tombstone" "${theme_cfg}/kdeglobals"
THORCH_THEMECTL_NO_PLASMA=1 \
THORCH_COLOR_SCHEMES_DIR="${kde_dir}/payload/usr/share/color-schemes" \
THORCH_WALLPAPERS_DIR="${kde_dir}/payload/usr/share/wallpapers" \
XDG_CONFIG_HOME="${theme_cfg}" \
  "${themectl_script}" set-theme paper-light
grep -Fqx 'ScaleFactor=2' "${theme_cfg}/kdeglobals" ||
  fail "thorch-themectl wiped [KScreen] ScaleFactor when kdeglobals had leading key / tombstone"

THORCH_THEMECTL_NO_PLASMA=1 \
THORCH_COLOR_SCHEMES_DIR="${kde_dir}/payload/usr/share/color-schemes" \
THORCH_WALLPAPERS_DIR="${kde_dir}/payload/usr/share/wallpapers" \
XDG_CONFIG_HOME="${theme_cfg}" \
  "${themectl_script}" set-accent '#E54D6E'

# Also verify the plasma-apply-colorscheme branch splits scheme + accent calls and repairs corrupted palettes
fake_bin="${tmp}/fake-bin"
mkdir -p "${fake_bin}"
cat >"${fake_bin}/plasma-apply-colorscheme" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "${tmp}/plasma-apply.log"
exit 0
EOF
chmod 0755 "${fake_bin}/plasma-apply-colorscheme"
PATH="${fake_bin}:${PATH}" \
DBUS_SESSION_BUS_ADDRESS="unix:path=${tmp}/nonexistent-bus" \
THORCH_COLOR_SCHEMES_DIR="${kde_dir}/payload/usr/share/color-schemes" \
THORCH_WALLPAPERS_DIR="${kde_dir}/payload/usr/share/wallpapers" \
XDG_CONFIG_HOME="${theme_cfg}" \
  "${themectl_script}" set-theme oled-black
grep -Fqx 'ThorchOLED' "${tmp}/plasma-apply.log" ||
  fail "thorch-themectl did not invoke plasma-apply-colorscheme with standalone scheme argument"
grep -Fqx -- '--accent-color #E54D6E' "${tmp}/plasma-apply.log" ||
  fail "thorch-themectl did not invoke plasma-apply-colorscheme with standalone --accent-color argument"
grep -Fqx 'ColorScheme=ThorchOLED' "${theme_cfg}/kdeglobals" ||
  fail "thorch-themectl plasma branch did not update ColorScheme"
grep -Fqx 'Name=Thorch OLED' "${theme_cfg}/kdeglobals" ||
  fail "thorch-themectl plasma branch did not update Name"
grep -Fqx 'BackgroundNormal=0,0,0' "${theme_cfg}/kdeglobals" ||
  fail "thorch-themectl did not repair [Colors:Window] BackgroundNormal to OLED black"
grep -Fqx 'gtk-application-prefer-dark-theme=1' "${theme_cfg}/gtk-3.0/settings.ini" ||
  fail "thorch-themectl did not sync GTK3 dark preference"

# Verify legacy mobile panel + 1-44 floating org.thorch.controlcenter cleanup + touch defaults
fake_root="${tmp}/root"
mkdir -p "${fake_root}/etc/skel/.config"
cp "${breezerc}" "${fake_root}/etc/skel/.config/breezerc"
legacy_cfg="${fake_root}/home/thorch/.config/plasma-org.kde.plasma.desktop-appletsrc"
legacy_autostart="${fake_root}/home/thorch/.config/autostart/org.thorch.DesktopActionDrawer.desktop"
legacy_plasmarc="${fake_root}/home/thorch/.config/plasmarc"
legacy_kwinrc="${fake_root}/home/thorch/.config/kwinrc"
mkdir -p "$(dirname "${legacy_cfg}")" "$(dirname "${legacy_autostart}")"

cat >"${legacy_cfg}" <<'EOF'
[Containments][1]
lastScreen=0
plugin=org.kde.plasma.folder

[Containments][2]
ItemGeometries-620x540=Applet-24:0,0,620,512,0;
ItemGeometriesHorizontal=Applet-24:0,0,620,512,0;
lastScreen=1
plugin=org.kde.plasma.folder

[Containments][2][Applets][24]
immutability=1
plugin=org.thorch.controlcenter

[Containments][23]
activityId=
formfactor=2
lastScreen=1
location=3
plugin=org.kde.plasma.mobile.panel

[ScreenMapping]
screenMapping=
EOF

cat >"${legacy_autostart}" <<'EOF'
[Desktop Entry]
Exec=/usr/lib/thorch-desktop-action-drawer
EOF

cat >"${legacy_plasmarc}" <<'EOF'
[Theme]
name=thorch-oled
EOF

cat >"${legacy_kwinrc}" <<'EOF'
[Plugins]
gamecontrollerEnabled=false
EOF

chmod 0640 "${legacy_cfg}"

THORCH_INSTALL_ROOT="${fake_root}" \
THORCH_HOME_ROOT="${fake_root}/home" \
  bash -c '
    vercmp() {
      if [[ "$1" == "$2" ]]; then printf "0\n"; else printf -- "-1\n"; fi
    }
    source "$1"
    post_upgrade "1-45" "1-44"
  ' _ "${install_script}"

[[ ! -e "${legacy_autostart}" ]] ||
  fail "upgrade did not remove legacy DesktopActionDrawer user autostart"
if grep -Fq 'org.kde.plasma.mobile.panel' "${legacy_cfg}"; then
  fail "upgrade did not remove legacy org.kde.plasma.mobile.panel containment"
fi
if grep -Fq 'plugin=org.thorch.controlcenter' "${legacy_cfg}"; then
  fail "upgrade did not remove floating org.thorch.controlcenter applet from DSI-1"
fi
if grep -Fq 'Applet-24:' "${legacy_cfg}"; then
  fail "upgrade did not clean Applet-24 geometry entry"
fi
[[ "$(file_mode "${legacy_cfg}")" == 640 ]] ||
  fail "upgrade did not preserve appletsrc file permissions"
[[ -f "${fake_root}/home/thorch/.config/breezerc" ]] ||
  fail "upgrade did not seed touch-friendly breezerc"
grep -Fqx 'name=default' "${legacy_plasmarc}" ||
  fail "upgrade did not migrate plasmarc from thorch-oled to adaptive default"
grep -Fqx 'TabletMode=on' "${legacy_kwinrc}" ||
  fail "upgrade did not enable TabletMode=on in kwinrc"

printf 'thorch bottom shell checks passed\n'
