# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 355).

## Open

- [ ] 354. (0.15.161) MIDI and a limited range: 0 .. 127 is the whole dial (like dragging from one end to the other). Without 'Use the full range of motion' the range occupies only a part of the dial: the CC stays at the lowest limit until the dial reaches it, then moves through the range, then stays at the highest limit. With 'Use the full range of motion' the whole dial is the range (0 = lowest limit, 127 = highest), as before. The handle shows the dial position, the pink dot the value. Check both settings with a range (e.g. 20 to 80 percent) on an encoder and a slider.
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.
