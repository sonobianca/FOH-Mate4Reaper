# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 279).

## Open

- [ ] 278. (0.15.40) Undo only touches the interface: move a linked control's parameter (turn the encoder), then change the interface (move, resize, change an option of a control, add a page...), then Cmd+Z: the interface change is undone and the parameter keeps its value (it is not put back to what it was). Also check the other direction: Cmd+Shift+Z redoes the interface change and leaves the value alone. Every design-mode change is still one undo step (as 270).
- [ ] 277. (0.15.39) Saved and safe: the control's direction, default, limits and curve are saved with the project (close and reopen: same settings), undo with Cmd+Z, and linking the control to another parameter starts with fresh settings (the old limits mean nothing there). Changing the Control choice (Encoder, Pan, Drop-down...) keeps them where they apply. Two Single Controls on the same parameter can have different limits and curves, and neither touches the quick access panel's.
