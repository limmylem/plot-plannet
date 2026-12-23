#!/usr/bin/env bash
# Runs every test. Set GODOT if the engine isn't on your PATH as "godot".
# Tests that open the real world are slow, so each runs in its own copy of the
# engine at the same time as the rest.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
LOGS="$(mktemp -d)"
trap 'rm -rf "$LOGS"' EXIT
SLOW="res://tests/world/test_game_world.gd res://tests/world/test_gathering.gd res://tests/net/test_session.gd res://tests/plots/test_plots_in_world.gd"

# The very first import crashes on exit with the terrain add-on, after its work is done.
# A second pass is clean, so only a second failure counts.
"$GODOT" --headless --import >"$LOGS/import" 2>&1 ||
	"$GODOT" --headless --import >"$LOGS/import" 2>&1 || { cat "$LOGS/import"; exit 1; }

quick=""
for file in $(find tests -name "test_*.gd" | sort); do
	case " $SLOW " in
	*" res://$file "*) ;;
	*) quick="$quick,res://$file" ;;
	esac
done

pids=()
number=0
for group in "${quick#,}" $SLOW; do
	number=$((number + 1))
	"$GODOT" --headless -s res://addons/gut/gut_cmdln.gd -gdir= -gtest="$group" >"$LOGS/$number.log" 2>&1 &
	pids+=($!)
done
# Two real copies of the game, playing together.
"$GODOT" --headless -- --coop-test >"$LOGS/coop.log" 2>&1 &
coop=$!
code=0
for i in "${!pids[@]}"; do
	wait "${pids[$i]}" || code=1
	cat "$LOGS/$((i + 1)).log"
done

wait "$coop" || code=1
cat "$LOGS/coop.log"

# GUT skips a test file that doesn't compile, so treat that as a failure too.
if grep -qE "SCRIPT ERROR|Parse Error" "$LOGS"/*.log; then
	echo "FAILED: a script did not compile or crashed"
	exit 1
fi
[ "$code" = 0 ] && echo "ALL TESTS PASSED" || echo "FAILED"
exit "$code"
