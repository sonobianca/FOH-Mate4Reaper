# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 377).

## Open

- [ ] 402. (0.15.224) C1: an XY pad axis linked to a macro stays linked: the link was dropped when the panel saved, because the pad's saved data had no place for the macro (now it has, for all four axes). Link X to a macro, then Y to another one: both stay, after a few seconds, after changing page, after reloading the script and after saving and reopening the project. C2: a trash can button (metal, with a border) next to the macro's name box and its list arrow: it asks 'Delete the macro ...?'; after Delete the editor shows the first remaining macro. C3: deleting the last macro leaves the editor open and empty: 'No macro yet.', a 'New macro...' button and a short line of explanation; New macro... creates one and shows it. C4: deleting a macro from the Macros branch of the link window while the editor shows it does the same (another macro, or empty).
- [ ] 403. (0.15.225) Macro colors. C1: in the macro editor's top section, after the trash, a color swatch: click it for the color picker; the choice is saved with the macro (light blue until one is chosen). The top frame has a bar in the color along its left edge, and the names in the macro list (the arrow next to the name) are in their colors. C2: wherever the macro shows up it has its color: its row in the Macros branch of the link window (the name), the controls linked to it in the Performance panel (encoders and sliders: their color, unless the control has a color of its own), an XY pad whose axis is linked to it (the pad and the track), and the macro line in the control inspector. C3: old projects load as before (macros without a color are light blue, as controls linked to a macro already were).
- [ ] 404. (0.15.226) C1: a basic XY pad whose two axes have different colors (two racks of different colors, a macro and a rack, or two macros of different colors) has the color gradient over the pad; two axes of the same color: plain, as before. C2: the macro editor's top and bottom frames are tinted with the macro's color (background and outline).
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.

- [ ] 370. (0.15.189) The + in the Macros row of the parameter window is centered in its square box, and a little in from the right edge.

- [ ] 373. (0.15.192) The pencil on a macro row sits 2 px lower: equal gap above and below it in the row's highlight (before: no gap at the top, a gap at the bottom). Check with the row selected and not selected. If it is still off, say which way and I will move it by the pixel.


## Delayed (back to it later)

Not open for testing now: waiting for the right hardware or a later session.

- 363. (0.15.171) MIDI feedback (step 3). Needs a controller with LED rings or motorised faders, its MIDI OUTPUT enabled in REAPER (Preferences > MIDI Devices). In the MIDI assignments window, at the top: 'Feedback to the controller' (off by default) and an output list (the MIDI outputs REAPER knows). Turn it on and pick the controller's output: every assigned control of the view in use (Performance: the controls; Quick access: the rows) sends its value back as the same CC (0..127 along the dial) or note (velocity; a button: 127 on, 0 off), on its channel (channel 1 for 'any'), once when you turn it on, then only what changes, up to 30 times a second: moving the control with the mouse, an FX moving its parameter, automation. What the controller sends is not echoed back to it. The orange LED at the bottom blinks when something is sent. Check: LED ring / fader follows the screen; no jitter or loop when you move the fader itself; switching views sends the new view's values; the choice is remembered after a restart. UNSURE: the REAPER function used to send to a chosen output (StuffMIDIMessage with 16 + the output number): if nothing arrives, tell me the controller and the output's name.
