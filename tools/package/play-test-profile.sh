#!/usr/bin/env bash
# RBSB-Tower test-profile launcher - Created By Shane BlackbuRn
#
# Starts the game with its own saves, settings and logs in ./test-profile inside this folder,
# so testing a development build never reads or changes your normal saves in
# ~/.local/share/RBSB-Tower/. Delete the folder to forget everything this build saved.
#
# Usage:  ./play-test-profile.sh [game options]     e.g.  ./play-test-profile.sh --fullscreen
# NVIDIA laptop GPU (PRIME render offload), for this run only:
#         __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia ./play-test-profile.sh
#
# How: the game keeps its data under $XDG_DATA_HOME/RBSB-Tower (Linux standard; default
# ~/.local/share). This script points XDG_DATA_HOME at ./test-profile for the game process only.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
export XDG_DATA_HOME="$HERE/test-profile"
mkdir -p "$XDG_DATA_HOME"
echo "RBSB-Tower test profile: saves and settings in $XDG_DATA_HOME/RBSB-Tower"
exec "$HERE/RBSB-Tower.x86_64" "$@"
