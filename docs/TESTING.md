# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 366).

## Open

- [ ] 365. (0.15.181) (1) In MIDI learn, every control and every quick access row FLASHES (a green fill that fades in about half a second) when a message gets assigned to it (an XY pad's tracks flash as before). (2) 0.15.180: the badges also show while MIDI learn is on (design mode). On a basic XY pad each axis' badge sits next to that axis' name inside the pad (Y after the Y name at the top left, X before the X name at the bottom right; with no names shown: in the pad's corners); Pairs / Corners pads too (0.15.181): each of the four axes' badge next to its own name; with the names off, all pads put them at the top right corner with their letters. 0.15.179: the badge is now a solid green square (dark DIN connector on it, 14 px) so it cannot be missed. Design mode, out of MIDI learn: an XY pad with assignments shows one badge for each assigned axis, side by side at its top right corner, each followed by its letter (X, Y; X2, Y2 on a Pairs pad); the tooltip names the axis and the message; clicking a badge opens the MIDI assignments window on that axis's line. Other controls keep their single badge.
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.

## Delayed (back to it later)

Not open for testing now: waiting for the right hardware or a later session.

- 363. (0.15.171) MIDI feedback (step 3). Needs a controller with LED rings or motorised faders, its MIDI OUTPUT enabled in REAPER (Preferences > MIDI Devices). In the MIDI assignments window, at the top: 'Feedback to the controller' (off by default) and an output list (the MIDI outputs REAPER knows). Turn it on and pick the controller's output: every assigned control of the view in use (Performance: the controls; Quick access: the rows) sends its value back as the same CC (0..127 along the dial) or note (velocity; a button: 127 on, 0 off), on its channel (channel 1 for 'any'), once when you turn it on, then only what changes, up to 30 times a second: moving the control with the mouse, an FX moving its parameter, automation. What the controller sends is not echoed back to it. The orange LED at the bottom blinks when something is sent. Check: LED ring / fader follows the screen; no jitter or loop when you move the fader itself; switching views sends the new view's values; the choice is remembered after a restart. UNSURE: the REAPER function used to send to a chosen output (StuffMIDIMessage with 16 + the output number): if nothing arrives, tell me the controller and the output's name.
