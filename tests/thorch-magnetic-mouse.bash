#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pkg="${root}/packages/thorch-magnetic-mouse"
manifest="${root}/manifests/packages.json"
profile="${root}/packages/thorch-inputplumber/payload/usr/share/inputplumber/profiles/thorch-desktop-mouse.yaml"
tools_qml="${root}/packages/thorch-tools/qml/Main.qml"
tools_h="${root}/packages/thorch-tools/app/toolsbackend.h"
tools_cpp="${root}/packages/thorch-tools/app/toolsbackend.cpp"
unit="${pkg}/payload/usr/lib/systemd/user/thorch-a11y-indexer.service"
preset_file="${pkg}/payload/usr/lib/systemd/user-preset/80-thorch-magnetic-mouse.preset"
install_hook="${pkg}/thorch-magnetic-mouse.install"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

python3 - "${manifest}" "${pkg}/plugin/metadata.json" "${profile}" <<'PY'
import json
import pathlib
import re
import sys

manifest_data = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
pkgs = manifest_data["packages"]
names = [entry["name"] for entry in pkgs]
by_name = {entry["name"]: entry for entry in pkgs}

assert "thorch-magnetic-mouse" in by_name, "thorch-magnetic-mouse missing from manifests/packages.json"
entry = by_name["thorch-magnetic-mouse"]
assert entry["path"] == "packages/thorch-magnetic-mouse", f"unexpected path: {entry['path']}"
if "scope" in entry:
    assert entry["scope"] == "shared", f"unexpected scope: {entry['scope']}"
for prof in ("build", "image", "release"):
    assert prof in entry["profiles"], f"thorch-magnetic-mouse missing {prof} profile"
assert names.index("thorch-kwin") < names.index("thorch-magnetic-mouse"), (
    "thorch-magnetic-mouse must be ordered after thorch-kwin"
)
assert names.index("thorch-inputplumber") < names.index("thorch-magnetic-mouse"), (
    "thorch-magnetic-mouse must be ordered after thorch-inputplumber"
)

meta = json.loads(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8"))
kp = meta.get("KPlugin", {})
assert kp.get("EnabledByDefault") is True, "metadata.json must set EnabledByDefault=true"
assert kp.get("Version"), "metadata.json missing Version"
assert kp.get("License"), "metadata.json missing License"

prof_text = pathlib.Path(sys.argv[3]).read_text(encoding="utf-8")
for direction, ev in (("up", "ui_up"), ("down", "ui_down"), ("left", "ui_left"), ("right", "ui_right")):
    matches = re.findall(
        rf"name:\s*LeftStick\s+direction:\s*{direction}\s+deadzone:\s*[0-9.]+\s+target_events:\s*-\s*dbus:\s*{ev}\b",
        prof_text,
    )
    assert len(matches) == 1, f"expected 1 LeftStick {direction} -> dbus:{ev} mapping, found {len(matches)}"
for dpad, key in (("DPadUp", "KeyUp"), ("DPadDown", "KeyDown"), ("DPadLeft", "KeyLeft"), ("DPadRight", "KeyRight")):
    assert re.search(rf"button:\s*{dpad}\s+target_events:\s*-\s*keyboard:\s*{key}\b", prof_text), (
        f"missing {dpad} -> keyboard:{key} mapping"
    )
PY

grep -q '^install=thorch-magnetic-mouse\.install$' "${pkg}/PKGBUILD" ||
  fail "PKGBUILD missing thorch-magnetic-mouse.install hook"
grep -q 'thorch-kwin' "${pkg}/PKGBUILD" ||
  fail "PKGBUILD missing thorch-kwin dependency"
grep -q 'at-spi2-core' "${pkg}/PKGBUILD" ||
  fail "PKGBUILD missing at-spi2-core dependency"
grep -q 'qt6-tools' "${pkg}/PKGBUILD" ||
  fail "PKGBUILD missing qt6-tools dependency for thorch-magneticctl"
grep -q 'vulkan-headers' "${pkg}/PKGBUILD" ||
  fail "PKGBUILD missing vulkan-headers makedepends"
grep -q 'pacman -Q thorch-kwin' "${pkg}/PKGBUILD" ||
  fail "PKGBUILD missing exact thorch-kwin ABI version pin in package()"

grep -qx 'enable thorch-a11y-indexer.service' "${preset_file}" ||
  fail "user preset does not enable thorch-a11y-indexer.service"
grep -q '^ExecStart=/usr/lib/thorch-a11y-indexer$' "${unit}" ||
  fail "user unit does not point to /usr/lib/thorch-a11y-indexer"
grep -q '^WantedBy=plasma-workspace\.target$' "${unit}" ||
  fail "user unit must target plasma-workspace.target"
grep -q '^Wants=at-spi-dbus-bus\.service$' "${unit}" ||
  fail "user unit must declare Wants=at-spi-dbus-bus.service"
grep -q '^ConditionEnvironment=WAYLAND_DISPLAY$' "${unit}" ||
  fail "user unit must guard on ConditionEnvironment=WAYLAND_DISPLAY"
grep -q '^MemoryMax=128M$' "${unit}" ||
  fail "user unit missing MemoryMax=128M resource cap"

# Verify thorch-tools uses async Qt6::DBus (not blocking QProcess::waitForFinished for magnetic status)
grep -q 'magneticPreset' "${tools_h}" || fail "toolsbackend.h missing magneticPreset property"
grep -q 'QDBusPendingCallWatcher' "${tools_cpp}" || fail "toolsbackend.cpp does not use async D-Bus"
if grep -q 'thorch-magneticctl' "${tools_cpp}"; then
  fail "toolsbackend.cpp still spawns synchronous thorch-magneticctl subprocesses"
fi
grep -q 'Target Assist (Magnetic Snapping)' "${tools_qml}" || fail "Main.qml missing Target Assist settings UI"
grep -q 'Smooth Scroll:' "${tools_qml}" || fail "Main.qml missing Smooth Scroll toggle"
grep -q 'loadMagneticPlugin()' "${tools_qml}" || fail "Main.qml missing Load Plugin fallback button"

# Verify .install lifecycle hooks: post_install presets, post_upgrade never re-presets, pre_remove disables
bash -n "${install_hook}" || fail "thorch-magnetic-mouse.install has bash syntax errors"
python3 - "${install_hook}" <<'PY'
import pathlib
import re
import sys

text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
def fn_body(name):
    m = re.search(rf"(?ms)^{name}\(\)\s*\{{(.*?)^\}}", text)
    assert m, f"missing {name}() in .install"
    return "\n".join(line for line in m.group(1).splitlines() if not line.lstrip().startswith("#"))

assert "systemctl --global preset thorch-a11y-indexer.service" in fn_body("post_install")
assert "preset" not in fn_body("post_upgrade"), "post_upgrade must not re-run preset and clobber admin disable"
assert "systemctl --global disable thorch-a11y-indexer.service" in fn_body("pre_remove")
PY

# Exercise thorch-magneticctl against a fake qdbus6 binary (happy paths + negative validation + failure safety)
bash -n "${pkg}/cli/thorch-magneticctl" || fail "thorch-magneticctl has bash syntax errors"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

cat > "${tmp_dir}/qdbus6" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${MOCK_LOG}"
if [[ "${MOCK_FAIL:-0}" == "1" ]]; then
  printf "Service 'org.thorch.MagneticMouse' does not exist.\n" >&2
  exit 1
fi
if [[ "$*" == *"statusJson"* ]]; then
  printf '{"enabled":true,"preset":"balanced"}\n'
elif [[ "$*" == *"org.thorch.MagneticMouse.enabled"* ]]; then
  printf '%s\n' "${MOCK_ENABLED:-true}"
elif [[ "$*" == *"LoadPlugin"* ]]; then
  printf '%s\n' "${MOCK_LOAD:-true}"
fi
EOF
chmod +x "${tmp_dir}/qdbus6"

export MOCK_LOG="${tmp_dir}/qdbus.log"
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" status >/dev/null
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" on
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" off
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" toggle >/dev/null
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" preset strong
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" halo on
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" haptics off
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" scroll on
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" scroll invert on
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" scroll tune 1.2 0.18 0.15
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" tune 36 0.28 0.72 0.45 0.34
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" clicks off
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" stabilize on
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" portal on
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" settle off
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" jump right
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" reindex
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" load >/dev/null
PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" unload

grep -q 'org.thorch.MagneticMouse.setPreset strong' "${MOCK_LOG}" ||
  fail "thorch-magneticctl preset did not invoke setPreset"
grep -q 'org.thorch.MagneticMouse.setScrollEnabled true' "${MOCK_LOG}" ||
  fail "thorch-magneticctl scroll on did not invoke setScrollEnabled"
grep -q 'org.thorch.MagneticMouse.setScrollInverted true' "${MOCK_LOG}" ||
  fail "thorch-magneticctl scroll invert did not invoke setScrollInverted"
grep -q 'org.thorch.MagneticMouse.setScrollTuning 1.2 0.18 0.15' "${MOCK_LOG}" ||
  fail "thorch-magneticctl scroll tune did not invoke setScrollTuning"
grep -q 'org.thorch.MagneticMouse.setClickHaptics false' "${MOCK_LOG}" ||
  fail "thorch-magneticctl clicks off did not invoke setClickHaptics"
grep -q 'org.thorch.MagneticMouse.jumpDirection 1 0' "${MOCK_LOG}" ||
  fail "thorch-magneticctl jump right did not invoke jumpDirection"

# Negative argument validation: must exit 2 and make ZERO qdbus6 calls
: > "${MOCK_LOG}"
for bad_cmd in \
  "halo foo" \
  "haptics yes" \
  "clicks 1" \
  "scroll invert bogus" \
  "preset bogus" \
  "preset strong extra" \
  "status extra" \
  "scroll on extra" \
  "tune abc 0.28 0.72 0.45 0.34" \
  "scroll tune -1 0.20 0.16" \
  "scroll tune NaN 0.20 0.16" \
  "jump diagonal"; do
  rc=0
  # shellcheck disable=SC2086
  PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" ${bad_cmd} >/dev/null 2>&1 || rc=$?
  (( rc == 2 )) || fail "expected exit 2 for invalid args '${bad_cmd}', got ${rc}"
done
[[ ! -s "${MOCK_LOG}" ]] || fail "invalid CLI args still invoked qdbus6: $(cat "${MOCK_LOG}")"

# D-Bus failure must NOT fall through from 'on' to 'false'
: > "${MOCK_LOG}"
rc=0
MOCK_FAIL=1 PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" haptics on >/dev/null 2>&1 || rc=$?
(( rc != 0 )) || fail "haptics on succeeded when qdbus6 failed"
[[ "$(wc -l < "${MOCK_LOG}")" -eq 1 ]] || fail "failing 'haptics on' issued multiple qdbus6 calls (&&/|| fallthrough bug)"
! grep -q 'setHaptics false' "${MOCK_LOG}" || fail "failing 'haptics on' inverted intent to false"

# LoadPlugin returning false must exit non-zero
rc=0
MOCK_LOAD=false PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" load >/dev/null 2>&1 || rc=$?
(( rc != 0 )) || fail "load succeeded when KWin LoadPlugin returned false"

# toggle with unexpected output must exit non-zero
rc=0
MOCK_ENABLED=bogus PATH="${tmp_dir}:${PATH}" "${pkg}/cli/thorch-magneticctl" toggle >/dev/null 2>&1 || rc=$?
(( rc != 0 )) || fail "toggle succeeded on unexpected enabled output"

printf 'ok\n'
