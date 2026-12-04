# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 410).

## Open

- [ ] 408. (0.15.234) Macro editor: copy, cut and paste with several regions picked in one lane (Cmd-click, or double-click an empty place of the lane). C1: the floating toolbar for several picked regions has copy, cut, paste and the trash (copy and cut grey when the picked regions are in more than one lane); Cmd+C, Cmd+X, Cmd+V and the right-click menu work too. C2: paste (in any lane, or another macro) puts the regions from the macro's position on, as far apart as they were, and picks them; regions that would pass 100 % are cut short or left out. C3: when they overlap regions of the lane, one question: Split the existing / Replace the curves / Combine the curves / Cancel, applied to each pasted region. C4: cut removes the picked regions.

- [ ] 409. (0.15.235) Copy, cut and paste of a picked AREA (drag in a lane). C1: a floating toolbar appears above the area with copy, cut, paste and the trash (delete the selection); copy and cut are grey when no region is in the area. C2: copy / Cmd+C copies ALL the regions in the area (the parts inside it, cropped at its edges), keeping their distances (before only the first one was copied); cut / Cmd+X copies them and takes the area out (no question); paste / Cmd+V puts them at the macro's position, as far apart as they were. A single region in the area is pasted as a single region. If the area covers several lanes, only the first lane's regions are copied.

## Delayed (back to it later)

Not open for testing now: waiting for the right hardware or a later session.

- 363. (0.15.171) MIDI feedback (step 3). Needs a controller with LED rings or motorised faders, its MIDI OUTPUT enabled in REAPER (Preferences > MIDI Devices). In the MIDI assignments window, at the top: 'Feedback to the controller' (off by default) and an output list (the MIDI outputs REAPER knows). Turn it on and pick the controller's output: every assigned control of the view in use (Performance: the controls; Quick access: the rows) sends its value back as the same CC (0..127 along the dial) or note (velocity; a button: 127 on, 0 off), on its channel (channel 1 for 'any'), once when you turn it on, then only what changes, up to 30 times a second: moving the control with the mouse, an FX moving its parameter, automation. What the controller sends is not echoed back to it. The orange LED at the bottom blinks when something is sent. Check: LED ring / fader follows the screen; no jitter or loop when you move the fader itself; switching views sends the new view's values; the choice is remembered after a restart. UNSURE: the REAPER function used to send to a chosen output (StuffMIDIMessage with 16 + the output number): if nothing arrives, tell me the controller and the output's name.
