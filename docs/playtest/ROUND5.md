# Round 5 brief: polish the new layers

Audit 4 (`docs/playtest/audit4/`) raised the average fun score from 7.2 to 7.9. Every game now
has a loud win screen. What's left is mostly what round 4 added: callouts and win plates that cover
play, text that's cut off, and exit leaks after long runs. Read your own `audit4/<game>.md` and your
top 3 in `audit4/SUMMARY.md` first.

## Every session

1. **Sync first.** `git merge main` into your branch.
2. **Quiet runs (the user is watching video on this Mac).** Launch every windowed Godot run
   through `tools/godot_quiet.sh` (same arguments as the Godot binary). Use `--headless` for
   anything that needs no picture, and take screenshots in as few runs as you can. Tell any
   subagent you start the same.
3. **Fix your audit-4 top 3**, and anything else in your audit-4 file that you agree with. Prove
   each fix with a screenshot or a log line.
4. **Nothing covers live play.**
   - While someone is still playing, a callout, win plate or confetti must not cover your own
     avatar, tower, board, the ball or the target.
   - Stack callouts beside the play or in a margin, with at most 2 at once. The newest replaces
     the oldest.
   - The big YOU WIN plate shows once the action is over, or sits clear of the field.
5. **No cut text.** Look at every plate and button round 4 added at 1600x900 and 1280x720: no
   clipped words, no text over other text.
6. **No exit leaks.** Run a long windowed multi-round game (3+ rounds, `--verbose`) through the
   quiet launcher and quit. The log must show no "ObjectDB instances leaked" and no "resources
   still in use". Fix the cause, not just the test.
7. **Load.** At most 2 Godot processes at a time. Use your ports from the README table.
8. **Finish.** Commit on your branch (no push, no PR). Report what changed, with before/after
   numbers or screenshot paths.
