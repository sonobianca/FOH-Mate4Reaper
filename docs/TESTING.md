# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 354).

## Open

- [ ] 353. (0.15.160) MIDI follows the control's limits, curve and direction: an encoder / slider with a limited range (Limit only values, parts, min / max), a curve (Inspector) or Invert, driven by a CC: 0 is the lowest allowed place of the control and 127 the highest, the value goes through the curve, never outside the limits, and the control turns on screen exactly as if you had dragged it. A fader of a gain with a curve reaches its limits at 0 and 127. Pick up and the Relative modes work in that same 0..1 stretch. A stepped encoder sits on its steps. 0.15.159: the handle shows where the CC put it (0 .. 127 along its travel), the pink dot shows the value that results through the limits and curve; 0.15.160: the Inspector curve graph dot follows the handle too (a curve that goes up then down: the dot walks the whole curve as the CC goes 0..127; at 127 of a curve that ends at 0 the handle is at the top and the dot at the bottom, as it should). Buttons are unchanged (their off and on values).
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.
