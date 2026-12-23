#!/usr/bin/env bash
# Runs every test. Set GODOT if the engine isn't on your PATH as "godot".
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT

# The very first import crashes on exit with the terrain add-on, after its work is done.
# A second pass is clean, so only a second failure counts.
"$GODOT" --headless --import >"$LOG" 2>&1 ||
	"$GODOT" --headless --import >"$LOG" 2>&1 || { cat "$LOG"; exit 1; }
"$GODOT" --headless -s res://addons/gut/gut_cmdln.gd 2>&1 | tee "$LOG"
code=${PIPESTATUS[0]}

# GUT skips a test file that doesn't compile, so treat that as a failure too.
if grep -qE "SCRIPT ERROR|Parse Error" "$LOG"; then
	echo "FAILED: a script did not compile or crashed"
	exit 1
fi
exit "$code"
