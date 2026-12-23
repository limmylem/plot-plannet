#!/usr/bin/env bash
# Exports the Windows game to exports/windows/. Needs the matching export templates.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p exports/windows
"${GODOT:-godot}" --headless --export-release "Windows Desktop" exports/windows/PlotPlanet.exe
