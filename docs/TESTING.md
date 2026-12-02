# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 361).

## Open

- [ ] 360. (0.15.167) The two views do not overlap: in the Performance view only the controls' MIDI assignments work (a CC for a quick access row does nothing), the badges and the list show the controls only; in the Quick access view only the rows' assignments work and show; MIDI learn only selects / assigns what the current view has; the Rack view has none (the list says so). And: clicking the MIDI badge on a quick access row now opens the MIDI assignments window with that row highlighted (before it did nothing: the badge is now a real button).
- [ ] 357. (0.15.166) MIDI buttons and LEDs moved. (1) FOH-Mate's top bar: right of the Rack | Quick access | Performance switch, two buttons (the DIN button = MIDI learn, and the connections button = the list window), in Edit mode and in the Quick access and Performance views (not in the Rack view or Show mode); the Performance panel's own title bar is as it was before the MIDI work. (2) The two LEDs (green in, orange out) are in the status bar at the bottom, left of the CPU gauge. (3) MIDI learn tints the whole window violet (Quick access and Performance views).
- [ ] 359. (0.15.166) MIDI assignments window: it now lists the quick access rows too ('Rack > FX > Parameter', page 'Quick access', type Row), editable like the controls. In the Performance panel, in design mode (not in MIDI learn), a control with an assignment has the same badge on its top right corner: click = the window opens with it highlighted.
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.
