#!/usr/bin/env bash
# Exports the Mac game (Apple silicon and Intel) to exports/macos/. Needs the matching
# export templates. Works on Mac and Linux.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p exports/macos
"${GODOT:-godot}" --headless --export-release "macOS" exports/macos/PlotPlanet.zip
