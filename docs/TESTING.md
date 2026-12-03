# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 376).

## Open

- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.

- [ ] 370. (0.15.189) The + in the Macros row of the parameter window is centered in its square box, and a little in from the right edge.

- [ ] 373. (0.15.192) The pencil on a macro row sits 2 px lower: equal gap above and below it in the row's highlight (before: no gap at the top, a gap at the bottom). Check with the row selected and not selected. If it is still off, say which way and I will move it by the pixel.

- [ ] 375. (0.15.194) Macro editor, regions as boxes (rework). Open a macro with lanes. C1: a region is a box on its lane: from its start to its end across, from its lowest to its highest value up, with its curve inside (a straight line at first, going up) and a grip in the middle of each side. A lane can have several regions side by side (never overlapping). C2: drag a left or right grip: the start or the end; drag the top or bottom grip: the highest or the lowest value; drag inside the box: the whole region moves (across and up), stopping at its neighbours. C3: double-click a region: its curve is edited (its points show once it is 'Custom points'); right-click in the box: the curve menu (Linear, Ease in, Ease out, Custom points, Strength, Smooth, the saved curves, Save this curve...); with Custom points: click in the box adds a point, drag a point, right-click a point removes it. Click another region or the lane: the editing stops. C4: toolbar icons: the event button is a yellow flag on a pole with a small green +, the region button a box with a curve and a small green +, the trash is brushed metal (the lane's trash too); all three in the look of the XY pad's buttons. 'Reverse' turns the selected region's curve upside down. C5: lane info box: under the trash, the arrow button (the XY pad's) inverts the lane: the regions and events go the other way up; under the text, a drop-down: 'Outside: hold the edge' or 'leave alone' (where no region covers the position). C6: the trash button deletes the selected event or region. C7: events: as before (flag, drag along, dot for the value, right-click the flag to rename); the parameter follows while dragging; save and reopen: everything is kept (projects saved with 0.15.185 to 0.15.193 keep their regions as start and end values).

## Delayed (back to it later)

Not open for testing now: waiting for the right hardware or a later session.

- 363. (0.15.171) MIDI feedback (step 3). Needs a controller with LED rings or motorised faders, its MIDI OUTPUT enabled in REAPER (Preferences > MIDI Devices). In the MIDI assignments window, at the top: 'Feedback to the controller' (off by default) and an output list (the MIDI outputs REAPER knows). Turn it on and pick the controller's output: every assigned control of the view in use (Performance: the controls; Quick access: the rows) sends its value back as the same CC (0..127 along the dial) or note (velocity; a button: 127 on, 0 off), on its channel (channel 1 for 'any'), once when you turn it on, then only what changes, up to 30 times a second: moving the control with the mouse, an FX moving its parameter, automation. What the controller sends is not echoed back to it. The orange LED at the bottom blinks when something is sent. Check: LED ring / fader follows the screen; no jitter or loop when you move the fader itself; switching views sends the new view's values; the choice is remembered after a restart. UNSURE: the REAPER function used to send to a chosen output (StuffMIDIMessage with 16 + the output number): if nothing arrives, tell me the controller and the output's name.
