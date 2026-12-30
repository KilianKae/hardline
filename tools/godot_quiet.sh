#!/bin/bash
# Runs Godot for tests without disturbing the person at this Mac:
#   - always muted (--audio-driver Dummy);
#   - a windowed run opens on the screen left of the main one, when there is one
#     (your own --screen or --position wins); otherwise behind the other windows;
#   - it never takes the focus: macOS Godot activates itself when its window
#     opens, so tools/godot_quiet_focus.m is preloaded to turn that off. Should
#     that fail (no clang), the front goes straight back to the app that had it.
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

# Godot's number for the screen left of the main one (empty: there is none).
# Both number the screens as NSScreen does.
left_screen() {
	osascript -l JavaScript -e 'ObjC.import("AppKit");
		const s = $.NSScreen.screens.js.map(x => x.frame);
		const i = s.findIndex(f => f.origin.x + f.size.width <= 0);
		i < 0 ? "" : String(i)' 2>/dev/null
}

placed=
for a in "$@"; do
	case "$a" in
		--) break ;;
		--screen|--position) placed=1 ;;
	esac
done
left="$(left_screen)"
place=()
[ -z "$placed" ] && [ -n "$left" ] && place=(--screen "$left")

# Build the preload once per version of its source; the rename keeps runs that
# start together from loading half a file.
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/godot_quiet_focus.m"
LIB="${TMPDIR:-/tmp}/godot_quiet_focus_$(cksum < "$SRC" 2>/dev/null | tr ' ' '_').dylib"
if [ ! -f "$LIB" ] && [ -f "$SRC" ]; then
	clang -dynamiclib -fobjc-arc -framework AppKit -framework ApplicationServices \
		-o "$LIB.$$" "$SRC" >/dev/null 2>&1 && mv -f "$LIB.$$" "$LIB"
	rm -f "$LIB.$$"
fi

(
	[ -f "$LIB" ] && export DYLD_INSERT_LIBRARIES="$LIB"
	[ -z "$left" ] && [ -z "$placed" ] && export GODOT_QUIET_BEHIND=1
	exec "$G" --audio-driver Dummy ${place[@]+"${place[@]}"} "$@"
) &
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
