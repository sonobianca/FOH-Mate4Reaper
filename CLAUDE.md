# FOH-Mate

Live-sound toolkit for REAPER, written in Lua (ReaImGui). Main script: `src/FOHMate.lua`, which loads
the modules in `src/FOHMate/` (list and order in its `MODULES` table). Docs in
`docs/`, `CHANGELOG.md` and `README.md` at the root.

**At the start of any work session, read `docs/TESTING.md` (open items only) and `docs/ROADMAP.md`.**
Never read `docs/archive/` or `MY_CHECKS.archive-*.json` unless Bianca asks (grep them if a past result is needed).
Keep spending low: read files in parts (offset/limit) or grep first, never whole big files; prefer small
sessions; no screenshots unless a check needs one.

Bianca (owner) is a live sound engineer, not a full-time programmer: explain changes in plain
language and keep them small.

## Project state
- Name: **FOH-Mate** (formerly "Live Rack", renamed because of a trademark conflict). Never write
  "Live Rack", "LiveRack" or "RackPanel" in new code, text or file names. Only exception: the
  one-time migration code that reads the old settings and data names.
- First module: the rack. Its window is titled **Racks** (it was "Plugins Host" until 0.14.107; the
  internal window ID stays `###Plugins Host`). Windows that dock each have their own ImGui context, so
  their REAPER docker tab shows their name (context.lua: `in_sub_ctx`): Racks, Parameters, Inspector.
  Tag `v0.14.106-rollback` marks the state before that change. In code and UI, "FX" is the word
  for what is inside a rack: always call them "FX", never "plugins" or "inserts". "Rack" is used,
  never "strip".
- Version: the `VERSION` constant in the script. Last public release: v0.16.0 (2026-12-03, tag `v0.16.0`; Bianca asked me to push, merge and tag it that time). Tag
  `v0.11.14-pre-reorg` marks the state before the repo reorganization.
- Racks are REAPER tracks with the `RACK:` prefix (constant `PREFIX`). Sidechain busses are hidden
  `SC BUS:` tracks. Racks must never be routed to the master.
- A field reads caption first, then the field (the value), then its unit (`field_caption`, `field_unit`
  in helpers.lua). Display-only values: plain text (bold or colored if useful), or a read-only box for
  values that change often. Check boxes keep their usual box-then-label.
- An X/Y graph (like the curve graph) is always square, with a 1:1 scale.
- Every handle that can be grabbed and dragged changes the mouse cursor to something logical for the drag, while the pointer is
  over it or dragging it: horizontal drag = horizontal arrows back to back (`MouseCursor_ResizeEW`); vertical drag = vertical
  arrows back to back (`MouseCursor_ResizeNS`); free drag = four arrows in four directions (`MouseCursor_ResizeAll`); the end of
  a line = a crosshair (ImGui has no crosshair: needs a decision, see Bianca; until then `MouseCursor_Hand`). One shared helper
  sets it (set the cursor in one place, not per handle).
- Every section that folds uses `section_header(title, open)` (helpers.lua): bold title a little bigger
  than the text (`SECT_FONT_SIZE`). Never a plain `CollapsingHeader`.
- License: MIT (LICENSE, script headers, README; since 0.14). Bianca holds the copyright.

## Hard constraints
1. Never use too much CPU or RAM, never add audio latency.
2. Code is split into modules (`src/FOHMate/*.lua`) for readability, as long as it costs no
   performance. Every module is loaded once at start into the script's private environment, so all
   top-level names are shared; new top-level names go there, not into Lua `local`s. A new module must
   be added to `MODULES` in `src/FOHMate.lua` (the ReaPack index is built from that list, see
   `docs/RELEASING.md`).
3. Versioning is major.minor.revision: revision for minor adjustments, minor for new features or big
   changes. The major version is Bianca's decision only. The version lives in the one `VERSION`
   constant and shows in the window title bar, not in the file name.
4. `CHANGELOG.md` is grouped by minor version only: a compiled list of the important, user-facing changes,
   not every revision or fine-tune (git keeps those). A change that refines something already listed updates
   that line instead of adding one.
5. Bianca tests in REAPER; the script can't be run here. After a change, say exactly what to check
   and add it to `docs/TESTING.md` as a numbered open item. When Bianca reports results by number,
   remove the item from TESTING.md and append it, ticked with what was found, to today's
   `docs/archive/TESTING-done-YYYY-MM-DD.md`. Once a day (first session of the day) also archive done
   checks of `MY_CHECKS.json` into `MY_CHECKS.archive-YYYY-MM-DD.json`, leaving only open ones.
6. Never run git merge, rebase or delete branches. Never run git push on my own: only when Bianca
   tells me to in that moment (a branch, or a release tag), and only what she named. Work on a branch,
   commit in small steps, and say when it is ready to push. Bianca merges in GitHub Desktop, in the
   same working copy: check `git branch --show-current` before every commit.
