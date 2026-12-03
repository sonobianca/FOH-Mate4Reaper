# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 377).

## Open

- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.

- [ ] 370. (0.15.189) The + in the Macros row of the parameter window is centered in its square box, and a little in from the right edge.

- [ ] 373. (0.15.192) The pencil on a macro row sits 2 px lower: equal gap above and below it in the row's highlight (before: no gap at the top, a gap at the bottom). Check with the row selected and not selected. If it is still off, say which way and I will move it by the pixel.

- [ ] 376. (0.15.195) Macro editor, rework 2. C1: a region box is always as high as the lane; only its start and end can be dragged (the left and right grips); dragging inside moves it across only. C2: every region, whatever its curve, has a big dot at its start and one at its end: drag them up or down for the start and end values (the curve follows: straight, ease in / out, or custom points with the first and last point). C3: double-click a region: its inner points can be edited (Custom points: click adds, drag, right-click removes; right-click in the box: the curve menu); switching between Linear / Ease / Custom keeps the start and end values. C4: the arrow button (same as the XY pad's) in the toolbar reverses the selected region's curve along the travel (start and end values swap; ease in becomes ease out; custom points mirrored); grey when no region is selected. C5: the arrow button in the lane's info box reverses the whole lane along the travel: regions and events change places (a region at 10 to 30 % goes to 70 to 90 %), and their curves are read backwards. C6: the trash icon is a metal paper basket (narrower at the bottom, a rim, grooves, a sheet of paper); in the toolbar and in the lane's box. C7: the little green + on the event and region buttons is a green disc with a white + at the bottom right. Projects with regions saved by 0.15.194 are converted (they keep their shape).
- [ ] 377. (0.15.196) Macro lane frame has room around the graph (9 px on every side): the handles at 0 % and 100 % (region ends, start/end value dots at the top and bottom, events) are no longer cropped by the frame. The rulers and the scroll bar still line up with the 0 to 100 % of the graph.

## Delayed (back to it later)

Not open for testing now: waiting for the right hardware or a later session.

- 363. (0.15.171) MIDI feedback (step 3). Needs a controller with LED rings or motorised faders, its MIDI OUTPUT enabled in REAPER (Preferences > MIDI Devices). In the MIDI assignments window, at the top: 'Feedback to the controller' (off by default) and an output list (the MIDI outputs REAPER knows). Turn it on and pick the controller's output: every assigned control of the view in use (Performance: the controls; Quick access: the rows) sends its value back as the same CC (0..127 along the dial) or note (velocity; a button: 127 on, 0 off), on its channel (channel 1 for 'any'), once when you turn it on, then only what changes, up to 30 times a second: moving the control with the mouse, an FX moving its parameter, automation. What the controller sends is not echoed back to it. The orange LED at the bottom blinks when something is sent. Check: LED ring / fader follows the screen; no jitter or loop when you move the fader itself; switching views sends the new view's values; the choice is remembered after a restart. UNSURE: the REAPER function used to send to a chosen output (StuffMIDIMessage with 16 + the output number): if nothing arrives, tell me the controller and the output's name.
