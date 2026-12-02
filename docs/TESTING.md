# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 363).

## Open

- [ ] 362. (0.15.170) MIDI assignments window: rows are selectable. Click a row = selected (blue); Cmd / Ctrl + click adds or takes out; Shift + click selects the stretch from the last one picked; double-click goes to the control (its page, selected). 'Delete selected (N)' next to the count (also the Delete / Backspace key while the window has the focus) asks 'Remove the MIDI assignment of N selected items?' and then clears them all at once; it is greyed with nothing selected. Works for controls and for quick access rows. A badge click selects its row.
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.
