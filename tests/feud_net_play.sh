#!/bin/bash
# Real Feudline wars between several copies of the game on this machine (headless, silent):
# 1 v 1, 2 v 2 with a bot (one leaves, one comes late, a second war), and a host who goes away.
# Usage: tests/feud_net_play.sh [valley]   (about a minute; the three wars run side by side; valley: 1-7 as --feud-valley)
cd "$(dirname "$0")/.."
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
OUT="$(mktemp -d)"
WHERE="--feud-valley=${1:-0}"
play() {  # <war> <role> <port> <args...>
	local war=$1 role=$2 port=$3; shift 3
	"$GODOT" --headless --audio-driver Dummy --path . -s res://tests/feud_net_play.gd -- --role="$war-$role" --name="$role" --port="$port" --discovery-port=0 "$WHERE" "$@" > "$OUT/$war-$role.log" 2>&1
}
duel() {
	play duel Ann 25710 --host --feud-start=2 --fell=14 --wars=1 & sleep 1.5
	play duel Bob 25710 --join=127.0.0.1 --wars=1 --starve=10 & wait
}
teams() {
	play teams Ann 25730 --host --feud-lands=2 --feud-start=3 --fell=20 --wars=2 & sleep 1.5
	play teams Bob 25730 --join=127.0.0.1 --seat=2 --wars=2 --fell-trees & sleep 2.5
	play teams Cat 25730 --join=127.0.0.1 --leave=3 & sleep 10
	play teams Dan 25730 --join=127.0.0.1 --wars=2 & wait
}
gone() {
	play gone Ann 25750 --host --feud-start=2 --quit-host=4 & sleep 1.5
	play gone Bob 25750 --join=127.0.0.1 --lost & wait
}
duel & teams & gone & wait
cat "$OUT"/*.log | grep -E "^\[net-play\]"
echo "--- errors"
grep -hE "SCRIPT ERROR|^ERROR|Parse Error" -A3 "$OUT"/*.log | sort | uniq -c | head -30
grep -hE "\[feud-host\]" "$OUT"/*.log
fails=$(grep -hcE "net-play\] .* FAIL" "$OUT"/*.log | paste -sd+ - | bc)
done=$(cat "$OUT"/*.log | grep -c "DONE bad=0")
echo "players done without a fault: $done of 8, failures: $fails, logs: $OUT"
[ "$fails" = 0 ] && [ "$done" = 8 ]
