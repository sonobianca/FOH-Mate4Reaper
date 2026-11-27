# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 285).

## Open

- [ ] 284. (0.15.43) Saved and compatible: a slider's orientation, size, link and settings are saved with the project; undo (Cmd+Z) works for dropping, moving, resizing and turning it; the horizontal and vertical slider placeholders placed in earlier versions are now Sliders (horizontal or vertical as they were, same cells).
- [ ] 283. (0.15.43) Slider variants follow the parameter, like the encoder's: Control (Automatic, Pan, Width band, Q band, Stepped encoder, Toggle, Drop-down) in the inspector: a Pan slider fills from the center with the default mark at the center; a Width / Q band is a bar growing from the middle on both sides (with its two default marks, and two brackets for its limits); a Stepped encoder has a mark per step; a Toggle and a Drop-down stay a toggle / a drop-down in the middle of the area.
- [ ] 282. (0.15.43) The slider's marks, for what limits and curves do (they are the control's own, set in the inspector): min and max marks and the fader marks of a dB parameter on one side of the track; the default mark (yellow arrow) on the other; the limits as brackets that reach out along the track (a list of ranges: one bracket each); the pink dot on the track edge where the control is turned to when it can differ from the value (a curve, Limit only values, gaps not skipped); a value moved from outside the limits stays there, as on the encoder.
- [ ] 281. (0.15.43) The Slider (Single controls, library): one entry "Slider" (its thumbnail shows both directions) replaces the horizontal and the vertical ones. Drop it (4 x 1 cells, horizontal), link it to a parameter, double-click it: the control inspector has Orientation (Horizontal / Vertical): switching turns its cells with it (4 x 1 becomes 1 x 4), kept inside the grid; the inspector's other options (Control, caption, name, value, frame, color, limits, curve, default value) are the same as the Single Control's. Playing it (design mode off): drag along the track (the value follows the pointer, Shift: finer), the wheel works, double-click goes to the default mark; it only shows in design mode. A horizontal slider can be resized sideways only, a vertical one up and down only. Minimum at the left (horizontal) or the bottom (vertical).
