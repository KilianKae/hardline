#!/bin/bash
# A Beltline war over the network, headless, about 50 s: a host and two
# clients (one joins late, one leaves early and has its war spoilt on purpose
# to see it get the host's again) at 150 ms round trip with loss,
# everybody played by a bot commander. Every client must stay in step with the
# host's checksums. Ports 25000-25009.
G="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
cd "$(dirname "$0")/.." && mkdir -p test-output
P=${PORT:-25000}; SPEED=${SPEED:-4}; O=test-output/belt_net
run() { "$G" --headless --path . -- --belt "$@" --discovery-port=$((P + 9)); }
run --host --belt-start --bot --belt-speed=$SPEED --belt-seed=${SEED:-3} --name=Host --port=$P --quit-after=48 > $O.host.log 2>&1 &
sleep 3
run --join=127.0.0.1 --port=$P --bot --name=Ada --net-sim=150,30,3 --quit-after=40 > $O.ada.log 2>&1 &
run --join=127.0.0.1 --port=$P --bot --name=Bob --belt-desync=700 --net-sim=80,20,1 --quit-after=14 > $O.bob.log 2>&1 &
sleep 18
run --join=127.0.0.1 --port=$P --bot --name=Late --net-sim=150,30,3 --quit-after=20 > $O.late.log 2>&1 &
wait
grep -h "belt-summary\|belt-host-summary\|belt-war\|war over\|differs\|asked" $O.*.log
fail=0
grep -lE "SCRIPT ERROR|USER ERROR|^ERROR:|Parse Error" $O.*.log && fail=1
grep -q "sums_ok [1-9][0-9]* sums_bad [1-3] states 2 " $O.bob.log || { echo "FAIL: bob did not recover"; fail=1; }
for c in ada late; do
	grep -q "sums_ok [1-9][0-9]* sums_bad 0 " $O.$c.log || { echo "FAIL: $c was out of step"; fail=1; }
done
[ $fail = 0 ] && echo "[belt-net] OK" || echo "[belt-net] FAIL"
exit $fail
