# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 409).

## Open

- [ ] 406. (0.15.232) Macro editor: grab a lane by its parameter name (in the info box, press on the bold name and drag up or down): the lane follows the pointer and swaps places with the lanes it passes; let go and the order is kept (saved with the project). The lane stays selected, its regions and events go with it. Pressing elsewhere in the info box (not on the name) only selects the lane, as before; the check box, trash, reverse arrow and drop down still work.
- [ ] 407. (0.15.233) Macro editor: double-click an empty place of a lane (not on a region, an event or a handle): all the regions of that lane are picked, like Cmd-click on each: they glow, a toolbar with just the trash appears, dragging one moves them all, Backspace / Delete / the trash remove them after a question. (Events are not part of this selection: only the regions.) A click elsewhere drops it.
- [ ] 408. (0.15.234) Macro editor: copy, cut and paste with several regions picked in one lane (Cmd-click, or double-click an empty place of the lane). C1: the floating toolbar for several picked regions has copy, cut, paste and the trash (copy and cut grey when the picked regions are in more than one lane); Cmd+C, Cmd+X, Cmd+V and the right-click menu work too. C2: paste (in any lane, or another macro) puts the regions from the macro's position on, as far apart as they were, and picks them; regions that would pass 100 % are cut short or left out. C3: when they overlap regions of the lane, one question: Split the existing / Replace the curves / Combine the curves / Cancel, applied to each pasted region. C4: cut removes the picked regions.
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.

- [ ] 370. (0.15.189) The + in the Macros row of the parameter window is centered in its square box, and a little in from the right edge.

- [ ] 373. (0.15.192) The pencil on a macro row sits 2 px lower: equal gap above and below it in the row's highlight (before: no gap at the top, a gap at the bottom). Check with the row selected and not selected. If it is still off, say which way and I will move it by the pixel.


## Delayed (back to it later)

Not open for testing now: waiting for the right hardware or a later session.

- 363. (0.15.171) MIDI feedback (step 3). Needs a controller with LED rings or motorised faders, its MIDI OUTPUT enabled in REAPER (Preferences > MIDI Devices). In the MIDI assignments window, at the top: 'Feedback to the controller' (off by default) and an output list (the MIDI outputs REAPER knows). Turn it on and pick the controller's output: every assigned control of the view in use (Performance: the controls; Quick access: the rows) sends its value back as the same CC (0..127 along the dial) or note (velocity; a button: 127 on, 0 off), on its channel (channel 1 for 'any'), once when you turn it on, then only what changes, up to 30 times a second: moving the control with the mouse, an FX moving its parameter, automation. What the controller sends is not echoed back to it. The orange LED at the bottom blinks when something is sent. Check: LED ring / fader follows the screen; no jitter or loop when you move the fader itself; switching views sends the new view's values; the choice is remembered after a restart. UNSURE: the REAPER function used to send to a chosen output (StuffMIDIMessage with 16 + the output number): if nothing arrives, tell me the controller and the output's name.
