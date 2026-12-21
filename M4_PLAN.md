# Timber Haul — M4 Plan (Content & polish)

The final milestone. M1–M3 delivered a validated solo + multiplayer logging
prototype; M4 deepens the content and consolidates. Much of classic "polish"
(visuals, audio, game feel) needs a real display and hands-on playtesting, so
M4 focuses on what can be verified headlessly and leaves a clear manual-polish
backlog for windowed playtesting.

## Increments

### M4.1 — Wood species & market values (content)
An additive economy layer: tree species (pine / birch / oak) yield logs of
different market value, so choosing which tree to fell becomes a real decision.
Unknown species fall back to the default — a log is never valueless (no dead
end). Touches none of the validated felling physics. Headless test.
- Check: species have distinct values, oak is premium, invalid → default,
  applying a species to a log sets its sell value.

### M4.2 — Consolidation: README + full suite
A README documenting the game, how to run it, and how to run every headless
test; a full-suite pass confirming everything is green.

## Manual-polish backlog (needs a display — handed to the user)
- Per-species tree/log visuals, foliage, seasonal colour grading.
- Audio: chainsaw, felling thud, river, mill, UI.
- HUD: wood / money / season / tier readouts; on-screen jobs board.
- Camera & control feel; a performance pass with many standing trees.

## Definition of done (M4) — ACHIEVED (headless scope)
M4.1 passes its headless check with no regressions; the README documents the
game and every test; the full headless suite is green (**17/17 single-process +
3/3 two-process MP**). The manual-polish backlog is handed off for windowed
playtesting — it needs a display and can't be verified headless.