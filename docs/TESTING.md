# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 377).

## Open

- [ ] 397. (0.15.217) The top section of the macro editor (title, name box, counts) and the bottom section (Add parameters, the two zoom sliders) each have a slim outline like the framed groups of the inspector. Check the spacing: nothing touches the outline, the zoom sliders still sit at the right edge, the lanes keep their size and the position slider still lines up above the info boxes.
- [ ] 398. (0.15.218) Reloading the script brings back the state it was left in. C1: the macro editor's zoom (across and height) and scroll position are the same after a reload (also when the editor was closed). C2: design mode on or off, the toolbox, the control inspector, the macro editor (with the macro it showed), the MIDI assignments window, the FX list and Settings: open or closed as they were, in the same places (the macro editor, MIDI assignments and FX list now also come back where you left them when you open them again). C3: the view (Racks / Quick access / Performance) and the mode (Edit / Show) as before (they were already kept). Set things up, reload the script, compare. Show mode or a view other than Performance does not reopen design mode.
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.

- [ ] 370. (0.15.189) The + in the Macros row of the parameter window is centered in its square box, and a little in from the right edge.

- [ ] 373. (0.15.192) The pencil on a macro row sits 2 px lower: equal gap above and below it in the row's highlight (before: no gap at the top, a gap at the bottom). Check with the row selected and not selected. If it is still off, say which way and I will move it by the pixel.


## Delayed (back to it later)

Not open for testing now: waiting for the right hardware or a later session.

- 363. (0.15.171) MIDI feedback (step 3). Needs a controller with LED rings or motorised faders, its MIDI OUTPUT enabled in REAPER (Preferences > MIDI Devices). In the MIDI assignments window, at the top: 'Feedback to the controller' (off by default) and an output list (the MIDI outputs REAPER knows). Turn it on and pick the controller's output: every assigned control of the view in use (Performance: the controls; Quick access: the rows) sends its value back as the same CC (0..127 along the dial) or note (velocity; a button: 127 on, 0 off), on its channel (channel 1 for 'any'), once when you turn it on, then only what changes, up to 30 times a second: moving the control with the mouse, an FX moving its parameter, automation. What the controller sends is not echoed back to it. The orange LED at the bottom blinks when something is sent. Check: LED ring / fader follows the screen; no jitter or loop when you move the fader itself; switching views sends the new view's values; the choice is remembered after a restart. UNSURE: the REAPER function used to send to a chosen output (StuffMIDIMessage with 16 + the output number): if nothing arrives, tell me the controller and the output's name.
