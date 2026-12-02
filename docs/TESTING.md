# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 351).

## Open

- [ ] 350. (0.15.155) FX meter, Show: Change, new check box 'Vertical (up = gain, down = reduction)': the change stands up as a bar around the middle (-24 .. +24 dB, marks at 0, +-6, +-12, +-24), amber going down (left, when lying down) for a reduction, green for gain, in both orientations (0.15.155). The control turns tall or flat with it.
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.
