# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 311).

## Open

- [ ] 310. (0.15.78) Limit values in the Control inspector (an encoder or a slider linked to a parameter): drag the Min / Max arrows or the range itself: the control on the panel follows in real time (its marks, brackets and where its handle sits), as a quick access row does while you drag; not only when you let go. Also: typing a Min / Max, 'Set to the value now', list of ranges, Curve, Invert.
- [ ] 309. (0.15.77) XY pad, the basic model (library: XY pad, 4 x 4): a square pad with a handle, a slim track on its left (Y) and one below it (X) showing that parameter's limits, marks and a pink dot for its value (a band for Q / width), and the parameter names along the axes (the Y name rotated). Control inspector (double-click it): an "X axis" and a "Y axis" section, each with Choose parameter, a name, Control (Automatic, Encoder, Width band, Q band, Pan) and the settings of a control (invert, default value, limits, curve); a parameter that is not continuous (list, on / off, stepped) is refused with a note. Playing it (design mode off, or Alt held): the handle goes under the pointer at once and follows; Shift = finer; double-click = both defaults; the pad moves both parameters, each through its own limits and curve; the pink dot on the pad shows where the values are when they differ from the handle. Options: show the names (on), the values with them (off), the marks (the default: arrows on the tracks, a faint cross on the pad), the grid (the marks as faint lines), color. Once an axis has a default value: "Center the default on the pad" (the two halves stretched; the pad middle is marked with faint lines; the tracks and marks follow) and "Go back to the default when released" (each axis on its own). Saved with the project (both parameters, limits, curves, options); undo works.
