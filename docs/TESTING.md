# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 357).

## Open

- [ ] 356. (0.15.165) (1) MIDI and a limited range (0.15.164: the pink dot now shows even with no curve): the handle of an encoder / slider shows where the CC is (0 .. 127 along the whole dial, even past a limit), the pink dot the value that results inside the limits: with a range of 20 to 80 percent and 'full range of motion' off, a CC at 0 puts the handle at the start of the dial and the dot at the lowest limit. The Inspector's curve graph dot stays inside the graph. (1b) 0.15.165: the dot that shows the value (the pink one: encoders, sliders, XY pads) is now the INVERSE of the colour under it with a thin black or white outline, so it is visible on any rack colour, in Daylight too. (2) The MIDI assignments window: the filters flow onto a second line when the window is narrow instead of being cropped; the Pick up column is narrow, titled 'P. Up' (tooltip: what it is) with the check box centred; the window can not be made smaller than about 800 x 300, so the list is never cropped.
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.
