# FOH-Mate: testing to do

Open items to check in REAPER, newest version first. Report by number (e.g. "3 ok, 7 fails: ...").
Done items are not kept here: they go to `docs/archive/TESTING-done-YYYY-MM-DD.md` at the end of each day
(one file per day, never read at the start of a session).
New items get the next free number (next: 281).

## Open

- [ ] 279. (0.15.42) The panel is kept in the master track's data instead of the project's extra data: a project made with an older version still shows its controls, pages and settings (read from the old place, then written to the new one the first time you change something); a new project starts with the defaults; remove every control, close and reopen the project: it stays empty (the old controls do not come back); saving, closing, reopening and switching project tabs work as before (see 277). The master track looks and behaves as before.
- [ ] 278. (0.15.42; before, REAPER did not record the panel's undo steps at all: its Undo history showed none) Undo only touches the interface: move a linked control's parameter (turn the encoder), then change the interface (move, resize, change an option of a control, add a page...), then Cmd+Z: the interface change is undone and the parameter keeps its value (it is not put back to what it was). Also check the other direction: Cmd+Shift+Z redoes the interface change and leaves the value alone. Every design-mode change is still one undo step (as 270).
