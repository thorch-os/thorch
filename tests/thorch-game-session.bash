#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bin="${root}/packages/thorch-gaming-installers/payload/usr/bin"
sessionctl="${root}/packages/thorch-kde-defaults/payload/usr/bin/thorch-sessionctl"
entry="${root}/packages/thorch-gaming-installers/payload/usr/share/wayland-sessions/thorch-game-session.desktop"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  [[ ! -f "${tmp}/calls" ]] || cat "${tmp}/calls" >&2
  exit 1
}

fake() {
  cat > "${tmp}/bin/$1"
  chmod 755 "${tmp}/bin/$1"
}

mkdir -p "${tmp}/bin" "${tmp}/runtime" "${tmp}/home/.fex-emu/RootFS/ArchLinux/usr/lib"
export FAKE="${tmp}" HOME="${tmp}/home" XDG_RUNTIME_DIR="${tmp}/runtime" XDG_STATE_HOME="${tmp}/state"
export PATH="${tmp}/bin:${PATH}"
unset GAMESCOPE_WAYLAND_DISPLAY WAYLAND_DISPLAY

for name in systemctl proptest find pkill sudo thorch-mousectl; do
  fake "${name}" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
done
fake pgrep <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
fake qdbus6 <<'EOF'
#!/usr/bin/env bash
printf 'qdbus6 %s\n' "$*" >> "${FAKE}/calls"
[[ ! -e "${FAKE}/refuse-logout" ]]
EOF
fake systemd-run <<'EOF'
#!/usr/bin/env bash
printf 'systemd-run %s\n' "$*" >> "${FAKE}/calls"
EOF

# The first Plasma asks for Game Mode through the real thorch-steamos-mode, the second one logs out.
fake plasma <<EOF
#!/usr/bin/env bash
echo plasma >> "\${FAKE}/calls"
[[ "\$(grep -c '^plasma\$' "\${FAKE}/calls")" -gt 1 ]] || "${bin}/thorch-steamos-mode" start
EOF
fake steamos-mode <<'EOF'
#!/usr/bin/env bash
printf 'steamos-mode %s %s\n' "$1" "${THORCH_STEAMOS_GAMESCOPE_BACKEND:-}" >> "${FAKE}/calls"
[[ "$1" != run ]] || exit 1
EOF
fake launcher <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
printf '[Desktop Entry]\nExec=%s/bin/plasma\n' "${tmp}" > "${tmp}/plasma.desktop"
export THORCH_GAME_SESSION_PLASMA="${tmp}/plasma.desktop"
export THORCH_GAME_SESSION_STEAMOS_MODE="${tmp}/bin/steamos-mode"
export THORCH_STEAMOS_LAUNCHER="${tmp}/bin/launcher"

timeout 60 "${bin}/thorch-game-session" >/dev/null 2>&1 || fail "the session must end cleanly on a Plasma logout"
cat > "${tmp}/expected" <<'EOF'
plasma
qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logout
steamos-mode run drm
steamos-mode stop 
plasma
EOF
diff "${tmp}/expected" "${tmp}/calls" || fail "a failed Game Mode must return to Plasma once"
[[ ! -e "${tmp}/runtime/thorch-game-session.pid" ]] || fail "the session must remove its pid file"

# A stand-in for a running session: its command line names thorch-game-session.
bash -c 'sleep 60; :' thorch-game-session &
session_pid=$!
trap 'kill "${session_pid}" 2>/dev/null || true; rm -rf "${tmp}"' EXIT
printf '%s\n' "${session_pid}" > "${tmp}/runtime/thorch-game-session.pid"

touch "${tmp}/refuse-logout"
if "${bin}/thorch-steamos-mode" start >/dev/null 2>&1; then
  fail "start must fail when Plasma refuses the logout"
fi
[[ ! -e "${tmp}/runtime/thorch-game-session.request" ]] || fail "a refused logout must drop the request"

if "${bin}/thorch-steamos-mode" enable >/dev/null 2>&1; then
  fail "autostart must be refused, it would loop back into Game Mode"
fi

: > "${tmp}/calls"
GAMESCOPE_WAYLAND_DISPLAY=gamescope-0 "${bin}/thorch-steamos-mode" stop
grep -qx 'systemd-run --user --collect --quiet /usr/bin/thorch-steamos-mode stop' "${tmp}/calls" ||
  fail "a stop from inside gamescope must run outside of it"

# gamescope gets the top panel, the lease and the ignored touchscreen only with the drm backend.
steam_dir="${HOME}/.local/share/Steam/steamrtarm64"
mkdir -p "${steam_dir}"
printf '#!/usr/bin/env bash\n' > "${steam_dir}/steam"
chmod 755 "${steam_dir}/steam"
fake gamescope <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == --help ]]; then
  echo "  --lease-connector"
else
  printf 'gamescope %s\n' "$*" >> "${FAKE}/calls"
fi
EOF
for backend in drm nested; do
  : > "${tmp}/calls"
  THORCH_STEAM_MODE=deck THORCH_STEAM_USE_GAMESCOPE=1 THORCH_STEAM_GAMESCOPE_BACKEND="${backend}" \
    THORCH_STEAM_NO_AUTO_BOOTSTRAP=1 THORCH_FEX_BINFMT_HELPER="${tmp}/bin/sudo" \
    "${bin}/thorch-start-steam-arm64" >/dev/null 2>&1 || fail "the ${backend} launch failed"
  if [[ "${backend}" == drm ]]; then
    grep -q -- '--backend drm --prefer-output DSI-2 --force-orientation right --lease-connector DSI-1 --ignore-touch-device bottom_touchscreen -- ' \
      "${tmp}/calls" || fail "the drm launch lacks the panel and lease arguments"
  else
    ! grep -qE -- '--lease-connector|--prefer-output|--backend' "${tmp}/calls" || fail "the nested launch changed"
  fi
done

test_root="${tmp}/root"
mkdir -p "${test_root}/etc/sddm.conf.d" "${test_root}/usr/share/wayland-sessions"
printf 'alice:x:1000:1000:Alice:/home/alice:/bin/bash\n' > "${test_root}/etc/passwd"
cp "${entry}" "${test_root}/usr/share/wayland-sessions/"
THORCH_SESSIONCTL_ROOT="${test_root}" "${sessionctl}" set desktop-game --user alice --no-restart >/dev/null
grep -qx 'Session=thorch-game-session.desktop' "${test_root}/etc/sddm.conf.d/90-thorch-local.conf" ||
  fail "desktop-game must select the thorch-game-session entry"

printf 'thorch game session checks passed\n'
