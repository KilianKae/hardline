# Edgeline (sumo marbles) — audit

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/sumo_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/sumo_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/sumo_game_1.png (Turntable start), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/sumo_game_2.png (you're out, 3/6 left), /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/sumo_game_3.png (round 2, Bumper Garden)
Run: `--sumo --host --bot --sumo-bots=5`. Log: no errors.

## Newcomer read
This is the clearest premise of all ("shove rivals off a crumbling ring. Last one on wins"). HOW TO PLAY covers push, dash with key and recharge, leaning into knocks, crumble timing (about 80 s), and the rings.

## Findings
1. **Five handcrafted rings, no generation** (high, given the "always new levels" goal). Rings are stone/garden/frost/lotus/turntable.
2. **Overlapping name tags** (medium). Every shot has unreadable stacks: "Garnet/Boulder", "Mica/Pebble/Quartz", "Pe…ble" over the turntable. Tags are big, unbacked, and marbles cluster in pairs.
3. **Unlabelled red numbers in the standings** (medium). A red "2" and "1" appear at the far right for some rows (probably knockouts) with no header. The round-win dots are hollow circles that are hard to read.
4. **Bots move in glued pairs** (low-medium, from stills only). In all three shots bots sit in touching pairs (Garnet+Boulder at 12 s and again at 35 s), not spreading out and hunting. Worth watching live: it may look passive.
5. **"HOST STEAM LOBBY" is shown enabled** while Steam is unavailable (Tiltline greys the same button out). It's inconsistent.
6. The automated menu shows "Bots: None" (automated default; real users get FILL).
7. Back button labelled HARDLINE (SHOOTER).

## Fun check
The red crumbling-edge tiles read well, "OUT · 5TH this round · watching" is clear, and the arena varies per round. The core loop is easy to grasp in a party.

- Start-screen card uses the placeholder generic letter vignette (GamePreview only draws real art for shooter/race/tilt/keep/pitline/marble). See /private/tmp/claude-501/s/682687834534/scratchpad/audit/shots/hub_scene_1.png.
