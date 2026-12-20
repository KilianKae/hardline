#!/bin/sh
# Teeterline's headless tests, one after another (never more than one Godot
# at a time). Fails if any test exits non-zero or logs a SCRIPT ERROR, a
# compile error or a leak, including errors raised before a test script
# starts, which the in-process watcher (tests/stack_error_watch.gd) can't see.
#   GODOT=/path/to/godot tests/stack_tests.sh [--quick]
# --quick: feel tests with 2 runs per profile instead of 6.
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
cd "$(dirname "$0")/.." || exit 1
RUNS=6
[ "$1" = "--quick" ] && RUNS=2
FAST="--headless --fixed-fps 60 --frame-delay 0 --path ."
status=0
run() {
	name=$1; shift
	out=$("$GODOT" "$@" 2>&1)
	code=$?
	bad=$(printf '%s\n' "$out" | grep -E "SCRIPT ERROR|Compile Error|Parse Error|Failed to load script|leaked at exit|still in use at exit")
	summary=$(printf '%s\n' "$out" | grep -E "^\[stack-(test|feel|first30)\].*(PASS|FAIL|all passed|beats|finished|standing)" | tail -12)
	if [ $code -ne 0 ] || [ -n "$bad" ]; then
		echo "FAIL $name (exit $code)"
		[ -n "$bad" ] && printf '%s\n' "$bad" | head -10 | sed 's/^/    /'
		printf '%s\n' "$out" | grep -E "FAIL" | head -10 | sed 's/^/    /'
		status=1
	else
		echo "ok   $name"
	fi
	[ -n "$summary" ] && printf '%s\n' "$summary" | sed 's/^/    /'
}
run sim         $FAST -s res://tests/stack_sim_test.gd
run feel-race   $FAST -s res://tests/stack_feel_test.gd -- --mode=race --runs=$RUNS --profiles=idle,novice,casual,expert
run feel-surv   $FAST -s res://tests/stack_feel_test.gd -- --mode=survival --runs=$RUNS
run first30     --headless --path . -s res://tests/stack_first30_test.gd
run first30-drop --headless --path . -s res://tests/stack_first30_test.gd -- --drop
exit $status
