#!/usr/bin/env bash
# Watch it in a window (close the window or press Ctrl+C to quit). Created By Shane BlackbuRn
# Usage: ./run_demo.sh [sprite|mesh3d] [people] [px]      e.g.  ./run_demo.sh sprite 250 80   (GPU=nvidia also works)
source "$(dirname "$0")/_env.sh"; cd "$HERE"
exec "$BIN" --audio-driver Dummy -- --assets="$HERE/assets" --mode="${1:-sprite}" --count="${2:-250}" --px="${3:-80}" --interactive=1
