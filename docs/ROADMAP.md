# FOH-Mate: roadmap

Accepted ideas. Nothing here is started unless noted. New ideas get added as they come up.

Shipped in 0.13 and no longer listed here: the latency mismatch option. Translations: dropped for now.

## Performance mode (0.16): the Performance panel
Being built on the `performance-panel` branch, one small step at a time, each chosen by Bianca. This is
the design frame to follow, not a list to work through. Inspired by Lemur, TouchOSC and MainStage.

**Three views**, picked with a 3-way switch right of the EDIT button: **Racks | Quick access |
Performance**, the active one lit. Today's Performance mode is renamed **Quick Access mode**; the new
Performance panel is the new **Performance mode**.
- The Display menu loses its "Performance mode" entry (the switch replaces it). Options that only serve
  Quick Access (Emphasis, Hide disabled parameters, Windows) are greyed out in the other two views.
- Settings: the "Performance mode" group becomes **Quick access mode**; the three folding settings move
  to their own group, **Rack row**, used by both modes.
- On-screen texts are renamed now; the README and the docs at the end of 0.16, with new screenshots.

**The panel**
- The rack row is the same as in Quick Access mode (one row, sideways scroll; in Show mode each rack
  folds to its name with M and B and the unfold handle). The panel fills the whole area below it, does
  not scroll sideways with the racks, and can scroll vertically inside. An unfolded FX section opens
  over the top of the panel, so the panel doesn't jump.
- In Performance mode the quick access is disabled, including its limits and curves; the Parameters and
  Inspector windows close and are greyed out. (Still open for later: whether the quick access comes
  back when the panel floats.)
- Later: the panel can float in its own window (full screen, or docked elsewhere).
- Saved per project, with its pages/tabs. Later: export and reuse in other projects.

**Controls**
- Placed on a grid of square cells (size in Settings); a control covers several cells (a 1x4 vertical
  slider, a 3x3 XY pad), snaps to the grid and is resized from a corner.
- Not only knobs: horizontal and vertical sliders, buttons, several kinds of XY pads, maybe an
  orbiter-style control (see the `experimental/orbiter` branch). Modular and reusable.
- A control acts on one or several parameters, from one or several FX and racks. Its limits and curves
  belong to the control (or to its macro lanes), not to the parameter.
- The look, to start: color, label (or the parameter's name), size, show or hide the value and the
  name. Later: font size, style variants, images.
- **Design mode** (Edit mode only): right-click an empty area of the panel (or, floating, its title
  bar menu); place controls and edit what they do. Adding a control asks: link it to a parameter (or a
  set of parameters for an XY pad...) or make a macro, which opens the macro editor.
- Show mode: play only. Edit mode: design mode, and playing while holding a key (e.g. Cmd).

**Macros**
- A macro is a control acting on several parameters at once. Every kind of control can have one; a
  multi-axis control (XY pad, orbiter) gets one per axis.
- Each parameter gets a **lane**. Along the control's travel, a lane has regions (like regions on a
  timeline), each with its own value range, direction and a curve drawn freely with bezier points, as
  in the Inspector's curve editor; a curve can span one region, several or the whole travel. It can
  zigzag between 0 and 100 or stay on one value. Lanes can be reordered.
- Where no region covers the control's position: an option per lane: go to the lane's default value (the
  default for new lanes), hold the value at the nearest edge, or leave the parameter alone.
- **Built (0.16):** named macros with a color, the Macro Editor (lanes, regions with point curves, events, defaults,
  limits, selection and editing tools), encoders, sliders and XY pad axes on a macro (an axis has a default that can
  be centered). **Not built yet:** buttons on a macro; events that do more than step a value ("actions", Bianca's idea
  for later); picking events with the regions; copying an area over several lanes.

**MIDI**: FOH-Mate's own learn on the panel's controls, both ways (the controller shows the value).
7-bit and 14-bit CC first. *Built (0.16): learn and the assignments window for the controls and the quick access rows,
XY pads with a message per axis, feedback (untested on hardware). 14-bit CC: not built.*

**Order of the steps** (a guideline): the empty panel in place, design mode and the grid, a knob linked
to one parameter; sliders and buttons, the look options; the "parameter or macro?" question and the
macro editor; XY pads with a macro per axis; MIDI learn and feedback; maybe the orbiter-style control.

### MIDI mapping: delayed parts
- **Feedback to the controller** (LED rings, motorised faders): built (0.15.171) but untested and off by default; waiting for a controller
  with rings or motors (TESTING 363, Delayed).
- **A controller abstraction layer**, for more complex controllers and for reuse: controller profiles (which messages a surface sends and
  expects, how its LED rings and motors are fed, its banks and pages), so that mapping, feedback and later surfaces (Mackie / HUI style,
  an OSC or Lemur-like remote) share one layer instead of raw CCs. Not started; to design when a suitable controller is at hand.

## Quick Access mode (called Performance mode up to 0.15)
Being built in the 0.14 versions (a work in progress): every rack in one row, each with its **quick
access panel** of critical parameters (encoders, bands, pans, drop-downs, toggles, with limits and
value curves), a Parameters window to pick them and an Inspector to set them. How it is built:
`docs/PERFORMANCE_MODE.md`; how to use it: the README.

Ideas for it, not started:
- **XY controller (Edit mode):** any two selected parameters combined into one XY pad; axes reversed or
  swapped from a context menu.
- **MIDI mapping** of the controls (the reason the position dot exists: a hardware control's position
  can differ from the value).
- **A parameter controlling an FX of another rack** (the storage doesn't forbid it).
- Other modules reusing the controls, the range selector, the curve editor and the parameter tree.

## Advanced view mode
- Basic stays the default; the mode is saved per project.
- Overview row of racks with small controls for exposed parameters.
- Each parameter has a **Map MIDI control** button.

## Latency watchdog and CPU
- Flashing **!!** on racks and FX, user-set sample limit, FX allowed latency, alerts that can be
  silenced. *The base of this exists (0.9-0.11).*
- CPU headroom alarm.

## Song snapshots (high priority, not first)
- Whole-chain recall: several tracks per rack, switched rather than rebuilt, with a crossfade time.
- Take unused racks offline per song.

## Racks
- Rack templates, recalled from a menu.
- Rack groups: bulk color, one-click bypass, relative level, phase analysis at soundcheck (with
  confirmation).
- Shared analyzer.

## Console integration
Modular, one module per console (Behringer Wing first). Principle: use REAPER's audio engine to give
consoles functions they don't have.
- External-insert detection, patch management, selection sync.
- Console automation tracks.
- Tempo-detector driven FX sync.
- Ideas: line check assistant, gain staging suggestions, ring-out assistant, virtual soundcheck switch.

## Multitrack playback management

## Longer term
- Possible hybrid licensing model: core and basic modules free, advanced modules licensed.

## If we get there and have the motivation
- **A FOH-Mate font.** Bianca likes the look of the stroke font that draws the vertical values in
  Performance mode (light, technical, even spacing) and would like it, or something built on that
  look, across the whole interface. The idea is to design a custom font in that style, so no
  third-party font license is involved, rather than pick an existing one. Things to check first: the
  stroke font only has the digits and a few letters and costs a drawing call per line, so it can't
  simply be used everywhere; a real font file would be loaded through ReaImGui's font functions
  (does the installed ReaImGui version load a font from a file, or only an installed system font?),
  and the font would ship with the script through ReaPack. A cheaper stop on the way: try a few
  existing fonts with a similar feel.

## Open questions
- **AU vs VST3 reliability.** Some AU versions report 0 latency where the VST3 reports real latency,
  mostly Plugin Alliance (about 700 FX installed). Full scan result: 85 of 249 AU/VST3 pairs
  differ, always AU 0 vs VST3 > 0 (see the Done section of TESTING.md).
