#!/bin/bash
# Bot wars side by side (one process each, about a minute in all):
#   tests/belt_balance.sh 0v1 1v1 1v2    # skills; GAMES=2 wars of each
G="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
cd "$(dirname "$0")/.." && mkdir -p test-output
for p in "${@:-1v1}"; do for g in $(seq 0 $((${GAMES:-2} - 1))); do
	"$G" --headless --path . -s res://tests/belt_balance_test.gd -- --games=1 --first=$((g * 3)) --pairs=$p --verbose > test-output/bal_${p}_$g.log 2>&1 &
done; done
wait
grep -h "wins at\|ERROR" test-output/bal_*.log | cut -c1-${COLS:-330}
