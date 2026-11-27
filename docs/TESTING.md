# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 280).

## Open

- [ ] 278. (0.15.41; 0.15.40 did not undo anything, and Cmd+Z opened a plugin) Undo only touches the interface: move a linked control's parameter (turn the encoder), then change the interface (move, resize, change an option of a control, add a page...), then Cmd+Z: the interface change is undone and the parameter keeps its value (it is not put back to what it was). Also check the other direction: Cmd+Shift+Z redoes the interface change and leaves the value alone. Every design-mode change is still one undo step (as 270).
