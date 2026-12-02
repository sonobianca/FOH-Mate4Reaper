# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 356).

## Open

- [ ] 355. (0.15.162) MIDI mapping, step 2: the list window. In Edit mode a second button right of the DIN button (three joined nodes) opens 'MIDI assignments' (Show mode: no button, the window closes). At the top: a search box (a control's name or id, a page, 'CC 74', 'note'... several words must all match) and filters: page, kind of control, CC / notes, channel, Assigned / Not assigned / Both. One row per encoder, slider or button: control name (click = go to it: its page, selected), page, type, Message (combo: - / CC / Note), Number, Channel, Mode, Pick up and an x to remove. Everything is editable in the row; choosing CC or Note on a control with no assignment creates one (number 0, any channel) and '-' removes it. Click a header to sort, again to reverse. The counts line says how many controls pass the filters. Check it with a few assignments on two pages, and that edits in the list show in the Inspector and the control follows the new message.
- [ ] 335. (0.15.134) A control that is not shown keeps acting. XY pad with Inertia or Spring behavior: give the handle a push, then at once switch to another page (or close the Performance view): the handle keeps gliding / returns to its rest place and the FX parameters follow (hear or watch them in the FX window). Back on the page, the handle is where it ended. Check also a pad that is not moving costs nothing (CPU the same as before) and that nothing else acts differently on the visible page.
