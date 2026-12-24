#!/usr/bin/env bash
# Runs every test. Set GODOT if the engine isn't on your PATH as "godot".
# Tests that open the real world are slow, so each runs in its own copy of the
# engine at the same time as the rest. Some processor cores stay free, because worlds
# load too slowly on a full computer, and then tests fail for no good reason.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
LOGS="$(mktemp -d)"
trap 'rm -rf "$LOGS"' EXIT
JOBS="${JOBS:-$(($(getconf _NPROCESSORS_ONLN) * 3 / 4))}"
[ "$JOBS" -lt 1 ] && JOBS=1
SLOW="res://tests/world/test_game_world.gd res://tests/world/test_gathering.gd res://tests/net/test_session.gd res://tests/plots/test_plots_in_world.gd res://tests/build/test_building.gd res://tests/machines/test_machines.gd res://tests/machines/test_moving.gd res://tests/machines/test_logic.gd res://tests/designs/test_designs_in_world.gd res://tests/designs/test_blueprints_in_world.gd"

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

# Two real copies of the game, playing together and in one kart, and then everything else.
code=0
run() {
	local name="$1"
	shift
	"$GODOT" --headless "$@" >"$LOGS/$name.log" 2>&1 || touch "$LOGS/failed"
}
{ run coop -- --coop-test; run ride -- --ride-test; } &
number=0
for group in $SLOW "${quick#,}"; do
	while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do sleep 0.2; done
	number=$((number + 1))
	run "$number" -s res://addons/gut/gut_cmdln.gd -gdir= -gtest="$group" &
done
wait
for log in "$LOGS"/*.log; do cat "$log"; done
[ -e "$LOGS/failed" ] && code=1

# GUT skips a test file that doesn't compile, so treat that as a failure too.
if grep -qE "SCRIPT ERROR|Parse Error" "$LOGS"/*.log; then
	echo "FAILED: a script did not compile or crashed"
	exit 1
fi
[ "$code" = 0 ] && echo "ALL TESTS PASSED" || echo "FAILED"
exit "$code"
