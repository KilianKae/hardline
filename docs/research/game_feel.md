# Research: game feel for an arcade top-down shooter

W = view width (1280 px here). (rec) = recommendation, not from a source.

## Ranked techniques (most fun per effort first)
1. **Per-shot recipe (Nuclear Throne):** 1-frame big muzzle circle; gun sprite kicks back ~0.6% W and springs back over ~80 ms; camera pushed ~2% W opposite to aim (directional kick, separate from random shake); 0-4 deg spread; big, visible bullets; shell casing ejected 100-150 deg from aim at 0.2-0.4 W/s that stays on the floor.
2. **Hit reaction:** target flashes white 1 frame then fades over 60-100 ms; per-material hit sound; small knockback impulse (PvP: tiny, never chain-stun).
3. **Trauma screenshake:** trauma 0..1, offset = noise(t) * max * trauma^2, decay 0.5-1.0/s; max offset ~1-1.5% W, roll <= 1 deg. Own shot +0.05-0.1 (use directional kick instead), hit taken +0.3, grenade +0.6 * distance falloff, own death +0.8.
4. **Hitstop:** 10-20 ms per hit, 50-80 ms on kills, never >100 ms. In multiplayer: visual-only (freeze victim sprite / local effects), never Engine.time_scale during play.
5. **Camera:** target = player + (mouse - player) * 0.3, capped ~25% W, smoothed with 1 - exp(-10 dt); never snap.
6. **Permanence:** corpses, casings, splats persist for the round (bake into a persistent SubViewport to keep cost flat); tint splats in killer colour (rec).
7. **Kill/death:** body launched in bullet direction; 12-20 confetti/gib particles in victim colour, ring shockwave, kill hitstop, kill sound.
8. **Audio:** layered gunshots, pitch random +-5%; distinct non-diegetic hit "pip", louder distinct kill-confirm; +1 semitone per consecutive hit (rec); cap 4 simultaneous copies of a sound; <25% HP heartbeat + low-pass music.
9. **Dash:** 0.15-0.22 s, i-frames first ~0.12 s, 1-1.5 s cooldown, 3-5 afterimages, stretch along dash; buffer dash/fire inputs ~0.1 s; hurtbox ~65% of sprite.
10. **Movement:** full speed in 60-80 ms, stop in ~100 ms; movement independent of aim.
11. **Gamepad aim:** radial deadzone 0.2-0.3; rotate toward stick <= ~12 deg/frame; slight slowdown over enemies (sticky aim); optional 30 deg cone auto-aim with laser colour change; toggleable.
12. **UI:** crosshair hitmarker 120 ms, bigger/red on kill; damage numbers only for own damage, stacked per target; multi-kill window 4 s; streak callouts at 3/5/8; match-winning kill: time_scale 0.25 ~1 s + 1.3x zoom on victim + flash (only once the match is over); red edge vignette 0.2 s when hit.
13. **Adaptive music:** add percussion stems when fighting nearby; lead in last 30 s / close score.

## Multiplayer readability pitfalls
- Hitstop/slow-mo visual-only on the client during play.
- Shake only for things that matter to the local player; cap trauma; shake slider 0-100% + reduce-flashing toggle.
- Gameplay-relevant objects (bullets, grenades, players) brightest and most saturated; cosmetics (casings, decals, confetti) darker/lower alpha, below gameplay layer, never bullet/pickup-shaped.
- 8 players: thick dark outline + coloured ring at the feet; bullets with white core + shooter-colour trail; shape cues for colour-blind players.
- Particle budgets: pool, cap per event and globally, skip off-screen.
- Telegraph grenades with a blast-radius ring and an accelerating fuse beep.

Sources: Nijman NT feel interview; Art of Screenshake (Vlambeer); Eiserloh "Juicing your cameras with math" (GDC); "Everything I learned about dual-stick shooter controls" (Game Developer); Enter the Gungeon wiki; Celeste forgiveness article; Xbox Accessibility Guideline 117; Halopedia Double Kill; SSB Finish Zoom; Ape Out soundtrack article.
