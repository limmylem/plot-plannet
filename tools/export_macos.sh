#!/usr/bin/env bash
# Exports the Mac game (Apple silicon and Intel) to exports/macos/. Needs the matching
# export templates. Works on Mac and Linux.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p exports/macos
GODOT="${GODOT:-godot}"
# The very first import crashes on exit with the terrain add-on, so allow one retry.
"$GODOT" --headless --import >/dev/null 2>&1 || "$GODOT" --headless --import >/dev/null
"$GODOT" --headless --export-release "macOS" exports/macos/PlotPlanet.zip
