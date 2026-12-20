# Edgeline (sumo marbles): audit 2

Shots: /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/sumo_menu_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/sumo_howto_1.png, /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/sumo_g1_1.png / _2 (Coral Halo, seed 3), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/sumo_g1_3.png / _4 (round 2, Lava Hex), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/sumo_g2_1.png / _2 (Frost Square Sweep, seed 4040), /private/tmp/claude-501/s/682687834534/scratchpad/audit2/shots/sumo_g3_1.png / _2 (Teal Clover, seed 2718)
Runs: `--sumo --host --bot --sumo-bots=5 --sumo-seed=<n>`. Logs: sumo_g2 and sumo_g3 were clean. **sumo_g1 (95 s, quit during round 2) ended with leak errors at exit**: RIDs of Mesh, Material, Shader and Instance, "Pages in use exist at exit", "1 shaders … never freed", and 3 ObjectDB instances. That run also averaged 7 fps (machine load).

## Newcomer read
Still the clearest premise. The menu explains the fresh rings (shape / middle / field / crumble), and the countdown names the ring.

## First-audit issues
1. Five handmade rings: **fixed.** Four seeds gave four clearly different rings (holed ring, hex with bumpers, square with a sweeping bar, clover) in different palettes. This is the best generated variety in the collection.
2. Overlapping name tags: **not fixed, arguably worse at round start.** Tags are huge, translucent and drawn right on top of the small marbles ("Pe…ble", "Gar…et", "Jasper" over two marbles: sumo_g1_1, sumo_g2_1). They fade a few seconds in.
3. Unlabelled red numbers: **fixed** (KO header). The round-win dots are still small hollow circles.
4. Bots move in glued pairs: **still visible in stills** (sumo_g1_3, sumo_g3_2) (low).
5. Enabled Steam button: **fixed** (greyed).
6. The automated Bots row says "None": **unchanged** (automated default; real users get FILL).
7. Back button: **fixed.** The card art is now real, but reads as a pixel grid more than a ring.

## New findings
1. **Exit-time render leaks after a multi-round run** (low-medium; sumo_g1.log). It's probably a ring mesh or material that isn't freed when rings swap.
2. **Some themes hide the edge.** Lava Hex has brown tiles on red-brown lava, and Teal Clover has mint tiles on teal water (sumo_g1_3, sumo_g3_2). In a game about edges, the edge should pop (medium-low).
3. **Marbles are small** (about 25-30 px at 1600x900) on a big ring, and your marble is found mainly by the big pink cone (low).
4. **The home panel runs past the bottom** of the 1600x900 window (low; sumo_menu_1).

## Fun check
Fresh rings with sweeping bars, bumpers and crumbling tiles look genuinely fun and different each round. Fix the start-of-round tags and edge contrast.
