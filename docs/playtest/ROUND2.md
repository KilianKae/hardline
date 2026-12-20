# Round 2 brief (all game sessions)

`main` has every game merged (PROTOCOL 15). The user's goal, in their words: make the games fun,
make them make sense, playable by a human; retest everything, play it yourself, go deep, fix
everything. The ball games must generate a new, human-playable, fun level every time.

## Every session

1. **Sync first.** `git merge main` into your own branch. In shared files keep main's version and
   re-apply only your own lines.
2. **Play it yourself, deeply.** Run full matches windowed with screenshots, solo with bots,
   couch if it exists, and LAN host + join. Look at every screen a player sees: menu, how to
   play, lobby, every phase, results, rematch. Use subagents freely and in parallel. For example:
   - a "first-time player" who knows only the start-screen card and How to Play;
   - a bug hunter (edge cases, leavers, late joiners, odd seat counts, 1 player, 8 players);
   - a balance/fun analyst (round length, dead time, comeback chance, skill vs luck, bot levels).
3. **Human playability.** Drive the game through real input events (keys, pad axes) at human
   reaction times. Avoid bot shortcuts. If a human model can't finish or keeps losing to easy bots,
   it is not fun yet.
4. **Makes sense.** Does a newcomer understand what to do in 10 s, and why they won or lost?
   Check your start-screen card (`blurb`, `win` in `scripts/app/games.gd`): fix the `win` line if
   it's wrong (edit your own entry only).
5. **Start-screen picture.** Give your card a `preview` script (see `scripts/ui/game_preview.gd`
   and how the older games do theirs). New games currently show a placeholder letter.
6. **Party.** From `res://scenes/games_hub.tscn` host a LAN party, add one or two clients, pick
   your game, START, play a bit, leave. Everyone should land back in the party view together.
   `leave_game()` already starts with the `Party.leave_game()` hook. Check that your menus' own
   `Net.leave()` calls don't break a party.
7. **Shared files:** only your own `Games.LIST` entry, your own proto block (no PROTOCOL bump; say
   so if you change a message layout), your README section and your `docs/playtest/<game>.md`.
   Use your own test ports.
8. **Finish:** commit on your branch (don't push, no PR). Report top findings, fixes, evidence
   (numbers, screenshots looked at), and what still needs real human hands.

Quality bar: would a group of friends ask for another round?

## Ball games: Tiltline, Pitline, Dropline, Edgeline, Puttline

- **A fresh level every round, by default.** It comes from a seeded generator. Hand-made levels
  may stay as an optional "classic" pick.
- **Generate, then validate.** Reject and regenerate any layout a human can't play. Run your
  human models (keyboard and pad at human reaction times) plus bots to check:
  - a guaranteed route;
  - fair starts;
  - nothing unavoidable;
  - readable at a glance;
  - difficulty inside a target band (completion rate, falls, time).
- **Real variety.** Levels must differ in features and themes, not just in random noise.
- **Network.** The host sends the seed and generator version, or the whole layout. Clients
  rebuild it identically. Prove this with a geometry hash on LAN host + join.
- **No hitch.** Generate during the countdown or results, or keep it under ~200 ms.
- **Evidence.** Stats over at least 200 seeds run headless, screenshots of at least 10 different
  generated levels, and several you played yourself.
