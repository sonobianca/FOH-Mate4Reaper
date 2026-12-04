# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 413).

## Open

- [ ] 411. (0.15.238) XY pad axes linked to a macro: a default. C1: in the axis' section of the pad inspector (the axis linked to a macro): a 'Default value' slider, 0 to 100 % (or 'none'), and a 'No default' button. The bookmark button on the pad (use the current value as the default) and the crosshair (center the default on the pad) now work for a macro axis; the crosshair is grey until a default is set. C2: with a default set, 'Go back to the default when released' and a double-click on the pad send the macro to it; with it centered, the pad is warped so the default sits in the middle (as for parameters), the lanes keep following. The track shows the default mark when 'The marks' is ticked. C3: a macro axis has no limits or curve sections (they are in the macro's lanes). C4: the default is saved with the project (all four axes of the pad types). C5: MIDI learn on a macro axis: you said it already works; check nothing changed.
- [ ] 412. (0.15.238) MIDI learn from a 'Listen for a message' button (control inspector, XY pad inspector, a Quick access row's inspector): as soon as the message is learned, MIDI learn is switched off (the control stays selected in the inspector). If MIDI learn was already on from its own button, it stays on, as before. An XY pad with two axes to learn from one Listen button keeps listening until both are learned.

## Delayed (back to it later)

Not open for testing now: waiting for the right hardware or a later session.

- 363. (0.15.171) MIDI feedback (step 3). Needs a controller with LED rings or motorised faders, its MIDI OUTPUT enabled in REAPER (Preferences > MIDI Devices). In the MIDI assignments window, at the top: 'Feedback to the controller' (off by default) and an output list (the MIDI outputs REAPER knows). Turn it on and pick the controller's output: every assigned control of the view in use (Performance: the controls; Quick access: the rows) sends its value back as the same CC (0..127 along the dial) or note (velocity; a button: 127 on, 0 off), on its channel (channel 1 for 'any'), once when you turn it on, then only what changes, up to 30 times a second: moving the control with the mouse, an FX moving its parameter, automation. What the controller sends is not echoed back to it. The orange LED at the bottom blinks when something is sent. Check: LED ring / fader follows the screen; no jitter or loop when you move the fader itself; switching views sends the new view's values; the choice is remembered after a restart. UNSURE: the REAPER function used to send to a chosen output (StuffMIDIMessage with 16 + the output number): if nothing arrives, tell me the controller and the output's name.
