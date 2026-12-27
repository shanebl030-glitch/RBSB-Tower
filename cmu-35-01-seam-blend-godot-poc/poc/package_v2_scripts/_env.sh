# Sourced by the run_*.sh scripts. Keeps EVERYTHING this program writes inside ./profile
# (Godot profile + log, Mesa and NVIDIA shader caches). Nothing is written to your home folder,
# your game's data, or system settings. Created By Shane BlackbuRn
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ "$(id -u)" == "0" ]]; then echo "Please run as your normal user, not root/sudo."; exit 1; fi
export XDG_DATA_HOME="$HERE/profile/data" XDG_CONFIG_HOME="$HERE/profile/config" XDG_CACHE_HOME="$HERE/profile/cache"
export MESA_SHADER_CACHE_DIR="$HERE/profile/cache/mesa" __GL_SHADER_DISK_CACHE_PATH="$HERE/profile/cache/nvidia"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$MESA_SHADER_CACHE_DIR" "$__GL_SHADER_DISK_CACHE_PATH"
BIN="$HERE/rbsb_char_poc.x86_64"; chmod u+x "$BIN"
# GPU choice for THIS process only (no system-wide change). default = whatever the desktop uses (usually Intel on hybrid laptops)
GPU="${GPU:-default}"
case "$GPU" in
  default) unset __NV_PRIME_RENDER_OFFLOAD __GLX_VENDOR_LIBRARY_NAME; export RBSB_GPU_LABEL=default ;;
  nvidia)  export __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia RBSB_GPU_LABEL=nvidia ;;
  *) echo "GPU must be default or nvidia"; exit 1 ;;
esac
