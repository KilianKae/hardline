#!/usr/bin/env bash
# The headless rule tests that must pass before an automatic release
# (.github/workflows/release.yml), several at a time:
#
#   tools/quick_tests.sh              all of them
#   tools/quick_tests.sh feud_sim     only these
#
# JOBS (default 3) at once, LIMIT (default 240) seconds each. A test fails on a
# non-zero exit, a script error in its log, or running out of time. The slow
# balance and "human" tests, and the ones that need a window, are not here.
set -uo pipefail
export GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
export LIMIT=${LIMIT:-240}
SELF=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
cd "$(dirname "$0")/.."

TESTS="belt_sim proto updater skill_ladder dice_rules feud_sim feud_path feud_net artillery_sim
frontline_sim golf_sim keep_sim marble pitline_sim pull_sim race_sim slap_sim stack_sim
sumo_sim swerve_sim tilt_sim"

if [[ "${1:-}" == --one ]]; then
	start=$SECONDS
	# Some need a fixed frame rate: their header's command line says so.
	fps=$(grep -m 1 -oE -- '--fixed-fps [0-9]+' "tests/$2_test.gd" || true)
	out=$(perl -e 'alarm shift; exec @ARGV' "$LIMIT" "$GODOT" --headless $fps --path . -s "res://tests/$2_test.gd" 2>&1)
	code=$?
	if [[ $code == 0 ]] && ! grep -qE "SCRIPT ERROR|Parse Error" <<<"$out"; then
		echo "ok    $2 ($((SECONDS - start)) s)"
		exit 0
	fi
	[[ $code == 142 ]] && why="over $LIMIT s" || why="exit $code"
	printf 'FAIL  %s (%s, %s s)\n%s\n' "$2" "$why" "$((SECONDS - start))" "$(tail -25 <<<"$out")"
	exit 1
fi

[[ $# -gt 0 ]] && TESTS="$*"
if printf '%s\n' $TESTS | xargs -P "${JOBS:-3}" -n 1 "$SELF" --one; then
	echo "quick tests: all passed"
else
	echo "quick tests: FAILED"
	exit 1
fi
