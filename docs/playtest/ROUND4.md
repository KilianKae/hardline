# Round 4 brief: from "works" to "fun"

Audit 3 (`docs/playtest/audit3/`) scored every game out of 10 for fun with a group of friends. The
logs are clean everywhere, and most audit-2 issues are fixed. What's left is mostly about feel:
the moment you win, readable callouts, and an exciting start. Read your own `audit3/<game>.md`
first.

## Every session

1. **Sync first.** `git merge main` into your branch.
2. **Fix everything in your audit-3 file.** Verify each fix with a screenshot. Where the auditor
   couldn't verify an earlier fix, prove it (a screenshot or a log line).
3. **YOU, and the win moment.**
   - Results, scoreboards, feeds and banners call the local player "YOU" (couch / pass-the-pad
     keeps real names).
   - The end of a round or match says loudly who won. If it was you, show a clear YOU WIN /
     1ST moment with sound. If you lost, say how close it was.
4. **Callouts you can read.** No translucent text over the play field. Every banner or callout
   sits on a solid dark plate, or has a thick outline, and is readable on every theme your levels
   use. Check them against the brightest and the darkest theme.
5. **An exciting first 30 s against EASY bots.** Something happens to the player within 10 s:
   a near miss, a bump, a take, a sink. If easy bots make the start dull, make them active but
   beatable. Don't make them passive.
6. **Variety on first look.** If your levels are generated, the first level a newcomer sees should
   differ between launches. Themes must look like their names.
7. **Load.** At most 2 Godot processes at a time. Use the ports in the README's port table.
8. **Finish.** Commit on your branch (no push, no PR). Report what you changed, with before/after
   numbers or screenshots.
