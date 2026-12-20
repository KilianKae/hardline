# Start screen (games_hub): audit 4 (main @ b1f8d5c)

Shots: `shots/hub_1.png`, `shots/hub_2.png` (1600x900), `shots/hubtall_1.png` (1600x2400, all 14 cards), `shots/hub_name_1.png`, `shots/hub_name_2.png` (`--name-prompt`, the first-launch prompt). Crops: `z_hub_bluff.png`, `z_hub_slap.png`, `z_hub_refresh.png`. Logs: `logs/hub*.log`, no ERROR / SCRIPT ERROR / leak lines.

## Audit-3 issues
1. The Dropline blurb wraps to 3 lines: **fixed.** "No-rails marble racing on a new course every race. Bump rivals off." is 2 lines, and the WIN line sits clear of the card's bottom edge (hubtall_1).
2. The Skidline caption is overdrawn by its track, and the Tiltline caption is cut ("RACEWA"): **fixed.** Both captions are on dark plates now. "FRESH CIRCUIT" is clear, and Tiltline reads "STAR 3 / BOARD 2 / RACEWAY" in full (hubtall_1).
3. "Steam friends get an invite" while Steam isn't running: **can't judge.** Steam was running on this machine for this audit: the prompt offers the Steam persona name and INVITE STEAM FRIENDS is shown, with no "Steam isn't running" line. So there was no contradiction on screen.
4. Nothing prompts a name, so everyone is PlayerNNN: **fixed.** WHO'S PLAYING? opens on first launch over the dimmed hub, with "Pick a name your friends will know. It shows in every game's results and on the party list" (hub_name_1).
   - The text field is pre-filled and selected with the Steam name.
   - There are four quick picks (the Steam name, Mango, Lumen, Waffle) and a ↻ button.
   - A big gold "PLAY AS …" button, "SKIP FOR NOW", and the key hint "Type, or arrows / stick + Enter / A. Esc / B: skip. Change it later: N / Select."
5. Empty band in the party panel at 1600x900: **not fixed** (cosmetic; hub_2, between JOIN and HOW A PARTY WORKS).

## Round 4 asks
- The first-launch name prompt is in, clear, and fast to clear with a pad (one press on PLAY AS).

## New findings
1. **The Bluffline and Slapline pictures run under their EASY BOTS tags.** A framed die (Bluffline) and the slap hand with cards (Slapline) sit partly under the tag (cosmetic; `z_hub_bluff.png`, `z_hub_slap.png`).
2. **The ↻ "other names" button glyph is tiny** (about 14 px in a 64 px button), and at a glance it reads as a smudge (cosmetic; `z_hub_refresh.png`).
3. **The prompt pre-fills the raw Steam persona name**, decoration characters included (here it starts with "/)"). Most people will just press PLAY AS. That's fine, but a name with symbols will then show in every results screen (info).
4. Pitline's picture says "FRESH MAZE · EASY" next to the "EASY BOTS" tag; "EASY" appears twice on one card (cosmetic).

## Verdict
Ready. Every card fits, every caption is on a plate, and the name prompt closes the biggest cross-game gap from audit 3 (PlayerNNN everywhere). In this audit's game runs the names were still PlayerNNN only because automated runs skip saved settings. Every game now says YOU for the local player anyway.
