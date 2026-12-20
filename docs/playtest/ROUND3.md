# Round 3 brief (all game sessions)

`main` has every round-2 branch merged (PROTOCOL 16). Every game now has its own start-screen
picture, and the ball games and Skidline generate fresh levels. This round has four goals:
newcomer-friendly defaults, the leftovers from your own round-2 report, robustness, and the
first 30 seconds.

## Every session

1. **Sync first.** `git merge main` into your branch. In shared files keep main's version.
2. **Adaptive quick play.** Use `SkillLadder` (`scripts/app/skill_ladder.gd`, test
   `tests/skill_ladder_test.gd`) for QUICK PLAY only:
   - Bots start at `SkillLadder.quick_skill("<your id>")` (0 easy, 1 normal, 2 hard; map these to
     your own skill names).
   - Show the level on the quick-play button or text, for example `SkillLadder.label(id)`, which
     returns "EASY BOTS".
   - When a quick match against bots ends, call `SkillLadder.report("<your id>", won)` once for
     the local player. Never call it in custom games, in LAN games with other people, or in a
     party.
   - Custom games keep the level the player picked.
3. **Your round-2 leftovers.** Fix every item in your own round-2 report that doesn't need real
   human hands. If an item does need hands, make it easy to tune later (one constant, named in
   your playtest log).
4. **The first 30 seconds.** Time a quick game from clicking your start-screen card to the first
   moment that is actually fun (the first shove, putt, slap or pull). Cut dead time: long intros,
   waits, menus in the way. Aim for 15 s or less. Say what you measured.
5. **Robustness.** Run 10 minutes solo with bots and a 3-player LAN session with a leaver and a
   late joiner. Grep the logs for ERROR, SCRIPT ERROR and leaks. In a party, the results or
   rematch screen must let the host take everyone back to the party view.
6. **Load.** At most 2 Godot processes at a time, counting your subagents. Other sessions share
   the machine.
7. **Finish.** Commit on your branch (no push, no PR). Report what you changed, with numbers, and
   what still needs human hands.

A second independent first-time-player audit of main is running. Findings for your game will
reach you as a follow-up; fold them in.
