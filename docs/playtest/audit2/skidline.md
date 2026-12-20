# Skidline (kart racing): audit 2 (main @ a1086cb)

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/race_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/race_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/race_g1_1.png / _2 / _3 (generated random:101, desert), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/race_g2_1.png / _2 (random:2024, neon), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/race_g3_1.png / _2 (random:777, neon hairpins), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/crop_race_minimap.png
Runs: `--race --host --bot --race-bots=5 --track=random:<seed>`. Logs: no ERROR, SCRIPT ERROR or leaks. The bot player drove 0 walls and 0 resets, and led by 4-9 s by lap 2-4, so easy bots can be beaten.

## Newcomer read
The card and HOW TO DRIVE (key table plus 5 bullets) are still the clearest in the collection. The home page is confusing: the Bots stepper says **"No bots"** while the paragraph above it says "With No bots picked, five bots race you".

## First-audit issues
1. Solo QUICK RACE had 0 bots: **partly fixed.** `_host_quick()` now adds 5 bots when the setting is 0, but a new player still sees "Bots: No bots" (Settings.race_bots defaults to 0), and the copy has to explain the contradiction. Show "Auto (5 bots)" instead.
2. Name tags drew through the minimap: **mostly fixed.** The minimap is opaque now. A car and its "Kilo" tag still drew over the panel's top-right corner (crop_race_minimap.png).
3. Back button said "HARDLINE (SHOOTER)": **fixed** (now "ALL GAMES"). I did not check by hand which card it focuses.
5. Event feed floats with no backing: **not fixed** ("Player111 oiled Vex" in red on the track, race_g3_2). It's readable on the dark neon theme.

## New findings (most severe first)
1. **The home panel is cut off on the right at the default 1600x900 window** (medium; race_menu_1). "Frostbite Pas", "Magma Work" and the "Drive the daily track" button run off the screen. The HOW TO DRIVE panel fits, so only the home page is affected.
2. **Generated tracks are a minority** (low-medium, given the "new levels" goal). Quick Race picks Random only 25% of the time (`randf() < 0.25`); the rest are the 6 handmade circuits. The three seeds I drove did look different (wobbly desert ring, neon triangle, neon hairpins) and drove cleanly.
3. **The big "GO!" / "GOTCHA!" callouts cover your own car** (low; race_g2_1, race_g3_2).
4. **The "OIL SLICK" item label** is purple on sand and clipped by the bottom edge (low; race_g1_3).

## Fun check
Still the most "real game" of the set: tight pack, skid marks, items and a clear position ladder. The generated circuits are believable.
