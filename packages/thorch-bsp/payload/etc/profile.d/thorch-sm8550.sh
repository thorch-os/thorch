# shellcheck shell=sh
# SM8550 / AYN Thor session defaults.
export GAMESCOPE_INTERNAL_DEVICE_ID="${GAMESCOPE_INTERNAL_DEVICE_ID:-thor}"
export STEAMLINK_V4L2_RESET_AFTER_LAST_BUF="${STEAMLINK_V4L2_RESET_AFTER_LAST_BUF:-1}"
# Keep persistent shader cache out of the 512 MiB volatile ~/.cache tmpfs.
export MESA_SHADER_CACHE_DIR="${MESA_SHADER_CACHE_DIR:-${HOME}/.local/share/mesa_shader_cache}"
export MESA_SHADER_CACHE_MAX_SIZE="${MESA_SHADER_CACHE_MAX_SIZE:-1G}"
