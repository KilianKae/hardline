# Skidline (kart racing) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/race_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/race_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/race_game_1.png (t≈12 s), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/race_game_2.png (t≈35 s), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/race_game_3.png (t≈65 s), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/zoom_race_minimap.png
Run: `--race --host --bot --race-bots=5` (Greenhill Ring, 5 laps). Log: no ERROR / SCRIPT ERROR. 23 laps, 17 items, 6 oil hits, 2 rocket hits in ~65 s.

## Newcomer read
Card ("Top-down kart racing with items and drift boosts" / "First across the line after the last lap") plus HOW TO DRIVE is the clearest pair in the collection: a key table for keyboard and pad, then one line each for drift, slipstream, pads, items. A newcomer knows what to do. The page never says how many laps there are, but the HUD shows LAP x/5, so that's fine.

## Findings (most severe first)
1. **Solo QUICK RACE has no opponents by default** (medium). `Settings.race_bots := 0` and the menu says "Bots only race if you add them". Someone trying it alone for the first time drives an empty track. Every newer game defaults to 3 bots or fills the empty seats.
2. **World name tags draw over the minimap** (low). "Nova" and "Mako", plus a car sprite, show through the top-right minimap panel (race_game_2/3, zoom_race_minimap.png). The panel is semi-transparent and sits under world labels.
3. **The back button reads "◂ HARDLINE (SHOOTER)"** (low, affects all 13 game menus). It actually returns to the start screen (main_menu.gd redirects to the hub), and it sets `last_game = "shooter"`, so the hub then focuses the shooter card, not the game you just left.
4. The menu's "YOUR RECORDS" showed a Dune Run record during an automated run. That's harmless.
5. The event-feed text ("Ziggy oiled Mako") floats mid-right with no backing. It's readable on grass but not anchored.

## Fun check
It looks like a real game: tight pack racing, skid marks, item boxes, a position ladder with gaps. Laps are about 15-18 s, so a 5-lap race lasts about 1.5 min. This is the most polished non-shooter.
