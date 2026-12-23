#!/usr/bin/env bash
# Exports the Windows game to exports/windows/. Needs the matching export templates.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p exports/windows
GODOT="${GODOT:-godot}"
# The very first import crashes on exit with the terrain add-on, so allow one retry.
"$GODOT" --headless --import >/dev/null 2>&1 || "$GODOT" --headless --import >/dev/null
"$GODOT" --headless --export-release "Windows Desktop" exports/windows/PlotPlanet.exe
