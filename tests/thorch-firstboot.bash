#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pkg="${root}/packages/thorch-firstboot"
helper="${pkg}/payload/usr/lib/thorch/thorch-firstboot-apply"
autostart="${pkg}/payload/etc/xdg/autostart/thorch-firstboot.desktop"
app_desktop="${pkg}/payload/usr/share/applications/thorch-firstboot.desktop"
policy="${pkg}/payload/usr/share/polkit-1/actions/org.thorch.firstboot.policy"
rules="${pkg}/payload/usr/share/polkit-1/rules.d/48-thorch-firstboot.rules"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

[[ -x "${helper}" ]] || fail "thorch-firstboot-apply is missing or not executable"
for f in "${autostart}" "${app_desktop}"; do
  desktop-file-validate "${f}" || fail "desktop-file-validate failed for ${f}"
done
grep -q '/usr/lib/thorch/thorch-firstboot-apply' "${policy}" ||
  fail "Polkit policy does not annotate thorch-firstboot-apply"
grep -q 'subject.isInGroup("wheel")' "${rules}" ||
  fail "Polkit rule does not gate on wheel group"
grep -q '/var/lib/thorch/firstboot.done' "${rules}" ||
  fail "Polkit rule does not restrict auto-approval to before completion"

if grep -RInE '1234' "${pkg}"; then
  fail "thorch-firstboot still contains legacy 1234 password string"
fi

install -d "${tmp}/bin" "${tmp}/zoneinfo/Pacific"
: > "${tmp}/zoneinfo/Pacific/Auckland"
printf 'thorch:x:1000:1000::/home/thorch:/bin/bash\nroot:x:0:0::/root:/bin/bash\n' > "${tmp}/passwd"
printf 'wheel:x:998:thorch\n' > "${tmp}/group"

for tool in timedatectl hostnamectl; do
  cat > "${tmp}/bin/${tool}" <<EOF
#!/usr/bin/env bash
printf '%s %s\n' "${tool}" "\$*" >> "${tmp}/calls.log"
EOF
  chmod 755 "${tmp}/bin/${tool}"
done
cat > "${tmp}/bin/chpasswd" <<EOF
#!/usr/bin/env bash
cat >> "${tmp}/chpasswd.log"
EOF
chmod 755 "${tmp}/bin/chpasswd"

run_apply() {
  THORCH_FIRSTBOOT_DONE_FILE="${tmp}/state/firstboot.done" \
  THORCH_FIRSTBOOT_ZONEINFO_DIR="${tmp}/zoneinfo" \
  THORCH_FIRSTBOOT_TIMEDATECTL="${tmp}/bin/timedatectl" \
  THORCH_FIRSTBOOT_HOSTNAMECTL="${tmp}/bin/hostnamectl" \
  THORCH_FIRSTBOOT_CHPASSWD="${tmp}/bin/chpasswd" \
  THORCH_FIRSTBOOT_PASSWD_FILE="${tmp}/passwd" \
  THORCH_FIRSTBOOT_GROUP_FILE="${tmp}/group" \
    "${helper}" "$@"
}

# Reject traversal timezone, bad hostname, empty password, and root/non-wheel user
if run_apply --timezone ../../etc/passwd >/dev/null 2>&1; then
  fail "thorch-firstboot-apply accepted path traversal in timezone"
fi
if run_apply --hostname 'bad host!' >/dev/null 2>&1; then
  fail "thorch-firstboot-apply accepted invalid hostname"
fi
if printf '\n' | run_apply --user thorch --password-stdin >/dev/null 2>&1; then
  fail "thorch-firstboot-apply accepted an empty password"
fi
if printf 'secret\n' | run_apply --user root --password-stdin >/dev/null 2>&1; then
  fail "thorch-firstboot-apply allowed changing root password"
fi

# PKGBUILD must install thorch-firstboot into /usr/bin to match desktop entries
grep -Fq -- '-DCMAKE_INSTALL_PREFIX=/usr' "${pkg}/PKGBUILD" ||
  fail "thorch-firstboot PKGBUILD does not install binary into /usr/bin"

# Valid run sets timezone, hostname, user password, and writes completion sentinel
printf 'newpass123\n' | run_apply --timezone Pacific/Auckland --hostname thor-handheld --user thorch --password-stdin

grep -qx 'timedatectl set-timezone Pacific/Auckland' "${tmp}/calls.log" ||
  fail "thorch-firstboot-apply did not invoke timedatectl"
grep -qx 'hostnamectl set-hostname thor-handheld' "${tmp}/calls.log" ||
  fail "thorch-firstboot-apply did not invoke hostnamectl"
grep -qx 'thorch:newpass123' "${tmp}/chpasswd.log" ||
  fail "thorch-firstboot-apply did not pass new password to chpasswd"
grep -q '^completed=' "${tmp}/state/firstboot.done" ||
  fail "thorch-firstboot-apply did not write completion sentinel"

# Skip mode (no args) still marks completion sentinel cleanly
rm -f "${tmp}/state/firstboot.done"
run_apply
grep -q '^completed=' "${tmp}/state/firstboot.done" ||
  fail "skip run did not create completion sentinel"

printf 'ok\n'
