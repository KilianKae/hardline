#!/bin/bash
# Runs Godot for tests without disturbing the person at this Mac:
#   - always muted (--audio-driver Dummy);
#   - a windowed run hands the front straight back to the app that had it
#     (macOS Godot activates itself when its window opens, and nothing in the
#     engine turns that off), so the test window sits behind their video.
# Use it exactly like the Godot binary:
#   tools/godot_quiet.sh --path . --resolution 1600x900 -- --golf --screenshot=/abs/x.png --quit-after=8
# Exit code and output are Godot's own.
# GODOT_BIN, not GODOT: runners take $GODOT, which may point at this script.
G="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
STATE="${TMPDIR:-/tmp}/godot_quiet_front"

for a in "$@"; do
	if [ "$a" = "--headless" ] || [ "$a" = "--" ]; then
		[ "$a" = "--headless" ] && exec "$G" "$@"
		break
	fi
done

front_bundle() {
	osascript -e 'tell application "System Events" to get bundle identifier of first process whose frontmost is true' 2>/dev/null
}

# The app to give the front back to: whatever is in front now, unless that is
# another test's Godot, then the last real app we saw.
f="$(front_bundle)"
case "$f" in
	""|org.godotengine.*) f="$(cat "$STATE" 2>/dev/null)" ;;
	*) echo "$f" > "$STATE" ;;
esac

"$G" --audio-driver Dummy "$@" &
pid=$!

if [ -n "$f" ]; then
	(
		# Watch the first 10 s: each time this Godot takes the front, give it back.
		for _ in $(seq 1 50); do
			sleep 0.2
			kill -0 "$pid" 2>/dev/null || exit 0
			fp="$(osascript -e 'tell application "System Events" to get unix id of first process whose frontmost is true' 2>/dev/null)"
			if [ "$fp" = "$pid" ]; then
				osascript -e "tell application id \"$f\" to activate" >/dev/null 2>&1
			fi
		done
	) &
	watcher=$!
fi

wait "$pid"
code=$?
[ -n "${watcher:-}" ] && kill "$watcher" 2>/dev/null
exit $code
