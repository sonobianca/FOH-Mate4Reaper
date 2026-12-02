-- FOHMate/perf_panel.lua: the Performance panel (Performance mode) and its design mode.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT

---------------------------------------------------------------- the controls that exist
-- Placeholders for now: each kind has a name, a size in grid cells (w, h) and a thumbnail.
-- A control placed on the panel is { id = 'c1', type = ..., col, row (cells), cw, ch (cells), params = {...} }.

CTL_LIB = {
  { group = 'Controls', items = {
    { type = 'encoder', name = 'Single Control',     cw = 2, ch = 2 },   -- (the control follows the parameter: encoder, pan, drop-down, toggle...)
    { type = 'slider',  name = 'Slider',            cw = 4, ch = 2 },   -- (horizontal or vertical: Orientation in the inspector)
    { type = 'button',  name = 'Button',            cw = 2, ch = 1 },
    { type = 'xy',      name = 'XY pad',            cw = 4, ch = 4 },
  } },
  { group = 'Passive controls', items = {
    { type = 'label', name = 'Label', cw = 3, ch = 1 },
    { type = 'frame', name = 'Frame', cw = 4, ch = 3 },
    { type = 'line',  name = 'Line',  cw = 4, ch = 0 },   -- (its two ends sit on grid points: it starts 4 cells long)
  } },
  { group = 'Display controls', items = {
    { type = 'valuebox', name = 'Value box', cw = 2, ch = 1 },
    { type = 'meter',    name = 'Meter',     cw = 1, ch = 4 },
  } },
}

CTL_TYPES = {}
for _, g in ipairs(CTL_LIB) do for _, it in ipairs(g.items) do CTL_TYPES[it.type] = it end end

PERF_CTLS = {}      -- the controls placed on the panel (saved with the project)
PERF_FORCE_OK = { [''] = true, knob = true, band = true, pan = true, qband = true, steps = true, toggle = true, list = true }
PERF_SEQ  = 0       -- the last identifier given: every control gets its own, never reused
PERF_PROJ = nil     -- the project they were read from (and PERF_CNT: its state count then)
PERF_CNT, PERF_RAW = nil, nil
PERF_DRAG = nil     -- the kind being dragged from the library (nil: none)
PERF_DRAG_SEEN = -10
PERF_SEL  = nil     -- the identifier of the selected control (design mode); with several selected, the last one picked
PERF_MULTI = {}     -- every selected control: id -> true (PERF_SEL is one of them)
PERF_SELSET = {}    -- the same, as worked out this frame by perf_selection()
PERF_BOX  = nil     -- a selection box being drawn on empty space: { x, y (where it started), add, on, touch (ids touched) }
PERF_RS   = nil     -- a resize in progress: { h = the handle held }
PERF_MV   = nil     -- a move in progress: { id, fx, fy (where it was grabbed, in cells), c0 (where it was) }
PERF_MENU_ID = nil  -- the control the right-click menu is for
PERF_PAGES = {}     -- the pages (tabs) of the panel, in order: { id = 'p1', name = 'Page 1' }; every control is on one
PERF_PAGE_ID = nil  -- the page shown
PERF_TE   = nil     -- a tab being renamed: { i, text, fresh, was }
PERF_NP   = nil     -- the new page being named: { text, fresh }
PERF_TD   = nil     -- a tab being dragged: { from, sx (where it was grabbed), moving }
PERF_GRID = nil     -- the grid of the panel this frame: { x, y, w, h, cs, cols, rows }

-- a simple picture of a kind of control, in a square of side s at (x, y)
function ctl_thumb(dl, kind, x, y, s, ink)
  local dim = (ink & 0xFFFFFF00) | 0x70
  local m = s * 0.12
  local cx, cy = x + s / 2, y + s / 2
  if kind == 'encoder' then          -- a control that can be several things: an encoder, a toggle, a drop-down, a bar
    ig.DrawList_AddCircle(dl, x + s * 0.34, y + s * 0.4, s * 0.24, ink, 0, 2)
    ig.DrawList_AddLine(dl, x + s * 0.34, y + s * 0.4, x + s * 0.43, y + s * 0.26, ink, 2)
    ig.DrawList_AddCircle(dl, x + s * 0.78, y + s * 0.24, s * 0.11, ink, 0, 1.5)
    ig.DrawList_AddCircleFilled(dl, x + s * 0.78, y + s * 0.24, s * 0.05, ink, 0)
    ig.DrawList_AddCircle(dl, x + s * 0.78, y + s * 0.58, s * 0.11, dim, 0, 1.5)
    ig.DrawList_AddTriangleFilled(dl, x + s * 0.72, y + s * 0.55, x + s * 0.84, y + s * 0.55, x + s * 0.78, y + s * 0.63, ink)
    ig.DrawList_AddLine(dl, x + m, y + s * 0.88, x + s - m, y + s * 0.88, dim, 3)
    ig.DrawList_AddRectFilled(dl, x + s * 0.4, y + s * 0.82, x + s * 0.5, y + s * 0.94, ink, 2)
  elseif kind == 'slider' then         -- a horizontal and a vertical one: it is both
    ig.DrawList_AddLine(dl, x + m, y + s * 0.3, x + s * 0.7, y + s * 0.3, dim, 3)
    ig.DrawList_AddRectFilled(dl, x + s * 0.36, y + s * 0.2, x + s * 0.46, y + s * 0.4, ink, 2)
    ig.DrawList_AddLine(dl, x + s * 0.84, y + m, x + s * 0.84, y + s - m, dim, 3)
    ig.DrawList_AddRectFilled(dl, x + s * 0.76, y + s * 0.56, x + s * 0.92, y + s * 0.66, ink, 2)
    ig.DrawList_AddLine(dl, x + m, y + s * 0.78, x + s * 0.7, y + s * 0.78, dim, 3)
    ig.DrawList_AddRectFilled(dl, x + s * 0.2, y + s * 0.7, x + s * 0.3, y + s * 0.86, ink, 2)
  elseif kind == 'button' then
    ig.DrawList_AddRect(dl, x + m, y + s * 0.28, x + s - m, y + s * 0.72, ink, 4, 0, 2)
  elseif kind == 'xy' then
    ig.DrawList_AddRect(dl, x + m, y + m, x + s - m, y + s - m, ink, 3, 0, 1.5)
    ig.DrawList_AddLine(dl, cx, y + m, cx, y + s - m, dim, 1)
    ig.DrawList_AddLine(dl, x + m, cy, x + s - m, cy, dim, 1)
    ig.DrawList_AddCircleFilled(dl, cx + s * 0.14, cy - s * 0.12, 3, ink, 0)
  elseif kind == 'label' then
    local tw = ig.CalcTextSize(ctx, 'Abc')
    ig.DrawList_AddText(dl, cx - tw / 2, cy - ig.GetTextLineHeight(ctx) / 2, ink, 'Abc')
  elseif kind == 'frame' then
    ig.DrawList_AddRect(dl, x + m, y + m * 1.5, x + s - m, y + s - m * 1.5, ink, 4, 0, 1.5)
  elseif kind == 'line' then
    ig.DrawList_AddLine(dl, x + m, cy, x + s - m, cy, ink, 2)
  elseif kind == 'valuebox' then
    ig.DrawList_AddRect(dl, x + m, y + s * 0.3, x + s - m, y + s * 0.7, dim, 3, 0, 1)
    local tw = ig.CalcTextSize(ctx, '0.0')
    ig.DrawList_AddText(dl, cx - tw / 2, cy - ig.GetTextLineHeight(ctx) / 2, ink, '0.0')
  elseif kind == 'meter' then
    for i = 0, 1 do
      local bx = x + s * (0.32 + 0.22 * i)
      ig.DrawList_AddRectFilled(dl, bx, y + m, bx + s * 0.14, y + s - m, dim, 2)
      ig.DrawList_AddRectFilled(dl, bx, y + s * (0.35 + 0.2 * i), bx + s * 0.14, y + s - m, ink, 2)
    end
  end
end

function perf_ink()
  return S.daylight and 0x202020FF or 0xFFFFFFFF
end

---------------------------------------------------------------- saved with the project

-- the panel's look (the settings marked proj in SCHEMA: grid cell size, panel colors) is saved with the project
function perf_proj_cfg()
  local t = {}
  for _, e in ipairs(SCHEMA) do
    if e.proj then t[#t + 1] = ('%s=%s'):format(e.key, tostring(CFG[e.key])) end
  end
  return table.concat(t, ';')
end

-- Where the panel is kept: the master track's own data (like the quick access rows, which are in their rack's
-- track), saved with the project. That way REAPER's undo covers it (the project's extra data is not undone).
-- A project saved with 0.15.25 - 0.15.40 has it in the project's extra data: read from there until it is written.
function perf_get(key)
  local master = reaper.GetMasterTrack(0)
  local _, moved = reaper.GetSetMediaTrackInfo_String(master, 'P_EXT:FOHMate_perf_moved', '', false)
  if moved == '1' then                          -- written here already: only what is here counts (empty = empty)
    local _, v = reaper.GetSetMediaTrackInfo_String(master, 'P_EXT:FOHMate_' .. key, '', false)
    return v or ''
  end
  local _, old = reaper.GetProjExtState(0, EXT_SECTION, key)
  return old or ''
end

function perf_set(key, val)
  local master = reaper.GetMasterTrack(0)
  local _, moved = reaper.GetSetMediaTrackInfo_String(master, 'P_EXT:FOHMate_perf_moved', '', false)
  if moved ~= '1' then                          -- the first write: take over what the old place holds, then mark it
    for _, k in ipairs({ 'perf_cfg', 'perf_pages', 'perf_controls', 'perf_seq' }) do
      if k ~= key then
        local _, old = reaper.GetProjExtState(0, EXT_SECTION, k)
        reaper.GetSetMediaTrackInfo_String(master, 'P_EXT:FOHMate_' .. k, old or '', true)
      end
    end
    reaper.GetSetMediaTrackInfo_String(master, 'P_EXT:FOHMate_perf_moved', '1', true)
  end
  reaper.GetSetMediaTrackInfo_String(master, 'P_EXT:FOHMate_' .. key, val, true)
end

-- The settings of a control (direction, default, limits, curve): a row like the quick access panel's, kept in the
-- control (pm.row) and saved with it. Limits and curves belong to the control, not to the parameter. The row also
-- says which parameter it is for (as those rows do) and which control to be.
function perf_row(c)
  local pm = c.params
  if not pm.row then pm.row = {} end
  local r = pm.row
  r.guid, r.idx, r.pname, r.force = pm.fx, pm.idx, pm.pname, pm.kind
  if not pm.upd then      -- how the settings are changed (a field set to false is cleared), and saved
    pm.upd = function(ch)
      for k, v in pairs(ch) do pm.row[k] = (v ~= false) and v or nil end
      -- (the row is changed in place, so what it worked out from its limits is forgotten at once: the control
      -- then follows a range being dragged in the inspector, as a quick access row does)
      pm.row.map_, pm.row.segs_, pm.row.lsegs_, pm.row.onsteps_ = nil, nil, nil, nil
      perf_save('Change a control')
    end
  end
  r.upd_ = pm.upd
  return r
end

-- Everything done in design mode can be undone: a change notes its undo point (label), written once the mouse
-- button is up (a drag or a run of changes is one point), at the end of the frame (draw_perf_lib)
PERF_UNDO = nil
function perf_undo_mark(label) PERF_UNDO = label end
function perf_undo_commit()
  if PERF_UNDO and not ig.IsMouseDown(ctx, 0) then
    -- 1: the track configuration, where the panel is kept (the master track's data): the FX values are not part of
    -- it, so undoing the panel does not put the parameters back (the quick access rows work the same way)
    reaper.Undo_OnStateChangeEx2(0, PERF_UNDO, 1, -1)
    PERF_UNDO = nil
  end
end

function perf_save_cfg()
  local str = perf_proj_cfg()
  perf_set('perf_cfg', str)
  PERF_RAW = nil                       -- (read the whole thing again next time: cheap, and always right)
  PERF_CFG_SAVED = str
  perf_undo_mark('Performance panel settings')
end

-- the escape for a text kept in a comma-separated line
function perf_esc(t) return ((t or ''):gsub('[%%,\n\r]', function(ch) return ('%%%02X'):format(ch:byte()) end)) end
function perf_unesc(t) return ((t or ''):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end)) end

-- what a new control starts with: its label, and the options every control has (name and value shown, no frame,
-- the rack's color)
function perf_new_params(label, kind)
  local pm = { label = label, show_name = true, show_value = true, frame = false, vertical = false }
  if kind == 'label' then       -- a label: one line of text, left, in the middle, the panel's ink and the usual size
    pm.text, pm.multi, pm.ha, pm.va = 'Label', false, 0, 1
  elseif kind == 'line' then    -- a line: solid, 3 px, no end shape, the panel's ink
    pm.end1, pm.end2, pm.pattern, pm.thick = 'none', 'none', 'solid', 3
  elseif kind == 'frame' then   -- a frame: no title; when it has one, it is at the top, outside, left, no box
    pm.title, pm.title_bottom, pm.title_ha, pm.title_box, pm.title_in = '', false, 0, false, false
  elseif kind == 'xy' then      -- an XY pad: two axes (X is the control's own parameter, Y is pm.y), names shown, values not
    pm.show_value, pm.marks, pm.grid, pm.cen, pm.ret = false, false, false, false, false
    pm.y = { cen = false, ret = false }
  elseif kind == 'valuebox' then   -- a value box: read only (double-click to type a value when it is editable)
    pm.editable = false
  end
  if kind == 'button' then      -- a button shows only its label, switches on click, and goes between 0 and 100 %
    pm.show_value, pm.mode, pm.off_val, pm.on_val = false, 'toggle', 0, 1
  end
  return pm
end

-- what only some kinds of control keep, as k=v pairs (values: s text, n number, b yes / no)
PERF_EXTRA = { label = { 'text', 'multi', 'ha', 'va', 'size', 'font' }, frame = { 'title', 'title_bottom', 'title_ha', 'title_box', 'title_in', 'col', 'tcol', 'bg' }, valuebox = { 'editable', 'msrc', 'mkey', 'psrc', 'pkey' }, encoder = { 'psrc', 'pkey', 'mk', 'mn', 'mc', 'mm', 'mpu' }, slider = { 'psrc', 'pkey', 'mk', 'mn', 'mc', 'mm', 'mpu' }, button = { 'mk', 'mn', 'mc' }, meter = { 'mrack', 'mpt', 'mrd', 'mfx', 'pfx', 'fxs', 'srack', 'spoint', 'srd', 'sscale', 'slevel', 'ms', 'dr', 'drw', 'lfs', 'fxv' }, xy = { 'pad', 'fall', 'behav', 'bw', 'bfr', 'bbo', 'bk', 'bd', 'bst', 'cen', 'ret', 'marks', 'grid', 'ycap', 'ycen', 'yret', 'ytr', 'yfx', 'yidx', 'ypname', 'ykind', 'yrow' }, line = { 'end1', 'end2', 'pattern', 'thick', 'col' } }
function perf_xesc(t) return ((t or ''):gsub('[%%,;=\n\r]', function(ch) return ('%%%02X'):format(ch:byte()) end)) end
PERF_XY_SLOTS = { 'x', 'y', 'x2', 'y2' }          -- the parameters of an XY pad: x is the pad's own params, the others pm.y, pm.x2, pm.y2
PERF_XY_SUF = { 'cap', 'cen', 'ret', 'tr', 'fx', 'idx', 'pname', 'kind', 'row' }
for _, pre in ipairs({ 'x2', 'y2' }) do         -- (the names the second pair is kept under; y's are in the list above)
  for _, suf in ipairs(PERF_XY_SUF) do PERF_EXTRA.xy[#PERF_EXTRA.xy + 1] = pre .. suf end
end
PERF_EXTRA.xy[#PERF_EXTRA.xy + 1] = 'fall'

function perf_extra_encode(c)
  local keys, out = PERF_EXTRA[c.type], {}
  local src = c.params
  if c.type == 'xy' then              -- the other axes (pm.y, pm.x2, pm.y2) are kept under names of their own
    local t = {}
    for _, a in ipairs({ 'y', 'x2', 'y2' }) do
      local y = c.params[a]
      if y then
        t[a .. 'cap'], t[a .. 'cen'], t[a .. 'ret'], t[a .. 'tr'], t[a .. 'fx'], t[a .. 'idx'], t[a .. 'pname'] = y.caption, y.cen, y.ret, y.tr, y.fx, y.idx, y.pname
        t[a .. 'kind'] = y.kind
        t[a .. 'row'] = (y.tr and y.row) and param_row_encode(perf_row(perf_axis(c, a))) or nil
      end
    end
    src = setmetatable(t, { __index = c.params })
  end
  for _, k in ipairs(keys or {}) do
    local v = src[k]
    if v ~= nil then
      local tv = type(v) == 'boolean' and ('b' .. (v and '1' or '0')) or type(v) == 'number' and ('n' .. v) or ('s' .. perf_xesc(tostring(v)))
      out[#out + 1] = k .. '=' .. tv
    end
  end
  return table.concat(out, ';')
end
function perf_extra_decode(c, str)
  for k, tv in (str or ''):gmatch('([%w_]+)=([^;]*)') do
    local t, v = tv:sub(1, 1), tv:sub(2)
    if t == 'b' then c.params[k] = (v == '1') elseif t == 'n' then c.params[k] = tonumber(v) else c.params[k] = perf_unesc(v) end
  end
  if c.type == 'xy' then              -- the other axes: back into pm.y, pm.x2, pm.y2
    local pm = c.params
    for _, a in ipairs({ 'y', 'x2', 'y2' }) do
      local y = pm[a] or {}
      if pm[a .. 'tr'] and pm[a .. 'tr'] ~= '' and pm[a .. 'fx'] and pm[a .. 'idx'] then
        y.tr, y.fx, y.idx, y.pname = pm[a .. 'tr'], pm[a .. 'fx'], pm[a .. 'idx'], pm[a .. 'pname']
      end
      if pm[a .. 'kind'] and pm[a .. 'kind'] ~= '' and PERF_FORCE_OK[pm[a .. 'kind']] then y.kind = pm[a .. 'kind'] end
      if y.tr and pm[a .. 'row'] and pm[a .. 'row'] ~= '' then y.row = param_row_decode(pm[a .. 'row']) end
      if pm[a .. 'cap'] and pm[a .. 'cap'] ~= '' then y.caption = pm[a .. 'cap'] end
      y.cen, y.ret = pm[a .. 'cen'] == true, pm[a .. 'ret'] == true
      pm[a] = y
      for _, suf in ipairs(PERF_XY_SUF) do pm[a .. suf] = nil end
    end
    if not pm.y then pm.y = { cen = false, ret = false } end
  end
end

-- a position or size in cells: whole, or with up to 4 decimals (the finer grids and free placing)
function perf_num(v)
  local t = ('%.4f'):format(v):gsub('0+$', ''):gsub('%.$', '')
  return t
end

function perf_save(label)
  local lines = {}
  for _, c in ipairs(PERF_CTLS) do
    -- after the page: the parameter it is linked to (rack track guid, FX guid, index, name), when it has one
    local pm = c.params
    local link = pm.tr and (',%s,%s,%d,%s'):format(pm.tr, pm.fx, pm.idx, perf_esc(pm.pname)) or ',,,,'
    -- then: the control it is forced to be ('' automatic), the caption, the options (n name, v value, F frame) and the color
    link = link .. (',%s,%s,%s%s%s,%s'):format(pm.kind or '', perf_esc(pm.caption), pm.show_name and 'n' or '',
                    pm.show_value and 'v' or '', (pm.frame and 'F' or '') .. (pm.vertical and 'o' or ''), pm.color and ('%06X'):format(pm.color) or '')
    -- and its settings row (limits, curve, default...)
    link = link .. ',' .. ((pm.tr and pm.row) and perf_esc(param_row_encode(perf_row(c))) or '')
    -- a button: its mode (T toggle, M momentary), then the off and the on values (0..1 of the parameter's range)
    link = link .. ',' .. (c.type == 'button' and ('%s%.6f;%.6f'):format(pm.mode == 'momentary' and 'M' or 'T', pm.off_val or 0, pm.on_val or 1) or '')
    -- then the control that owns it (a frame), and what only some kinds have (label, frame, value box)
    link = link .. ',' .. (c.owner or '') .. ',' .. perf_extra_encode(c)
    if c.type == 'line' then          -- a line: its two ends (grid points) take the place of the size
      lines[#lines + 1] = ('%s,%s,%s,%s,%s,%s,%s%s'):format(c.id, c.type, perf_num(c.col), perf_num(c.row), perf_num(c.x2), perf_num(c.y2), c.page, link)
    else
      lines[#lines + 1] = ('%s,%s,%s,%s,%s,%s,%s%s'):format(c.id, c.type, perf_num(c.col), perf_num(c.row), perf_num(c.cw), perf_num(c.ch), c.page, link)
    end
  end
  local pages = {}
  for _, pg in ipairs(PERF_PAGES) do pages[#pages + 1] = pg.id .. ',' .. pg.name end
  perf_set('perf_pages', table.concat(pages, '\n'))
  perf_set('perf_controls', table.concat(lines, '\n'))
  perf_set('perf_seq', tostring(PERF_SEQ))
  PERF_RAW = nil
  perf_undo_mark(label or 'Performance panel')
end

-- read again when the project changes (a project tab, a new, closed or opened project, an undo): it is the
-- project's own saved text that counts, so the controls are always the open project's
function perf_page(id)
  for _, pg in ipairs(PERF_PAGES) do if pg.id == id then return pg end end
end

PERF_PAGE_SAVED = nil
function perf_load_if_needed()
  -- the page shown is remembered (for the next time the script starts): it comes back if the open project still has it
  if PERF_PAGE_ID == nil and PERF_PAGE_SAVED == nil then
    local saved = reaper.GetExtState(EXT_SECTION, 'perfpage')
    PERF_PAGE_SAVED = saved
    if saved ~= '' then PERF_PAGE_ID = saved end
  end
  if PERF_PAGE_ID and PERF_PAGE_ID ~= PERF_PAGE_SAVED then
    PERF_PAGE_SAVED = PERF_PAGE_ID
    save_setting('perfpage', PERF_PAGE_ID)
  end
  local proj = reaper.EnumProjects(-1)
  local cnt = reaper.GetProjectStateChangeCount(0)
  if proj == PERF_PROJ and cnt == PERF_CNT then return end
  PERF_PROJ, PERF_CNT = proj, cnt
  local str = perf_get('perf_controls')
  local seq = perf_get('perf_seq')
  local look = perf_get('perf_cfg')
  local pstr = perf_get('perf_pages')
  local raw = (str or '') .. '|' .. (seq or '') .. '|' .. (look or '') .. '|' .. (pstr or '')
  if raw == PERF_RAW then return end
  PERF_RAW = raw
  -- the panel's look: this project's, or the defaults when it has none yet
  local vals = {}
  for k, v in (look or ''):gmatch('([%w_]+)=([^;]*)') do vals[k] = tonumber(v) end
  for _, e in ipairs(SCHEMA) do
    if e.proj then CFG[e.key] = clamp(vals[e.key] or e.def, e.min or 0, e.max or 0xFFFFFF) end
  end
  -- the pages: this project's, or three placeholders for a project that has none yet
  PERF_PAGES = {}
  for line in (pstr or ''):gmatch('[^\n]+') do
    local id, name = line:match('^([^,]+),(.*)$')
    if id then PERF_PAGES[#PERF_PAGES + 1] = { id = id, name = name } end
  end
  if #PERF_PAGES == 0 then
    for i = 1, 3 do PERF_PAGES[i] = { id = 'p' .. i, name = 'Page ' .. i } end
  end
  if not perf_page(PERF_PAGE_ID) then PERF_PAGE_ID = PERF_PAGES[1].id; PERF_SEL, PERF_RS, PERF_MV = nil, nil, nil end
  PERF_CTLS = {}
  for line in (str or ''):gmatch('[^\n]+') do
    local f = {}
    for part in (line .. ','):gmatch('([^,]*),') do f[#f + 1] = part end
    local id, kind = f[1], f[2]
    local legacy_vertical = false
    if kind == 'hslider' or kind == 'vslider' then      -- the two placeholder sliders became one
      legacy_vertical = kind == 'vslider'
      kind = 'slider'
    end
    if id and CTL_TYPES[kind] and tonumber(f[3]) and tonumber(f[4]) and tonumber(f[5]) and tonumber(f[6]) then
      -- (controls saved before there were pages go on the first page)
      local c = { id = id, type = kind, col = tonumber(f[3]), row = tonumber(f[4]), cw = tonumber(f[5]), ch = tonumber(f[6]),
                  page = perf_page(f[7]) and f[7] or PERF_PAGES[1].id, params = perf_new_params(CTL_TYPES[kind].name, kind) }
      if kind == 'line' then c.x2, c.y2, c.cw, c.ch = c.cw, c.ch, nil, nil end
      if legacy_vertical then c.params.vertical = true end
      if f[8] and f[8] ~= '' and f[9] and f[9] ~= '' and tonumber(f[10]) then      -- the parameter it is linked to
        c.params.tr, c.params.fx, c.params.idx = f[8], f[9], tonumber(f[10])
        c.params.pname = perf_unesc(f[11])
      end
      local pm = c.params
      if PERF_FORCE_OK[f[12] or ''] and f[12] ~= '' then pm.kind = f[12] end
      if f[13] and f[13] ~= '' then pm.caption = perf_unesc(f[13]) end
      if f[14] then                                -- (saved before these options existed: they keep their start values)
        pm.show_name, pm.show_value, pm.frame = f[14]:find('n') ~= nil, f[14]:find('v') ~= nil, f[14]:find('F') ~= nil
        pm.vertical = f[14]:find('o') ~= nil or legacy_vertical      -- (an old vertical placeholder has no 'o' saved)
      end
      if f[15] and f[15] ~= '' then pm.color = tonumber(f[15], 16) end
      if pm.tr and f[16] and f[16] ~= '' then pm.row = param_row_decode(perf_unesc(f[16])) end
      if f[18] and f[18] ~= '' then c.owner = f[18] end
      if f[19] and f[19] ~= '' then perf_extra_decode(c, f[19]) end
      if c.type == 'button' and not (f[17] and f[17] ~= '') then pm.show_value = false end   -- (a button placed before 0.15.56)
      if c.type == 'button' and f[17] and f[17] ~= '' then
        local m, lo, hi = f[17]:match('^(%a)([%d%.%-]+);([%d%.%-]+)$')
        if m then pm.mode, pm.off_val, pm.on_val = (m == 'M') and 'momentary' or 'toggle', tonumber(lo) or 0, tonumber(hi) or 1 end
      end
      if c.type == 'slider' then                          -- a slider lies along its longer side (one made by an earlier
        if not c.params.vertical and c.cw < c.ch then c.params.vertical = true       -- version could be turned the wrong way)
        elseif c.params.vertical and c.ch < c.cw then c.params.vertical = false end
      end
      PERF_CTLS[#PERF_CTLS + 1] = c
    end
  end
  for _, c in ipairs(PERF_CTLS) do                    -- an owner that is not there any more: released
    if c.owner and not (perf_find(c.owner) and perf_find(c.owner).type == 'frame') then c.owner = nil end
  end
  PERF_SEQ = tonumber(seq) or 0
  for _, c in ipairs(PERF_CTLS) do PERF_SEQ = math.max(PERF_SEQ, tonumber(c.id:match('%d+')) or 0) end
end

function perf_add_control(kind, col, row)
  local def = CTL_TYPES[kind]
  PERF_SEQ = PERF_SEQ + 1
  local c = { id = 'c' .. PERF_SEQ, type = kind, col = col, row = row, cw = def.cw, ch = def.ch,
              page = PERF_PAGE_ID, params = perf_new_params(def.name, kind) }
  if kind == 'line' then c.x2, c.y2, c.cw, c.ch = col + def.cw, row, nil, nil end
  PERF_CTLS[#PERF_CTLS + 1] = c
  PERF_SEL = c.id
  perf_update_owner(c)
  perf_save('Add a control')
end

---------------------------------------------------------------- design mode

-- The order the controls are stacked in (what covers what) is the order of PERF_CTLS: the last is on top. Arrange: 'front' (Bring to
-- Front), 'forward' (Bring Forward: above the next control that overlaps it), 'backward' (Send Backward), 'back' (Send to Back).
-- Frames are stacked by their size, not by this order, so they are left out.
function perf_arrange(selection, op)
  local set = {}
  for _, c in ipairs(selection) do if c.type ~= 'frame' then set[c.id] = true end end
  if next(set) == nil then return end
  local list = PERF_CTLS
  local function layer(c) return c.type == 'line' and 2 or 1 end
  local function overlaps(a, b)
    if a.page ~= b.page or layer(a) ~= layer(b) or b.type == 'frame' then return false end
    local l1, t1, r1, b1 = perf_rect(a)
    local l2, t2, r2, b2 = perf_rect(b)
    return l1 <= r2 and r1 >= l2 and t1 <= b2 and b1 >= t2
  end
  if op == 'front' or op == 'back' then
    local keep, mv = {}, {}
    for _, c in ipairs(list) do if set[c.id] then mv[#mv + 1] = c else keep[#keep + 1] = c end end
    local all = {}
    for _, c in ipairs(op == 'front' and keep or mv) do all[#all + 1] = c end
    for _, c in ipairs(op == 'front' and mv or keep) do all[#all + 1] = c end
    for i = #list, 1, -1 do list[i] = nil end
    for i, c in ipairs(all) do list[i] = c end
  elseif op == 'forward' then
    for i = #list - 1, 1, -1 do
      local c = list[i]
      if set[c.id] then
        for j = i + 1, #list do
          if not set[list[j].id] and overlaps(c, list[j]) then table.remove(list, i); table.insert(list, j, c); break end
        end
      end
    end
  else
    for i = 2, #list do
      local c = list[i]
      if set[c.id] then
        for j = i - 1, 1, -1 do
          if not set[list[j].id] and overlaps(c, list[j]) then table.remove(list, i); table.insert(list, j, c); break end
        end
      end
    end
  end
  perf_save('Arrange')
end

-- Copy, Cut, Paste: the copied controls (a copy of each, with its settings) wait in PERF_CLIP; a paste makes new ones a little
-- to the right and down (more at each paste), on the page shown, and only they are selected.
PERF_CLIP = nil
function perf_deep(t, seen)
  if type(t) ~= 'table' then return t end
  seen = seen or {}
  if seen[t] then return seen[t] end
  local r = {}
  seen[t] = r
  for k, v in pairs(t) do r[k] = perf_deep(v, seen) end
  return r
end

function perf_copy(selection)
  local items = {}
  for _, c in ipairs(PERF_CTLS) do
    for _, sc in ipairs(selection) do if sc.id == c.id then items[#items + 1] = perf_deep(c) end end
  end
  if #items > 0 then PERF_CLIP = { items = items, n = 0 } end
end

function perf_cut(selection)
  perf_copy(selection)
  local ids = {}
  for _, c in ipairs(selection) do ids[#ids + 1] = c.id end
  for _, id in ipairs(ids) do perf_remove(id, false) end
end

function perf_paste()
  if not PERF_CLIP or #PERF_CLIP.items == 0 then return end
  PERF_CLIP.n = PERF_CLIP.n + 1
  local d = PERF_CLIP.n
  local g = PERF_GRID
  local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
  for _, c in ipairs(PERF_CLIP.items) do
    local a, b2, c2, d2 = perf_rect(c)
    l, t, r, b = math.min(l, a), math.min(t, b2), math.max(r, c2), math.max(b, d2)
  end
  local dx, dy = d, d
  if g then                                                      -- kept inside the grid
    if r + dx > g.cols then dx = math.max(g.cols - r, -l) end
    if b + dy > g.rows then dy = math.max(g.rows - b, -t) end
  end
  local map, new = {}, {}
  for _, c in ipairs(PERF_CLIP.items) do
    PERF_SEQ = PERF_SEQ + 1
    local n = perf_deep(c)
    map[c.id] = 'c' .. PERF_SEQ
    n.id, n.page = 'c' .. PERF_SEQ, PERF_PAGE_ID
    n.col, n.row = n.col + dx, n.row + dy
    if n.type == 'line' then n.x2, n.y2 = n.x2 + dx, n.y2 + dy end
    new[#new + 1] = n
    PERF_CTLS[#PERF_CTLS + 1] = n
  end
  local multi = {}
  for _, n in ipairs(new) do
    n.owner = nil
    perf_update_owner(n)
    multi[n.id] = true
  end
  PERF_SEL, PERF_MULTI = new[#new].id, multi                    -- only the new ones are selected
  perf_save('Paste')
end

function perf_set_design(on)
  on = on and S.view == 'perf' and not is_locked()
  if on and not S.design then raise_window('perf_lib') end
  S.design = on
  S.lib_open = on
  S.cinsp_open = on                                  -- (the control inspector opens with the palette)
  if not on then PERF_SEL, PERF_RS, PERF_MV = nil, nil, nil; S.cinsp_open, CPICK.win = false, false end
end

-- the pencil button, next to the title box and as tall as it: a frame, and a pencil drawn from corner to corner
-- (tip at the lower left, eraser at the upper right); lit while design mode is on, brighter when pointed at
function draw_pencil(dl, x, y, s, on, enabled, hov)
  local ink = perf_ink()
  local a = enabled and 0xFF or 0x50
  local col = (ink & 0xFFFFFF00) | a
  if on or (hov and enabled) then
    ig.DrawList_AddRectFilled(dl, x, y, x + s, y + s, (ink & 0xFFFFFF00) | (on and 0x40 or 0x28), ROUNDING)
  end
  ig.DrawList_AddRect(dl, x, y, x + s, y + s, (hov and enabled) and col or ((ink & 0xFFFFFF00) | math.floor(a * 0.7)), ROUNDING, 0, hov and 2 or 1)

  -- the pencil is a rod along (ux, uy), from the tip to the eraser; nx, ny is across it
  local cx, cy = x + s / 2, y + s / 2
  local len, half = s * 0.78, s * 0.095
  local ux, uy = 0.7071, -0.7071
  local nx, ny = 0.7071, 0.7071
  local function pt(along, across) return cx + ux * (along - len / 2) + nx * across, cy + uy * (along - len / 2) + ny * across end
  local tipx, tipy = pt(0, 0)
  local c1x, c1y = pt(len * 0.22, -half)
  local c2x, c2y = pt(len * 0.22, half)
  local b1x, b1y = pt(len * 0.80, -half)
  local b2x, b2y = pt(len * 0.80, half)
  local e1x, e1y = pt(len, -half)
  local e2x, e2y = pt(len, half)
  local fx, fy = pt(len * 0.86, -half)       -- the metal band between the body and the eraser
  local gx, gy = pt(len * 0.86, half)
  local wood = (0xE8C890 << 8) | a
  local rubber = (0xE88A8A << 8) | a
  local lead = (0x303030 << 8) | a
  local body = (0xF0C040 << 8) | a
  -- the eraser (end), the band, the body, the sharpened wood and the lead tip
  ig.DrawList_AddQuadFilled(dl, b2x, b2y, b1x, b1y, e1x, e1y, e2x, e2y, rubber)
  ig.DrawList_AddQuadFilled(dl, c1x, c1y, c2x, c2y, b2x, b2y, b1x, b1y, body)
  ig.DrawList_AddTriangleFilled(dl, tipx, tipy, c1x, c1y, c2x, c2y, wood)
  local lx1, ly1 = pt(len * 0.07, -half * 0.33)
  local lx2, ly2 = pt(len * 0.07, half * 0.33)
  ig.DrawList_AddTriangleFilled(dl, tipx, tipy, lx1, ly1, lx2, ly2, lead)
  ig.DrawList_AddLine(dl, fx, fy, gx, gy, (0x707070 << 8) | a, 2)
  -- an outline all around, so it reads on any background
  local o = (0x101010 << 8) | a
  ig.DrawList_AddLine(dl, tipx, tipy, c1x, c1y, o, 1)
  ig.DrawList_AddLine(dl, tipx, tipy, c2x, c2y, o, 1)
  ig.DrawList_AddLine(dl, c1x, c1y, e1x, e1y, o, 1)
  ig.DrawList_AddLine(dl, c2x, c2y, e2x, e2y, o, 1)
  ig.DrawList_AddLine(dl, e1x, e1y, e2x, e2y, o, 1)
end

-- the frame of a small tool button of the title row (like the pencil's): lit when on, brighter when pointed at
function perf_tool_frame(dl, x, y, s, on, hov)
  local ink = perf_ink()
  if on or hov then ig.DrawList_AddRectFilled(dl, x, y, x + s, y + s, (ink & 0xFFFFFF00) | (on and 0x40 or 0x28), ROUNDING) end
  ig.DrawList_AddRect(dl, x, y, x + s, y + s, hov and ink or ((ink & 0xFFFFFF00) | 0xB0), ROUNDING, 0, hov and 2 or 1)
end

-- a cog: a ring with eight teeth and a dot, centred in its frame (frame and cog on whole pixels, the circles with a fixed
-- number of sides so the teeth and the ring line up all around)
function draw_cog_icon(dl, x, y, s, hov)
  local X0, Y0, S = math.floor(x + 0.5), math.floor(y + 0.5), math.floor(s + 0.5)
  perf_tool_frame(dl, X0, Y0, S, false, hov)
  local ink = perf_ink()
  local cx, cy, r = X0 + S / 2, Y0 + S / 2, S * 0.22
  local w = math.max(2, S * 0.1)
  for i = 0, 7 do
    local a = i * math.pi / 4
    local ca, sa = math.cos(a), math.sin(a)
    ig.DrawList_AddLine(dl, cx + ca * r, cy + sa * r, cx + ca * (r + S * 0.13), cy + sa * (r + S * 0.13), ink, w)
  end
  ig.DrawList_AddCircle(dl, cx, cy, r, ink, 32, w)
  ig.DrawList_AddCircleFilled(dl, cx, cy, r * 0.35, ink, 16)
end

-- a horseshoe magnet pointing to the lower left (its two poles there, red and white), drawn on whole pixels: the U is a
-- thick arc and two legs, in the frame's middle; on: sticking is active; accent: sticking to the other controls (grid
-- hidden), in a color of its own
function draw_magnet_icon(dl, x, y, s, on, accent, hov)
  perf_tool_frame(dl, x, y, s, on, hov)
  local ink = perf_ink()
  local a = on and 0xFF or 0x70
  -- red with silver ends while it sticks to the grid; the accent color, red and white ends, when it sticks to controls
  local body = ((accent and T.chk_dot or 0xE04040FF) & 0xFFFFFF00) | a
  local end1 = accent and ((0xE04040 << 8) | a) or ((0xD8D8D8 << 8) | a)
  local end2 = (0xE8E8E8 << 8) | a
  local ox, oy = -0.70710678, 0.70710678                -- where it points (down and left)
  local px_, py_ = 0.70710678, 0.70710678               -- across it
  local th = math.max(3, math.floor(s * 0.16 + 0.5))    -- the thickness of the U
  local rr = math.floor(s * 0.17 + 0.5)                 -- the middle of the U's bend
  local leg = math.floor(s * 0.2 + 0.5)                 -- how far the legs reach out of the bend
  local pole = math.max(2, math.floor(s * 0.11 + 0.5))  -- the colored ends
  -- the bend's centre: the whole magnet centred in the frame, on a pixel's middle
  local cx = math.floor(x + s / 2 - ox * (leg - rr) / 2) + 0.5
  local cy = math.floor(y + s / 2 - oy * (leg - rr) / 2) + 0.5
  local base = math.atan(py_, px_)                       -- the bend goes from one leg, round the back, to the other
  ig.DrawList_PathArcTo(dl, cx, cy, rr, base - math.pi, base, 16)
  ig.DrawList_PathStroke(dl, body, 0, th)
  local function quad(along0, along1, side, col)
    local hx, hy = px_ * th / 2, py_ * th / 2
    local sx, sy = cx + px_ * rr * side, cy + py_ * rr * side
    local x0, y0 = sx + ox * along0, sy + oy * along0
    local x1, y1 = sx + ox * along1, sy + oy * along1
    ig.DrawList_AddQuadFilled(dl, x0 - hx, y0 - hy, x0 + hx, y0 + hy, x1 + hx, y1 + hy, x1 - hx, y1 - hy, col)
  end
  quad(0, leg - pole, 1, body)
  quad(0, leg - pole, -1, body)
  quad(leg - pole, leg, 1, end1)
  quad(leg - pole, leg, -1, end2)
end

-- a little grid: 3 x 3 even cells, 1 px lines on whole pixels
function draw_grid_icon(dl, x, y, s, hov)
  perf_tool_frame(dl, x, y, s, false, hov)
  local ink = perf_ink()
  local cell = math.max(2, math.floor((s * 0.56) / 3))
  local tot = cell * 3
  local x1 = math.floor(x + (s - tot) / 2)
  local y1 = math.floor(y + (s - tot) / 2)
  for i = 0, 3 do
    ig.DrawList_AddRectFilled(dl, x1 + i * cell, y1, x1 + i * cell + 1, y1 + tot + 1, ink)
    ig.DrawList_AddRectFilled(dl, x1, y1 + i * cell, x1 + tot + 1, y1 + i * cell + 1, ink)
  end
end

-- a trash can, on whole pixels: a lid with its handle, and the can with two grooves
function draw_trash_icon(dl, x, y, s, col)
  local X0, Y0, S = math.floor(x + 0.5), math.floor(y + 0.5), math.floor(s + 0.5)
  local w = math.max(6, math.floor(S * 0.4) // 2 * 2)        -- the can's width (even, so it centres)
  local cx = X0 + S // 2
  local top = Y0 + math.floor(S * 0.24)
  local bot = Y0 + S - math.floor(S * 0.22)
  local hw = w // 2
  ig.DrawList_AddRectFilled(dl, cx - 2, top, cx + 2, top + 2, col)                       -- the handle
  ig.DrawList_AddRectFilled(dl, cx - hw - 2, top + 2, cx + hw + 2, top + 4, col)         -- the lid
  local c0 = top + 5
  ig.DrawList_AddRectFilled(dl, cx - hw, c0, cx + hw, c0 + 2, col)                      -- the can: top edge
  ig.DrawList_AddRectFilled(dl, cx - hw, bot - 2, cx + hw, bot, col)                    -- bottom
  ig.DrawList_AddRectFilled(dl, cx - hw, c0, cx - hw + 2, bot, col)                     -- sides
  ig.DrawList_AddRectFilled(dl, cx + hw - 2, c0, cx + hw, bot, col)
  ig.DrawList_AddRectFilled(dl, cx - 1, c0 + 3, cx + 1, bot - 3, col)                   -- a groove in the middle
end

-- deletes a page and the controls on it; the page next to it is shown
function perf_delete_page(pid)
  if #PERF_PAGES <= 1 then return end
  local at
  for i, pg in ipairs(PERF_PAGES) do if pg.id == pid then at = i end end
  if not at then return end
  table.remove(PERF_PAGES, at)
  for i = #PERF_CTLS, 1, -1 do if PERF_CTLS[i].page == pid then table.remove(PERF_CTLS, i) end end
  if PERF_PAGE_ID == pid then PERF_PAGE_ID = PERF_PAGES[math.min(at, #PERF_PAGES)].id end
  PERF_SEL, PERF_MULTI, PERF_RS, PERF_MV = nil, {}, nil, nil
  perf_save('Delete a page')
end

-- the cell under a dragged control of w x h cells, kept inside the grid; nil when the pointer is outside
function perf_snap(kind, mx, my)
  local g = PERF_GRID
  local def = CTL_TYPES[kind]
  if not g or not def or def.cw > g.cols or def.ch > g.rows then return nil end
  if mx < g.x or my < g.y or mx > g.x + g.w or my > g.y + g.h then return nil end
  if kind == 'line' then           -- a line sits on grid points: its start is the nearest one, 4 cells long
    local col, row = cell_round((mx - g.x) / g.cs - def.cw / 2), cell_round((my - g.y) / g.cs)
    if perf_mode() == 'objects' then
      local xs, ys = perf_edges({})
      col = col + perf_stick('x', { col, col + def.cw }, xs, { col, row, col + def.cw, row })
      row = row + perf_stick('y', { row }, ys, { col, row, col + def.cw, row })
    end
    return clamp(col, 0, g.cols - def.cw), clamp(row, 0, g.rows)
  end
  local col = cell_round((mx - g.x) / g.cs - def.cw / 2)
  local row = cell_round((my - g.y) / g.cs - def.ch / 2)
  if perf_mode() == 'objects' then
    local xs, ys = perf_edges({})
    col = col + perf_stick('x', { col, col + def.cw }, xs, { col, row, col + def.cw, row + def.ch })
    row = row + perf_stick('y', { row, row + def.ch }, ys, { col, row, col + def.cw, row + def.ch })
  end
  return clamp(col, 0, g.cols - def.cw), clamp(row, 0, g.rows - def.ch)
end

---------------------------------------------------------------- selecting and resizing

-- How things are placed. The magnet on with the grid shown: on the grid, whose cells are the large ones, half or a
-- quarter of them (S.perf_grid). The magnet on with the grid hidden: free, but sticking to the sides of the other controls
-- (perf_pull). The magnet off: free, to the pixel. Sizes of the controls are in large cells whatever the grid.
PERF_STEPS = { large = 1, medium = 0.5, small = 0.25 }
function perf_mode()
  if not S.perf_magnet then return 'free' end
  return S.perf_hide and 'objects' or 'grid'
end
function perf_step()
  if perf_mode() == 'grid' then return PERF_STEPS[S.perf_grid] or 1 end
  return 1 / (PERF_GRID and PERF_GRID.cs or 48)           -- a pixel
end
function perf_min_size() return perf_mode() == 'grid' and perf_step() or 0.25 end
function cell_round(v)
  local st = perf_step()
  return math.floor(v / st + 0.5) * st
end

-- the sides (left / right, top / bottom) of the controls on the page, but those in skip (ids)
function perf_edges(skip)
  local xs, ys = {}, {}
  for _, c in ipairs(PERF_CTLS) do
    if c.page == PERF_PAGE_ID and not skip[c.id] then
      local l, t, r, b = perf_rect(c)
      local rc = { l, t, r, b }
      xs[#xs + 1], xs[#xs + 2] = { v = l, rc = rc }, { v = r, rc = rc }
      ys[#ys + 1], ys[#ys + 2] = { v = t, rc = rc }, { v = b, rc = rc }
    end
  end
  return xs, ys
end

-- the guides shown while something sticks to another control: { axis 'x' / 'y', v (the line, in cells), me, to (rects) }
PERF_GUIDES = {}

-- perf_pull, and a guide drawn to what it sticks to; me: the rectangle of what moves (before the shift)
function perf_stick(axis, mine, cands, me)
  local d, e = perf_pull(mine, cands)
  if e then
    local m = { me[1], me[2], me[3], me[4] }
    if axis == 'x' then m[1], m[3] = m[1] + d, m[3] + d else m[2], m[4] = m[2] + d, m[4] + d end
    PERF_GUIDES[#PERF_GUIDES + 1] = { axis = axis, v = e.v, me = m, to = e.rc }
  end
  return d
end

-- how far to shift so that one of mine (edges) lands on one of the others' (cands), when one is within the snap distance;
-- 0 when none is
function perf_pull(mine, cands)
  local range = CFG.perf_snap_px / (PERF_GRID and PERF_GRID.cs or 48)
  local best, bd, be = 0, range, nil
  for _, m in ipairs(mine) do
    for _, c in ipairs(cands) do
      local d = c.v - m
      if math.abs(d) < bd then best, bd, be = d, math.abs(d), c end
    end
  end
  return best, be
end

-- how a kind of control can be resized: 'hv' both ways, 'h' sideways only, 'v' up and down only,
-- 'sq' keeping its shape (a square), 'ends' a line: each end moves on its own
CTL_RESIZE = { encoder = 'sq', slider = 'orient', button = 'hv', xy = 'hv', label = 'hv', frame = 'hv',
               valuebox = 'hv', meter = 'v', line = 'ends' }

-- how a control can be resized (a slider: along its own direction only)
function perf_rmode(c)
  local m = CTL_RESIZE[c.type]
  if m == 'orient' then return c.params.vertical and 'v' or 'h' end
  if c.type == 'meter' then return 'hv' end                       -- (a meter is resized on both axes)
  return m
end

-- the controls linked to a parameter (they have a parameter, a caption, options...)
function perf_single(c) return c.type == 'encoder' or c.type == 'slider' or c.type == 'button' or c.type == 'valuebox' end
-- the ones that are a dial or a track (limits, curve, the kind of control...)
function perf_dial(c) return c.type == 'encoder' or c.type == 'slider' end

---------------------------------------------------------------- frames own the controls dropped on them

-- the cells a control covers: left, top, right, bottom
function perf_rect(c)
  if c.type == 'line' then return math.min(c.col, c.x2), math.min(c.row, c.y2), math.max(c.col, c.x2), math.max(c.row, c.y2) end
  return c.col, c.row, c.col + c.cw, c.row + c.ch
end

-- is the frame fid somewhere up the chain of owners of c?
function perf_owned_by(c, fid)
  local o, n = c.owner and perf_find(c.owner), 0
  while o and n < 30 do
    if o.id == fid then return true end
    o, n = o.owner and perf_find(o.owner), n + 1
  end
  return false
end

-- everything a frame holds (what is in a frame inside it too)
function perf_members(f)
  local out = {}
  for _, m in ipairs(PERF_CTLS) do if m ~= f and perf_owned_by(m, f.id) then out[#out + 1] = m end end
  return out
end

-- the smallest frame of the page that holds c entirely (a frame is only held by a bigger one)
function perf_find_owner(c)
  local l, t, r, b = perf_rect(c)
  local best, area
  for _, f in ipairs(PERF_CTLS) do
    if f.type == 'frame' and f ~= c and f.page == c.page and not perf_owned_by(f, c.id)
       and f.col <= l and f.row <= t and f.col + f.cw >= r and f.row + f.ch >= b
       and not (c.type == 'frame' and f.cw * f.ch <= c.cw * c.ch) then
      local a = f.cw * f.ch
      if not area or a < area then best, area = f, a end
    end
  end
  return best and best.id or nil
end

function perf_update_owner(c) c.owner = perf_find_owner(c) end

-- a frame resized: what is not inside it any more is released (to a bigger frame around it, if there is one)
function perf_revalidate(f)
  for _, m in ipairs(PERF_CTLS) do
    if m.owner == f.id then
      local l, t, r, b = perf_rect(m)
      if not (f.col <= l and f.row <= t and f.col + f.cw >= r and f.row + f.ch >= b) then perf_update_owner(m) end
    end
  end
end

-- removes a control; a frame's controls go with it, or stay on the panel (held by the frame around it, if any)
function perf_remove(id, with_members)
  local c = perf_find(id)
  if not c then return end
  local gone = { [id] = true }
  if with_members then
    for _, m in ipairs(perf_members(c)) do gone[m.id] = true end
  else
    for _, m in ipairs(PERF_CTLS) do if m.owner == id then m.owner = c.owner end end
  end
  for i = #PERF_CTLS, 1, -1 do if gone[PERF_CTLS[i].id] then table.remove(PERF_CTLS, i) end end
  if PERF_SEL and gone[PERF_SEL] then PERF_SEL = nil end
  perf_save('Remove a control')
end

-- a slider turned the other way: its cells turn with it (4 x 1 becomes 1 x 4), kept inside the grid
function perf_set_orientation(c, vertical)
  if (c.params.vertical == true) == vertical then return end
  c.params.vertical = vertical
  if (vertical and c.cw > c.ch) or (not vertical and c.ch > c.cw) then      -- the cells turn with it
    c.cw, c.ch = c.ch, c.cw
  end
  local g = PERF_GRID
  if g then
    c.cw, c.ch = math.min(c.cw, g.cols), math.min(c.ch, g.rows)
    c.col, c.row = clamp(c.col, 0, g.cols - c.cw), clamp(c.row, 0, g.rows - c.ch)
  end
  perf_save('Change a control')
end

function perf_find(id)
  if not id then return nil end
  for _, c in ipairs(PERF_CTLS) do if c.id == id then return c end end
  local pid, a = id:match('^(.-):([xy]2?)$')          -- one axis of an XY pad ("c7:x", "c7:y2"): it acts like a control of its own
  if pid then
    for _, c in ipairs(PERF_CTLS) do if c.id == pid then return perf_axis(c, a) end end
  end
end

-- One axis of an XY pad, as a control-like thing ({ id, type = 'axis', params }) so the parameter picker, the link text
-- and the row settings (limits, curve, default) work on it as on any control. X is the pad's own params, Y is pm.y; the
-- pad types with four parameters also have pm.x2 and pm.y2 (PERF_XY_SLOTS).
function perf_axis(c, a)
  if not c.axes then c.axes = {} end
  local ax = c.axes[a]
  local pm = (a == 'x') and c.params or c.params[a]
  if not pm then c.params[a] = { cen = false, ret = false }; pm = c.params[a] end
  if not ax or ax.params ~= pm then ax = { id = c.id .. ':' .. a, type = 'axis', params = pm, parent = c, page = c.page }; c.axes[a] = ax end
  return ax
end

-- is it shown: on the page being shown, and on the grid (it may have got smaller)
function perf_visible(c, g)
  if c.page ~= PERF_PAGE_ID then return false end        -- on another page
  if c.type == 'line' then
    return c.col <= g.cols + 1e-6 and c.x2 <= g.cols + 1e-6 and c.row <= g.rows + 1e-6 and c.y2 <= g.rows + 1e-6
  end
  return c.col + c.cw <= g.cols + 1e-6 and c.row + c.ch <= g.rows + 1e-6
end

-- the pixels a control covers: its cells; a frame is drawn just outside them (by 1 px, the controls inside
-- keep 2 px from the cell edges), so what is placed inside a frame never touches its edge
function perf_bounds(c, g)
  local x1, y1 = g.x + c.col * g.cs, g.y + c.row * g.cs
  local x2, y2 = x1 + c.cw * g.cs, y1 + c.ch * g.cs
  if c.type == 'frame' then return x1 - 1, y1 - 1, x2 + 1, y2 + 1 end
  return x1, y1, x2, y2
end

-- the handles of a selected control: { name, x, y }
function perf_handles(c, g)
  if c.type == 'line' then
    return { { 'p1', g.x + c.col * g.cs, g.y + c.row * g.cs }, { 'p2', g.x + c.x2 * g.cs, g.y + c.y2 * g.cs } }
  end
  local x1, y1, x2, y2 = perf_bounds(c, g)
  local mx, my = (x1 + x2) / 2, (y1 + y2) / 2
  local mode = perf_rmode(c)
  if mode == 'hv' then
    return { { 'nw', x1, y1 }, { 'n', mx, y1 }, { 'ne', x2, y1 }, { 'e', x2, my },
             { 'se', x2, y2 }, { 's', mx, y2 }, { 'sw', x1, y2 }, { 'w', x1, my } }
  elseif mode == 'sq' then
    return { { 'nw', x1, y1 }, { 'ne', x2, y1 }, { 'se', x2, y2 }, { 'sw', x1, y2 } }
  elseif mode == 'h' then
    return { { 'w', x1, my }, { 'e', x2, my } }
  end
  return { { 'n', mx, y1 }, { 's', mx, y2 } }
end

HANDLE_R = 5        -- half the side of a handle

function perf_handle_at(c, g, mx, my)
  for _, h in ipairs(perf_handles(c, g)) do
    if math.abs(mx - h[2]) <= HANDLE_R + 2 and math.abs(my - h[3]) <= HANDLE_R + 2 then return h[1] end
  end
end

function seg_dist(px, py, x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  local l2 = dx * dx + dy * dy
  local t = l2 > 0 and clamp(((px - x1) * dx + (py - y1) * dy) / l2, 0, 1) or 0
  return math.sqrt((px - x1 - t * dx) ^ 2 + (py - y1 - t * dy) ^ 2)
end

-- the control under the pointer: controls first (the last placed on top), then lines, then frames (by their edge,
-- so what is inside a frame can be picked)
function perf_hit(g, mx, my)
  for i = #PERF_CTLS, 1, -1 do
    local c = PERF_CTLS[i]
    if c.type ~= 'line' and c.type ~= 'frame' and perf_visible(c, g) then
      local x1, y1, x2, y2 = perf_bounds(c, g)
      if mx >= x1 and mx <= x2 and my >= y1 and my <= y2 then return c.id end
    end
  end
  for i = #PERF_CTLS, 1, -1 do
    local c = PERF_CTLS[i]
    if c.type == 'line' and perf_visible(c, g)
       and seg_dist(mx, my, g.x + c.col * g.cs, g.y + c.row * g.cs, g.x + c.x2 * g.cs, g.y + c.y2 * g.cs) <= 6 then
      return c.id
    end
  end
  for i = #PERF_CTLS, 1, -1 do
    local c = PERF_CTLS[i]
    if c.type == 'frame' and perf_visible(c, g) then
      local x1, y1, x2, y2 = perf_bounds(c, g)
      local outer = mx >= x1 - 6 and mx <= x2 + 6 and my >= y1 - 6 and my <= y2 + 6
      local inner = mx > x1 + 6 and mx < x2 - 6 and my > y1 + 6 and my < y2 - 6
      local pt = c.params.title
      if pt and pt ~= '' then                           -- its title is a handle too
        local bx1, by1, bx2, by2 = perf_frame_title(c.params, x1, y1, x2, y2)
        if mx >= bx1 - 4 and mx <= bx2 + 4 and my >= by1 - 4 and my <= by2 + 4 then return c.id end
      end
      if outer and not inner then return c.id end
    end
  end
end

-- a handle dragged to the pointer (mx, my): the control follows on the grid
function perf_resize(c, h, g, mx, my)
  local fx, fy = (mx - g.x) / g.cs, (my - g.y) / g.cs
  if c.type == 'line' then
    local px, py = cell_round(fx), cell_round(fy)
    if perf_mode() == 'objects' then
      local xs, ys = perf_edges({ [c.id] = true })
      px = px + perf_stick('x', { px }, xs, { px, py, px, py })
      py = py + perf_stick('y', { py }, ys, { px, py, px, py })
    end
    px, py = clamp(px, 0, g.cols), clamp(py, 0, g.rows)
    if h == 'p1' then
      if not (px == c.x2 and py == c.y2) then c.col, c.row = px, py end
    elseif not (px == c.col and py == c.row) then
      c.x2, c.y2 = px, py
    end
    return
  end
  local L, T, R, B = c.col, c.row, c.col + c.cw, c.row + c.ch
  if perf_rmode(c) == 'sq' then
    local west, north = h:find('w') ~= nil, h:find('n') ~= nil
    local ax, ay = west and R or L, north and B or T            -- the corner that stays
    local sx, sy = west and -1 or 1, north and -1 or 1
    local n = math.max(perf_min_size(), cell_round(math.max(math.abs(fx - ax), math.abs(fy - ay))))
    n = math.min(n, sx > 0 and (g.cols - ax) or ax, sy > 0 and (g.rows - ay) or ay)
    local nx, ny = ax + sx * n, ay + sy * n
    L, R, T, B = math.min(ax, nx), math.max(ax, nx), math.min(ay, ny), math.max(ay, ny)
  else
    local ms = perf_min_size()
    local ex, ey = fx, fy                                -- where the dragged side goes (stuck to the others' sides when asked)
    if perf_mode() == 'objects' then
      local xs, ys = perf_edges({ [c.id] = true })
      ex, ey = cell_round(fx), cell_round(fy)
      if h:find('w') or h:find('e') then ex = ex + perf_stick('x', { ex }, xs, { ex, T, ex, B }) end
      if h:find('n') or h:find('s') then ey = ey + perf_stick('y', { ey }, ys, { L, ey, R, ey }) end
    else ex, ey = cell_round(fx), cell_round(fy) end
    if h:find('w') then L = clamp(ex, 0, R - ms) end
    if h:find('e') then R = clamp(ex, L + ms, g.cols) end
    if h:find('n') then T = clamp(ey, 0, B - ms) end
    if h:find('s') then B = clamp(ey, T + ms, g.rows) end
  end
  c.col, c.row, c.cw, c.ch = L, T, R - L, B - T
end

-- the mouse cursor that goes with a handle (a line's ends move freely: four arrows)
function perf_handle_cursor(h)
  if h == 'e' or h == 'w' then return ig.MouseCursor_ResizeEW() end
  if h == 'n' or h == 's' then return ig.MouseCursor_ResizeNS() end
  if h == 'nw' or h == 'se' then return ig.MouseCursor_ResizeNWSE() end
  if h == 'ne' or h == 'sw' then return ig.MouseCursor_ResizeNESW() end
  return ig.MouseCursor_ResizeAll()
end

-- The selected controls, as a list (in the order they were placed), and PERF_SELSET. Several can be selected (Cmd / Shift
-- + click); PERF_SEL is the one picked last. Only controls of the page shown count.
function perf_selection()
  PERF_SELSET = {}
  local out = {}
  if not PERF_SEL then PERF_MULTI = {}; return out end
  if not PERF_MULTI[PERF_SEL] then PERF_MULTI = { [PERF_SEL] = true } end
  for _, c in ipairs(PERF_CTLS) do
    if PERF_MULTI[c.id] and c.page == PERF_PAGE_ID then out[#out + 1] = c; PERF_SELSET[c.id] = true end
  end
  return out
end

-- does the segment (x1,y1)-(x2,y2) touch the rectangle?
function perf_seg_rect(x1, y1, x2, y2, rx1, ry1, rx2, ry2)
  local function inside(x, y) return x >= rx1 and x <= rx2 and y >= ry1 and y <= ry2 end
  if inside(x1, y1) or inside(x2, y2) then return true end
  local function orient(ax, ay, bx, by, cx, cy) return (bx - ax) * (cy - ay) - (by - ay) * (cx - ax) end
  local function cross(cx, cy, dx, dy)
    local o1, o2 = orient(x1, y1, x2, y2, cx, cy), orient(x1, y1, x2, y2, dx, dy)
    local o3, o4 = orient(cx, cy, dx, dy, x1, y1), orient(cx, cy, dx, dy, x2, y2)
    return (o1 > 0) ~= (o2 > 0) and (o3 > 0) ~= (o4 > 0)
  end
  return cross(rx1, ry1, rx2, ry1) or cross(rx2, ry1, rx2, ry2) or cross(rx2, ry2, rx1, ry2) or cross(rx1, ry2, rx1, ry1)
end

-- the controls a selection box (dragged from (x0, y0) to (x1, y1)) is touching; a frame only by its edge (a box drawn
-- inside a frame does not take the frame)
function perf_box_touch(g, x0, y0, x1, y1)
  local bx1, by1, bx2, by2 = math.min(x0, x1), math.min(y0, y1), math.max(x0, x1), math.max(y0, y1)
  local out = {}
  for _, c in ipairs(PERF_CTLS) do
    if perf_visible(c, g) then
      local hit
      if c.type == 'line' then
        hit = perf_seg_rect(g.x + c.col * g.cs, g.y + c.row * g.cs, g.x + c.x2 * g.cs, g.y + c.y2 * g.cs, bx1, by1, bx2, by2)
      else
        local cx1, cy1, cx2, cy2 = perf_bounds(c, g)
        hit = bx1 <= cx2 and bx2 >= cx1 and by1 <= cy2 and by2 >= cy1
        if hit and c.type == 'frame' and bx1 > cx1 + 6 and bx2 < cx2 - 6 and by1 > cy1 + 6 and by2 < cy2 - 6 then hit = false end
      end
      if hit then out[#out + 1] = c.id end
    end
  end
  return out
end

-- deleting one control: a frame with controls in it asks what to do with them
function perf_delete_one(c)
  local id = c.id
  local n = c.type == 'frame' and #perf_members(c) or 0
  if n > 0 then
    request_confirm(('The frame %s holds %d control%s.\n\nDelete them with the frame, or delete only the frame and leave them on the panel?')
                      :format(id, n, n == 1 and '' or 's'),
                    function() perf_remove(id, true) end, 'Delete them too', nil,
                    { label = 'Only the frame', fn = function() perf_remove(id, false) end })
  else
    later[#later + 1] = function() perf_remove(id, false) end
  end
end

-- deleting the selection (the Del / Backspace key)
function perf_delete_selection(selection)
  if #selection == 1 then perf_delete_one(selection[1]); return end
  local ids, frames = {}, 0
  for _, c in ipairs(selection) do ids[#ids + 1] = c.id; if c.type == 'frame' then frames = frames + 1 end end
  request_confirm(('Delete the %d selected controls?%s'):format(#ids,
                    frames > 0 and '\n\nThe controls held by a selected frame, but not selected, stay on the panel.' or ''),
                  function() for _, id in ipairs(ids) do perf_remove(id, false) end end, 'Delete')
end

-- the selection moved by (dx, dy) cells with the keyboard, as a group kept inside the grid (a frame's controls go along)
function perf_nudge(selection, g, dx, dy)
  local mem = perf_move_set(selection)
  local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
  for _, e in ipairs(mem) do
    local el, et, er, eb = perf_rect(e.m)
    l, t, r, b = math.min(l, el), math.min(t, et), math.max(r, er), math.max(b, eb)
  end
  dx, dy = clamp(dx, -l, g.cols - r), clamp(dy, -t, g.rows - b)
  if dx == 0 and dy == 0 then return end
  for _, e in ipairs(mem) do
    e.m.col, e.m.row = e.col + dx, e.row + dy
    if e.x2 then e.m.x2, e.m.y2 = e.x2 + dx, e.y2 + dy end
  end
  for _, c in ipairs(selection) do                  -- (what moved along inside a selected frame keeps its owner)
    local inside = false
    for _, f in ipairs(selection) do if f.type == 'frame' and perf_owned_by(c, f.id) then inside = true end end
    if not inside then perf_update_owner(c) end
  end
  perf_save('Move a control')
end

-- what moves when the selection is dragged: every selected control and what the selected frames hold (once each)
function perf_move_set(selection)
  local mem, seen = {}, {}
  local function add(m)
    if not seen[m.id] then
      seen[m.id] = true
      mem[#mem + 1] = { m = m, col = m.col, row = m.row, x2 = m.x2, y2 = m.y2 }
    end
  end
  for _, c in ipairs(selection) do
    add(c)
    if c.type == 'frame' then for _, m in ipairs(perf_members(c)) do add(m) end end
  end
  return mem
end

-- the selection dragged to the pointer: everything keeps its size and its place relative to the others, and moves on the
-- grid (as far as the one nearest an edge allows)
function perf_move(mv, g, mx, my)
  local rdx, rdy = (mx - g.x) / g.cs - mv.fx, (my - g.y) / g.cs - mv.fy
  local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
  for _, e in ipairs(mv.mem) do
    local el, et, er, eb
    if e.x2 then el, er, et, eb = math.min(e.col, e.x2), math.max(e.col, e.x2), math.min(e.row, e.y2), math.max(e.row, e.y2)
    else el, et, er, eb = e.col, e.row, e.col + e.m.cw, e.row + e.m.ch end
    l, t, r, b = math.min(l, el), math.min(t, et), math.max(r, er), math.max(b, eb)
  end
  -- on the grid: the top left corner lands on a grid point (something placed off the grid comes back onto it);
  -- otherwise it follows the pointer to the pixel
  local dx, dy
  if perf_mode() == 'grid' then dx, dy = cell_round(l + rdx) - l, cell_round(t + rdy) - t
  else dx, dy = cell_round(rdx), cell_round(rdy) end
  if perf_mode() == 'objects' then                    -- the group's sides stick to the sides of the controls that stay
    local skip = {}
    for _, e in ipairs(mv.mem) do skip[e.m.id] = true end
    local xs, ys = perf_edges(skip)
    dx = dx + perf_stick('x', { l + dx, r + dx }, xs, { l + dx, t + dy, r + dx, b + dy })
    dy = dy + perf_stick('y', { t + dy, b + dy }, ys, { l + dx, t + dy, r + dx, b + dy })
  end
  dx, dy = clamp(dx, -l, g.cols - r), clamp(dy, -t, g.rows - b)
  for _, e in ipairs(mv.mem) do
    e.m.col, e.m.row = e.col + dx, e.row + dy
    if e.x2 then e.m.x2, e.m.y2 = e.x2 + dx, e.y2 + dy end
  end
end

---------------------------------------------------------------- the encoder (linked to one parameter)

PERF_TRMAP, PERF_TRMAP_F = {}, -1
PERF_SEL_PAD = 4     -- a selected control's box is this many pixels outside the control, so it does not hide it
PERF_MM = {}        -- per control: what draw_control keeps between frames

-- the rack's track from its guid (the racks of the project, worked out once a frame)
function perf_track(guid)
  if PERF_TRMAP_F ~= FRAME then
    PERF_TRMAP, PERF_TRMAP_F = {}, FRAME
    for _, rk in ipairs(param_racks()) do PERF_TRMAP[rk.guid] = rk.tr end
  end
  return PERF_TRMAP[guid]
end

-- The "single control": the linked parameter's control as in a quick access row (draw_param_ctl: an encoder, a
-- pan, a drop-down, a toggle... as the parameter or the inspector says), with its value and its name (or the
-- caption) under it, each of them optional. No frame unless asked for. Colored as the parameter's rack (or the FX's
-- own color), or by the color given in the inspector. Not linked yet, or the FX is gone: the control at rest, dim.
-- In design mode it is drawn as it is, but only drawn (no mouse: the panel selects and moves it). A 1 x 1 control
-- has no text.
function perf_encoder(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  local tr = pm.tr and perf_track(pm.tr)
  local fxi = tr and fx_guid_map(tr)[pm.fx]
  local r = tr and fxi and perf_row(c)
  local mm = r and param_row_memo(tr, r, fxi)          -- (what the FX last said: missing?, its text)
  local live = mm and not mm.missing
  local cm = PERF_MM[c.id]                             -- the control's own memo (where it is turned to, the wheel...)
  if not cm then cm = {}; PERF_MM[c.id] = cm end
  local pr                                             -- linked to a property of an XY pad (FOH-Mate > Controls), not to a parameter
  if pm.psrc then tr, fxi, r, mm = nil, nil, nil, nil; pr = perf_prop(c); live = pr ~= nil end
  local base = pm.color and (((pm.color << 8) | 0xFF)) or (pr and 0x6FB4FFFF) or (live and param_row_color(fx_color(tr, pm.fx, track_color(tr)), r)) or 0x808080FF
  -- pointed at: the control lightens its outline like every control does (draw_encoder, draw_slider...), and its FX
  -- glows in its rack above, in the color of the control, as the quick access rows' FX do
  if live and not pr and not design and ig.IsWindowHovered(ctx) and mouse_in(x, y, x + w, y + h) then
    row_hot_now, row_hot_col_now = pm.fx, base
    hint_hovered('Drag or scroll: change the value' .. ((pm.row and pm.row.def) and '  \194\183  double-click: the default' or ''))
  end
  local rc = rack_colors(base, false)
  local grey = (ink & 0xFFFFFF00)
  if pm.frame then
    ig.DrawList_AddRectFilled(dl, x, y, x + w, y + h, (live or pm.color) and rc.bg or (grey | 0x18), 6)
    ig.DrawList_AddRect(dl, x, y, x + w, y + h, (live or pm.color) and rc.border or (grey | 0x60), 6, 0, 1)
  end
  if selected then ig.DrawList_AddRect(dl, x - PERF_SEL_PAD, y - PERF_SEL_PAD, x + w + PERF_SEL_PAD, y + h + PERF_SEL_PAD, sel_col, 8, 0, 2) end
  local lh = ig.GetTextLineHeight(ctx)
  local tiny = c.cw == 1 and c.ch == 1
  local caption = (pm.caption and pm.caption ~= '') and pm.caption or (pr and pr.name) or (live and pm.pname or ((pm.tr or pm.psrc) and 'Parameter missing' or 'No parameter'))
  local show_name = pm.show_name and not tiny
  local show_value = pm.show_value and not tiny and live
  local rows = (show_name and 1 or 0) + (show_value and 1 or 0)
  local text_h = rows * lh + (rows > 0 and 6 or 0)
  -- a slider needs room for its track (with its marks and brackets): when the cells are too low for that and the
  -- text, the value goes first, then the name
  if c.type == 'slider' and not pm.vertical then
    while h - text_h - 8 < 26 and rows > 0 do
      if show_value then show_value = false else show_name = false end
      rows = (show_name and 1 or 0) + (show_value and 1 or 0)
      text_h = rows * lh + (rows > 0 and 6 or 0)
    end
  end
  -- the control sits in what is left above the text, smaller than its area so the marks and arcs around it fit
  local half = math.min(w - 8, h - text_h - 8) / 2
  local kr = math.max(6, half / 1.4)
  local kcx, kcy = x + w / 2, y + 4 + (h - text_h - 8) / 2 + (rows > 0 and 0 or 0)
  local f = math.max(0.4, kr / 20)
  -- a slider: a rectangle above the text, as long as the cells allow; its scale follows its thickness
  local slider
  if c.type == 'slider' then
    local sx, sy, sw, sh = x + 4, y + 4, w - 8, h - text_h - 8
    slider = { x = sx, y = sy, w = sw, h = sh, vertical = pm.vertical == true }
    f = clamp(math.min(sw, sh) / 30, 0.4, 1.4)
    kr = math.max(6, math.min(sw, sh) / 2 / 1.4)
    kcx, kcy = sx + sw / 2, sy + sh / 2
  end
  local norm, vtxt, kind = 0, '', nil
  if pr then
    norm, vtxt = pr.norm, pr.text
  elseif live then
    norm = reaper.TrackFX_GetParamNormalized(tr, fxi, pm.idx)
    if norm ~= mm.norm or FRAME - (mm.f_txt or -99) >= 30 then
      local _, txt = reaper.TrackFX_GetFormattedParamValue(tr, fxi, pm.idx)
      mm.vtxt, mm.norm, mm.f_txt = param_vtext(txt, norm, pm.pname, tr, fxi), norm, FRAME
    end
    vtxt = mm.vtxt or ''
    kind = param_kind(tr, fxi, r)
  end
  local on = live or pm.color
  local cl = { body = on and rc.sec_bg or (grey | 0x20), col = on and rc.border or (grey | 0x80), ptr = live and T.dots or T.dim }
  if pr then
    local o = { body = cl.body, col = cl.col, ptr = cl.ptr, s = f, def = pr.def, static = design and true or nil }
    local newv
    if slider then newv = draw_slider('pc' .. c.id, slider, norm, o) else newv = draw_encoder('pc' .. c.id, kcx, kcy, kr, norm, o) end
    if newv then pr.apply(newv) end
  elseif live then
    local newv = draw_param_ctl('pc' .. c.id, tr, fxi, r, kind, kind.kind, cm, norm, kcx, kcy, kr, f, cl, 'perfpanel', design, slider)
    if newv then reaper.TrackFX_SetParamNormalized(tr, fxi, pm.idx, newv) end
    -- where the control is turned to is also what the Inspector's curve graph shows (its dot): a curve that reaches a value at
    -- several places (up, then down) would otherwise show the dot on the wrong one
    if mm and cm.cpos and cm.csig then mm.cpos, mm.cu, mm.csig, mm.ct = cm.cpos, cm.cu, cm.csig, cm.ct end
  else
    if slider then draw_slider('pc' .. c.id, slider, 0, { body = cl.body, col = cl.col, ptr = cl.ptr, s = f, static = true })
    else draw_encoder('pc' .. c.id, kcx, kcy, kr, 0, { body = cl.body, col = cl.col, ptr = cl.ptr, s = f, static = true }) end
  end
  local ty = y + h - text_h - 1 + 3
  if show_value then
    local vt = fit_text(vtxt, w - 8)
    ig.DrawList_AddText(dl, math.floor(x + (w - ig.CalcTextSize(ctx, vt)) / 2), math.floor(ty), (ink & 0xFFFFFF00) | 0xC0, vt)
    ty = ty + lh
  end
  if show_name then
    local nm = fit_text(caption, w - 8)
    ig.DrawList_AddText(dl, math.floor(x + (w - ig.CalcTextSize(ctx, nm)) / 2), math.floor(ty), live and ink or (grey | 0x90), nm)
  end
end

-- A button, linked to one parameter: it puts the parameter at its "on" value or its "off" value (set in the inspector,
-- each a place in the parameter's range). Toggle: a click switches; Momentary: on while the mouse is held, off when let
-- go. It is lit when the parameter is nearer its on value. It shows its label (the caption or the parameter's name),
-- and the parameter's value only if asked for. Not linked, or the FX is gone: at rest, dim.
function perf_button(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  local tr = pm.tr and perf_track(pm.tr)
  local fxi = tr and fx_guid_map(tr)[pm.fx]
  local r = tr and fxi and perf_row(c)
  local mm = r and param_row_memo(tr, r, fxi)
  local live = mm and not mm.missing
  local lo, hi = pm.off_val or 0, pm.on_val or 1
  local base = pm.color and (((pm.color << 8) | 0xFF)) or (live and param_row_color(fx_color(tr, pm.fx, track_color(tr)), r)) or 0x808080FF
  local rc = rack_colors(base, false)
  local grey = (ink & 0xFFFFFF00)
  local norm = live and reaper.TrackFX_GetParamNormalized(tr, fxi, pm.idx) or lo
  local hov, held = false, false
  if live and not design then                      -- (design: only drawn, the panel selects and moves it)
    ig.SetCursorScreenPos(ctx, x, y)
    ig.InvisibleButton(ctx, '##pb' .. c.id, w, h)
    hov, held = ig.IsItemHovered(ctx), ig.IsItemActive(ctx)
    if pm.mode == 'momentary' then
      if ig.IsItemActivated(ctx) then reaper.TrackFX_SetParamNormalized(tr, fxi, pm.idx, hi)
      elseif ig.IsItemDeactivated(ctx) then reaper.TrackFX_SetParamNormalized(tr, fxi, pm.idx, lo) end
    elseif ig.IsItemActivated(ctx) then
      local is_on = math.abs(norm - hi) < math.abs(norm - lo)
      reaper.TrackFX_SetParamNormalized(tr, fxi, pm.idx, is_on and lo or hi)
    end
    if hov and ig.IsWindowHovered(ctx) then
      row_hot_now, row_hot_col_now = pm.fx, base
      hint_hovered(pm.mode == 'momentary' and 'Hold: on while the mouse button is down' or 'Click: switch on / off')
    end
    norm = reaper.TrackFX_GetParamNormalized(tr, fxi, pm.idx)
  end
  local on = live and (math.abs(norm - hi) < math.abs(norm - lo) or (held and pm.mode == 'momentary'))
  local fill = live and (on and rc.border or rc.sec_bg) or (grey | 0x20)
  local line = live and rc.border or (grey | 0x80)
  if hov then line = mix(line, WHITE, 0.45) end
  ig.DrawList_AddRectFilled(dl, x, y, x + w, y + h, fill, 6)
  ig.DrawList_AddRect(dl, x, y, x + w, y + h, line, 6, 0, 1)
  if selected then ig.DrawList_AddRect(dl, x - PERF_SEL_PAD, y - PERF_SEL_PAD, x + w + PERF_SEL_PAD, y + h + PERF_SEL_PAD, sel_col, 8, 0, 2) end
  -- the label, and the value under it when asked for; the text is centered
  local caption = (pm.caption and pm.caption ~= '') and pm.caption or (live and pm.pname or (pm.tr and 'Parameter missing' or 'No parameter'))
  local lines = {}
  if pm.show_name then lines[#lines + 1] = { caption, true } end
  if pm.show_value and live then
    local cm = PERF_MM[c.id]
    if not cm then cm = {}; PERF_MM[c.id] = cm end
    if norm ~= cm.norm or FRAME - (cm.f_txt or -99) >= 30 then
      local _, txt = reaper.TrackFX_GetFormattedParamValue(tr, fxi, pm.idx)
      cm.vtxt, cm.norm, cm.f_txt = param_vtext(txt, norm, pm.pname, tr, fxi), norm, FRAME
    end
    lines[#lines + 1] = { cm.vtxt or '', false }
  end
  local lh = ig.GetTextLineHeight(ctx)
  local ty = y + (h - #lines * lh) / 2
  local txtc = on and contrast_text(fill, fill) or (live and ink or (grey | 0x90))
  for _, ln in ipairs(lines) do
    local t = fit_text(ln[1], w - 8)
    local col = ln[2] and txtc or ((txtc & 0xFFFFFF00) | 0xC0)
    ig.DrawList_AddText(dl, math.floor(x + (w - ig.CalcTextSize(ctx, t)) / 2), math.floor(ty), col, t)
    ty = ty + lh
  end
end

-- the font a label asks for (nil: the panel's usual one); false when none was pushed. The size works with the newer ReaImGui.
function perf_push_font(pm)
  local fam = pm.font
  local font = (fam == 'bold' and name_font) or (fam == 'serif' and serif_font) or (fam == 'mono' and mono_font)
               or (pm.size and reg_font) or nil
  if not font then return false end
  return push_bold(font, pm.size or ig.GetFontSize(ctx))
end

-- a text cut in lines that fit w (multi: the text's own line breaks are kept, long lines are wrapped between words;
-- otherwise one line, cut with ...)
function perf_wrap(text, w, multi)
  if not multi then return { fit_text((text:gsub('[\r\n]+', ' ')), w) } end
  local out = {}
  for para in (text:gsub('\r', '') .. '\n'):gmatch('([^\n]*)\n') do
    local line = ''
    for word in para:gmatch('%S+') do
      local try = line == '' and word or (line .. ' ' .. word)
      if line ~= '' and ig.CalcTextSize(ctx, try) > w then out[#out + 1] = line; line = word else line = try end
    end
    out[#out + 1] = line
  end
  return out
end

-- A label: a text box that only shows its text, one line or several, aligned as asked (sideways and up / down), in the
-- panel's ink or a color of its own, with its own size and font. No frame unless asked for; in design mode a faint
-- outline shows where it is.
function perf_label(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  local grey = (ink & 0xFFFFFF00)
  if pm.frame then
    ig.DrawList_AddRect(dl, x, y, x + w, y + h, (ink & 0xFFFFFF00) | 0x90, 4, 0, 1)
  elseif design then
    ig.DrawList_AddRect(dl, x, y, x + w, y + h, grey | 0x30, 4, 0, 1)
  end
  if selected then ig.DrawList_AddRect(dl, x - PERF_SEL_PAD, y - PERF_SEL_PAD, x + w + PERF_SEL_PAD, y + h + PERF_SEL_PAD, sel_col, 6, 0, 2) end
  local pushed = perf_push_font(pm)
  local lh = ig.GetTextLineHeight(ctx)
  local col = pm.color and ((pm.color << 8) | 0xFF) or ink
  local lines = perf_wrap(pm.text or '', w - 8, pm.multi)
  local maxl = math.max(1, math.floor((h - 4) / lh))
  local bh = math.min(#lines, maxl) * lh
  local ty = y + 2 + (h - 4 - bh) * ((pm.va or 1) / 2)
  ig.DrawList_PushClipRect(dl, x + 1, y + 1, x + w - 1, y + h - 1, true)
  for i = 1, math.min(#lines, maxl) do
    local lw = ig.CalcTextSize(ctx, lines[i])
    local tx = x + 4 + (w - 8 - lw) * ((pm.ha or 0) / 2)
    ig.DrawList_AddText(dl, math.floor(tx), math.floor(ty), col, lines[i])
    ty = ty + lh
  end
  ig.DrawList_PopClipRect(dl)
  if pushed then ig.PopFont(ctx) end
end

-- the shapes a line's end can have, and its patterns (the inspector's choices)
-- the colors of FOH-Mate's own interface a line or a frame can take (they follow Daylight), then a color of your own.
-- A color is kept as a text: nothing (the default), "theme:key", or "rgb:RRGGBB" / "rgb:RRGGBBAA".
PERF_THEME = {
  { 'ink',    'Panel text',        function() return perf_ink() end },
  { 'border', 'Panel border',      function() return S.daylight and 0x707070FF or 0xFFFFFFFF end },
  { 'panel',  'Panel background',  function() return ((S.daylight and CFG.perf_panel_col_day or CFG.perf_panel_col) << 8) | 0xFF end },
  { 'rack',   'Rack border',       function() return rack_colors(0x808080FF, false).border end },
  { 'rackbg', 'Rack background',   function() return rack_colors(0x808080FF, false).bg end },
  { 'accent', 'Accent',            function() return T.chk_dot end },
  { 'glow',   'Highlight',         function() return T.glow end },
  { 'dim',    'Dim text',          function() return T.dim end },
  { 'byp',    'Bypass',            function() return T.byp end },
  { 'mute',   'Mute',              function() return T.mute end },
}

function perf_spec_rgba(spec, default)
  if not spec or spec == '' then return default end
  local k = spec:match('^theme:(.+)$')
  if k then
    for _, t in ipairs(PERF_THEME) do if t[1] == k then return t[3]() end end
    return default
  end
  local h = spec:match('^rgb:(%x+)$')
  if h then
    local v = tonumber(h, 16)
    if #h == 6 then v = (v << 8) | 0xFF end
    return v
  end
  return default
end

PERF_ENDS = { { 'none', 'None' }, { 'circle', 'Circle' }, { 'square', 'Square' }, { 'diamond', 'Diamond' },
              { 'arrow', 'Arrow head (outward)' }, { 'arrow_in', 'Arrow head (inward)' }, { 'bar', 'Bar' } }
PERF_PATTERNS = { { 'solid', 'Solid' }, { 'dashed', 'Dashed' }, { 'dotted', 'Dotted' }, { 'double', 'Double' } }

-- a shape at the end P (px, py) of a line; (ux, uy) is the direction pointing out of the line there
function perf_line_end(dl, shape, px, py, ux, uy, t, col)
  local nx, ny = -uy, ux
  local r = math.max(3.5, t * 1.2)
  if shape == 'circle' then
    ig.DrawList_AddCircleFilled(dl, px, py, r, col, 0)
  elseif shape == 'square' then
    ig.DrawList_AddQuadFilled(dl, px + (ux + nx) * r, py + (uy + ny) * r, px + (ux - nx) * r, py + (uy - ny) * r,
                              px - (ux + nx) * r, py - (uy + ny) * r, px - (ux - nx) * r, py - (uy - ny) * r, col)
  elseif shape == 'diamond' then
    r = r * 1.4
    ig.DrawList_AddQuadFilled(dl, px + ux * r, py + uy * r, px + nx * r, py + ny * r,
                              px - ux * r, py - uy * r, px - nx * r, py - ny * r, col)
  elseif shape == 'arrow_in' then
    local L = math.max(10, t * 3.5)
    ig.DrawList_AddTriangleFilled(dl, px - ux * L, py - uy * L, px + nx * L * 0.5, py + ny * L * 0.5,
                                  px - nx * L * 0.5, py - ny * L * 0.5, col)
  elseif shape == 'arrow' then
    local L = math.max(10, t * 3.5)
    local bx, by = px - ux * L, py - uy * L
    ig.DrawList_AddTriangleFilled(dl, px + ux * t * 0.5, py + uy * t * 0.5, bx + nx * L * 0.5, by + ny * L * 0.5,
                                  bx - nx * L * 0.5, by - ny * L * 0.5, col)
  elseif shape == 'bar' then
    r = r * 1.6
    ig.DrawList_AddLine(dl, px + nx * r, py + ny * r, px - nx * r, py - ny * r, col, math.max(1, t))
  end
end

-- how far from the end of a line it stops, for the shape at that end (so the two always join): an outward arrow head
-- starts where its base is; an inward one is narrow at its tip, so the line starts where it is as wide as the line
function perf_line_trim(shape, t, spread)
  local L = math.max(10, t * 3.5)
  if shape == 'arrow' then return L - 1 end
  if shape == 'arrow_in' then return math.max(0, L - 2 * spread) end
  return 0
end

-- A line between two grid points: thickness, color, pattern (solid, dashed, dotted, double) and a shape at each end.
function perf_line(c, dl, g, ink, selected)
  local pm = c.params
  local x1, y1, x2, y2 = g.x + c.col * g.cs, g.y + c.row * g.cs, g.x + c.x2 * g.cs, g.y + c.y2 * g.cs
  local col = perf_spec_rgba(pm.col, pm.color and ((pm.color << 8) | 0xFF) or ink)
  local t = pm.thick or 3
  local dx, dy = x2 - x1, y2 - y1
  local len = math.sqrt(dx * dx + dy * dy)
  if len < 0.5 then return end
  if selected then                          -- selected: a glow around it, so its own color still shows
    ig.DrawList_AddLine(dl, x1, y1, x2, y2, (T.glow & 0xFFFFFF00) | 0x70, t + 8)
    ig.DrawList_AddCircleFilled(dl, x1, y1, t / 2 + 4, (T.glow & 0xFFFFFF00) | 0x70, 0)
    ig.DrawList_AddCircleFilled(dl, x2, y2, t / 2 + 4, (T.glow & 0xFFFFFF00) | 0x70, 0)
  end
  local ux, uy = dx / len, dy / len
  local nx, ny = -uy, ux
  local pat = pm.pattern or 'solid'
  -- the pattern's own measures: a double line is two thin lines close together
  local th = pat == 'double' and math.max(1, t * 0.5) or t
  local off = th / 2 + math.max(1, t * 0.4) / 2
  local spread = pat == 'double' and (off + th / 2) or t / 2        -- how far the pattern reaches to each side
  -- the line stops where an end shape begins, so it always joins it without showing through it
  local tr1, tr2 = perf_line_trim(pm.end1 or 'none', t, spread), perf_line_trim(pm.end2 or 'none', t, spread)
  local sx, sy = x1 + ux * tr1, y1 + uy * tr1
  local ex, ey = x2 - ux * tr2, y2 - uy * tr2
  local plen = len - tr1 - tr2
  if plen > 0 then
    if pat == 'dashed' then
      local dash, gap = math.max(8, t * 4), math.max(5, t * 2.5)
      local p = 0
      while p < plen do
        local q = math.min(p + dash, plen)
        ig.DrawList_AddLine(dl, sx + ux * p, sy + uy * p, sx + ux * q, sy + uy * q, col, t)
        p = p + dash + gap
      end
    elseif pat == 'dotted' then
      local step = math.max(5, t * 2.4)
      local p = 0
      while p <= plen + 0.01 do
        ig.DrawList_AddCircleFilled(dl, sx + ux * p, sy + uy * p, math.max(1, t / 2), col, 0)
        p = p + step
      end
    elseif pat == 'double' then
      ig.DrawList_AddLine(dl, sx + nx * off, sy + ny * off, ex + nx * off, ey + ny * off, col, th)
      ig.DrawList_AddLine(dl, sx - nx * off, sy - ny * off, ex - nx * off, ey - ny * off, col, th)
    else
      ig.DrawList_AddLine(dl, sx, sy, ex, ey, col, t)
    end
  end
  perf_line_end(dl, pm.end1 or 'none', x1, y1, -ux, -uy, t, col)
  perf_line_end(dl, pm.end2 or 'none', x2, y2, ux, uy, t, col)
end

-- A frame: a container. Drawn under the other controls. Its title (when it has one) is at the top or the bottom, outside
-- the frame or inside it, aligned left / center / right, with or without a box around it.
-- perf_frame_title draws it (when dl is given) and returns its rectangle (the click area in design mode).
function perf_frame_title(pm, x1, y1, x2, y2, dl, ink, col)
  local pushed = push_bold(name_font, NAME_FONT_SIZE * 0.75)
  local lh = ig.GetTextLineHeight(ctx)
  local pad = pm.title_box and 4 or 0
  local t = fit_text(pm.title, x2 - x1 - 20 - 2 * pad)
  local bw, bh = ig.CalcTextSize(ctx, t) + 2 * pad, lh + 2 * pad
  local by
  if pm.title_in then by = pm.title_bottom and (y2 - 5 - bh) or (y1 + 5)
  else by = pm.title_bottom and (y2 + 3) or (y1 - 3 - bh) end
  local bx = x1 + 10 + (x2 - x1 - 20 - bw) * ((pm.title_ha or 0) / 2)
  local ox, ow = bx, bw                                -- the box around the title: as wide as the whole frame
  if pm.title_box then
    if pm.title_in then ox, ow = x1 + 5, x2 - x1 - 10 else ox, ow = x1, x2 - x1 end   -- (inside: a small gap on the sides, as above it)
  end
  if dl then
    if pm.title_box then ig.DrawList_AddRect(dl, ox, by, ox + ow, by + bh, col, 3, 0, 1) end
    ig.DrawList_AddText(dl, bx + pad, by + pad, ink, t)
  end
  if pushed then ig.PopFont(ctx) end
  return ox, by, ox + ow, by + bh
end

function perf_frame(c, dl, g, ink, selected)
  local pm = c.params
  local x1, y1, x2, y2 = perf_bounds(c, g)
  local col = perf_spec_rgba(pm.col, (ink & 0xFFFFFF00) | 0x90)
  local bg = perf_spec_rgba(pm.bg, nil)
  if bg then ig.DrawList_AddRectFilled(dl, x1, y1, x2, y2, bg, 4) end
  if selected then ig.DrawList_AddRect(dl, x1 - 2, y1 - 2, x2 + 2, y2 + 2, (T.glow & 0xFFFFFF00) | 0x90, 5, 0, 4) end
  ig.DrawList_AddRect(dl, x1, y1, x2, y2, col, 4, 0, 1.5)
  if pm.title and pm.title ~= '' then perf_frame_title(pm, x1, y1, x2, y2, dl, perf_spec_rgba(pm.tcol, ink), col) end
end

-- A value box: a box with a parameter's value and its name (the caption). Read only; when it is editable (inspector),
-- double-click it to type a value, Enter to set it, Escape to leave it.
function perf_valuebox(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  local tr = pm.tr and perf_track(pm.tr)
  local fxi = tr and fx_guid_map(tr)[pm.fx]
  local r = tr and fxi and perf_row(c)
  local mm = r and param_row_memo(tr, r, fxi)
  local live = mm and not mm.missing
  local cm = PERF_MM[c.id]
  if not cm then cm = {}; PERF_MM[c.id] = cm end
  local ms                                                      -- a display of a meter's reading (instead of a parameter)
  if pm.msrc or pm.psrc then
    tr, fxi, r, mm = nil, nil, nil, nil
    if pm.psrc then
      local pr = perf_prop(c)
      ms = pr and { text = pr.text, name = pr.name, base = 0x6FB4FFFF }
    else ms = perf_meter_value(c) end
    live = ms ~= nil
    if ms and (cm.mt or 0) + 0.12 < reaper.time_precise() then cm.mt, cm.mtext = reaper.time_precise(), ms.text end   -- (the text moves 8 times a second)
    if ms then ms.text = cm.mtext or ms.text end
  end
  local base = pm.color and (((pm.color << 8) | 0xFF)) or (ms and ms.base) or (live and param_row_color(fx_color(tr, pm.fx, track_color(tr)), r)) or 0x808080FF
  local rc = rack_colors(base, false)
  local grey = (ink & 0xFFFFFF00)
  local vtxt = ''
  if ms then
    vtxt = ms.text
  elseif live then
    local norm = reaper.TrackFX_GetParamNormalized(tr, fxi, pm.idx)
    if norm ~= cm.norm or FRAME - (cm.f_txt or -99) >= 30 then
      local _, txt = reaper.TrackFX_GetFormattedParamValue(tr, fxi, pm.idx)
      cm.vtxt, cm.norm, cm.f_txt = param_vtext(txt, norm, pm.pname, tr, fxi), norm, FRAME
    end
    vtxt = cm.vtxt or ''
  end
  local hov = live and not ms and pm.editable and not design and ig.IsWindowHovered(ctx) and mouse_in(x, y, x + w, y + h)
  if hov and not cm.edit then
    row_hot_now, row_hot_col_now = pm.fx, base
    hint_hovered('Double-click: type a value')
  end
  local line = live and rc.border or (grey | 0x80)
  if hov then line = mix(line, WHITE, 0.45) end
  ig.DrawList_AddRectFilled(dl, x, y, x + w, y + h, live and rc.sec_bg or (grey | 0x20), 6)
  ig.DrawList_AddRect(dl, x, y, x + w, y + h, line, 6, 0, 1)
  if selected then ig.DrawList_AddRect(dl, x - PERF_SEL_PAD, y - PERF_SEL_PAD, x + w + PERF_SEL_PAD, y + h + PERF_SEL_PAD, sel_col, 8, 0, 2) end
  local lh = ig.GetTextLineHeight(ctx)
  local caption = (pm.caption and pm.caption ~= '') and pm.caption or (ms and ms.name) or (live and pm.pname or ((pm.tr or pm.msrc) and 'Parameter missing' or 'No parameter'))
  if cm.edit and live and not ms and not design then            -- typing a value
    ig.SetCursorScreenPos(ctx, x + 4, y + (h - lh - 4) / 2)
    ig.SetNextItemWidth(ctx, w - 8)
    if cm.edit_new then ig.SetKeyboardFocusHere(ctx); cm.edit_new = false end
    local entered, t = ig.InputText(ctx, '##ve' .. c.id, cm.edit, ig.InputTextFlags_EnterReturnsTrue() | ig.InputTextFlags_AutoSelectAll())
    cm.edit = t
    if entered then
      local tn, tu, tis = param_text_split((t:gsub(',', '.')))
      local unit = select(2, param_text_split(vtxt))
      local nv = tis and param_find_value(tr, fxi, pm.idx, tn, tu ~= '' and tu or unit)
      if nv then reaper.TrackFX_SetParamNormalized(tr, fxi, pm.idx, nv) end
      cm.edit = nil
    elseif ig.IsItemDeactivated(ctx) then cm.edit = nil end
    return
  end
  if pm.editable and live and not ms and not design then      -- (design: only drawn)
    ig.SetCursorScreenPos(ctx, x, y)
    ig.InvisibleButton(ctx, '##vb' .. c.id, w, h)
    if ig.IsItemHovered(ctx) and ig.IsMouseDoubleClicked(ctx, 0) then cm.edit, cm.edit_new = vtxt, true end
  end
  local lines = {}
  if pm.show_value ~= false then lines[#lines + 1] = { live and vtxt or '-', true } end
  if pm.show_name then lines[#lines + 1] = { caption, false } end
  -- a meter's number: a big bold font whose size depends only on the box (never on what is written): the height allows, and the
  -- longest number ('-100.0 LUFS') still fits the width. The same size for every reading.
  local bigfs, biglh
  if ms and live and pm.show_value ~= false then
    if not PERF_BIGREF then
      local p = push_bold(head_font, 100)
      local tw = (ig.CalcTextSize(ctx, '-100.0 LUFS'))
      if p then ig.PopFont(ctx) end
      if type(tw) == 'number' and tw > 1 then PERF_BIGREF = tw else PERF_BIGREF = 600 end      -- (about 11 characters at size 100)
    end
    bigfs = math.max(8, math.min(h * (pm.show_name and 0.46 or 0.62), (w - 12) / PERF_BIGREF * 100, 96))
    local p = push_bold(head_font, bigfs)
    biglh = tonumber(ig.GetTextLineHeight(ctx)) or bigfs
    if p then ig.PopFont(ctx) end
  end
  local total = 0
  for _, ln in ipairs(lines) do total = total + ((bigfs and ln[2]) and biglh or lh) end
  local ty = y + (h - total) / 2
  ig.DrawList_PushClipRect(dl, x + 2, y + 2, x + w - 2, y + h - 2, true)
  for _, ln in ipairs(lines) do
    local big = bigfs and ln[2]
    local pushed = false
    local lhh = lh
    if big then
      pushed = push_bold(head_font, bigfs)
      lhh = biglh
    end
    local t = ln[1]
    if not big then t = fit_text(t, w - 8) end
    local col = live and ink or (grey | 0x90)
    if not ln[2] then col = (col & 0xFFFFFF00) | 0xB0 end
    ig.DrawList_AddText(dl, math.floor(x + (w - ig.CalcTextSize(ctx, t)) / 2), math.floor(ty), col, t)
    ty = ty + lhh
    if pushed then ig.PopFont(ctx) end
  end
  ig.DrawList_PopClipRect(dl)
end

-- how each kind of control is drawn (the panel calls it with the control's area)
PERF_TOP = nil                                    -- the control on top under the pointer (overlapping controls)
PERF_TOUCH = { encoder = true, slider = true, button = true, valuebox = true, xy = true, meter = true }   -- the types that take the mouse
PERF_DRAW = { encoder = perf_encoder, slider = perf_encoder, button = perf_button, valuebox = perf_valuebox, label = perf_label }

-- Linking the control c to a parameter: t = { tr, guid, idx, name } (param_pick_targets)
function perf_assign(c, t)
  local pm = c.params
  local newtr = reaper.GetTrackGUID(t.tr)
  if pm.tr ~= newtr or pm.fx ~= t.guid or pm.idx ~= t.idx then pm.row = nil end   -- (limits and curve of another parameter mean nothing here)
  local changed = pm.tr ~= newtr or pm.fx ~= t.guid or pm.idx ~= t.idx
  pm.tr, pm.fx, pm.idx, pm.pname = newtr, t.guid, t.idx, t.name
  pm.msrc, pm.mkey, pm.psrc, pm.pkey = nil, nil, nil, nil     -- (no longer a display of a meter or a property)
  if c.type == 'button' and changed then       -- a new parameter: its range, its unit; the values start at its two ends
    pm.off_val, pm.on_val = 0, 1
    local fxi = fx_guid_map(t.tr)[t.guid]
    if fxi and param_kind(t.tr, fxi, perf_row(c)).kind ~= 'toggle' then
      -- not an on / off parameter: which of the two values is where it is now?
      local cur = reaper.TrackFX_GetParamNormalized(t.tr, fxi, t.idx)
      local cid = c.id
      request_confirm(('The button is linked to "%s", which is not an on / off parameter.\n\nIs its current value (%s) the On value or the Off value of the button?')
                        :format(t.name, param_text_at(t.tr, fxi, t.idx, cur)),
                      function() local k = perf_find(cid); if k then k.params.on_val = cur; perf_save('Change a control') end end,
                      'It is the On value', nil,
                      { label = 'It is the Off value',
                        fn = function() local k = perf_find(cid); if k then k.params.off_val = cur; perf_save('Change a control') end end })
    end
  end
  perf_save('Link a control to a parameter')
end

---------------------------------------------------------------- the panel

-- The panel at the bottom of the window. It never scrolls (only the row of racks above it does); its content
-- may scroll later. A title box, then the grid area where the controls sit.
function draw_perf_panel(w, h, M)
  perf_load_if_needed()
  local x, y = ig.GetCursorScreenPos(ctx)
  if is_locked() and S.midi_learn then S.midi_learn, PERF_MIDI.listen = false, false; PERF_SEL, PERF_MULTI = nil, {} end     -- (Show mode: no MIDI learn)
  local bg = ((S.daylight and CFG.perf_panel_col_day or CFG.perf_panel_col) << 8) | 0xFF
  if S.midi_learn then bg = mix(bg, S.daylight and 0xB8A0FFFF or 0x4A2E8CFF, 0.45) end        -- (MIDI learn: the background shows it)
  local border = S.daylight and 0x707070FF or 0xFFFFFFFF
  ig.PushStyleColor(ctx, ig.Col_ChildBg(), bg)
  ig.PushStyleVar(ctx, ig.StyleVar_ChildRounding(), ROUNDING + 2)
  local vis = begin_child('perf_panel', w, h, ig.WindowFlags_NoScrollbar() | ig.WindowFlags_NoScrollWithMouse())
  ig.PopStyleVar(ctx)
  ig.PopStyleColor(ctx)
  PERF_GRID = nil
  if vis then
    local pdl = ig.GetWindowDrawList(ctx)
    local ink = perf_ink()
    ig.DrawList_AddRect(pdl, x + 1, y + 1, x + w - 1, y + h - 1, border, ROUNDING + 2, 0, 2)

    -- the title box: like a rack's name box, a little smaller, a white frame and no fill
    local pad = math.max(PAD, 4)
    local fs = NAME_FONT_SIZE * 0.85
    local th = (name_font and (fs + 8) or (M.fh + 4))
    local can = not is_locked()                              -- Show mode: no pencil, the title box takes the whole width
    local bgap = pad                                         -- the pencil button sits beside the title box, as tall as it
    local nbtn = S.design and 4 or 1                         -- design mode: cog, magnet, grid, pencil; otherwise the pencil
    -- at the very left: the two MIDI LEDs (in, out) stacked, then (Edit mode) the DIN button that turns MIDI learn on
    local ledw = math.max(8, math.floor(th * 0.34))
    local leftw = ledw + bgap + (can and 2 * (th + bgap) or 0)
    draw_midi_leds(pdl, x + pad, y + pad, ledw, th)
    if can then
      local dx0 = x + pad + ledw + bgap
      ig.SetCursorScreenPos(ctx, dx0, y + pad)
      ig.InvisibleButton(ctx, 'perf_din', th, th)
      draw_din_icon(pdl, dx0, y + pad, th, S.midi_learn == true, ig.IsItemHovered(ctx))
      if ig.IsItemClicked(ctx, 0) then
        S.midi_learn = not S.midi_learn
        PERF_MIDI.listen = false
        PERF_MIDI.selkey = ''
        if not S.midi_learn then PERF_SEL, PERF_MULTI = nil, {} end             -- (leaving MIDI learn: the selection is forgotten)
      end
      if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, S.midi_learn and 'MIDI learn is on: click a control, then send a CC or a note. Click again to leave.' or 'MIDI learn: assign CCs and notes to the controls') end
      local lx0 = dx0 + th + bgap                                  -- the list of every assignment, right of the DIN button
      ig.SetCursorScreenPos(ctx, lx0, y + pad)
      ig.InvisibleButton(ctx, 'perf_midilist', th, th)
      draw_midi_conn_icon(pdl, lx0, y + pad, th, S.midi_list == true, ig.IsItemHovered(ctx))
      if ig.IsItemClicked(ctx, 0) then
        S.midi_list = not S.midi_list
        if S.midi_list then raise_window('perf_midi_list') end
      end
      if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'The list of every MIDI assignment') end
    end
    local tbw = (can and (w - 2 * pad - nbtn * (th + bgap)) or (w - 2 * pad)) - leftw
    local tx0 = x + pad + leftw
    ig.DrawList_AddRect(pdl, tx0, y + pad, tx0 + tbw, y + pad + th, border, ROUNDING, 0, 1)
    local pushed = push_bold(name_font, fs)
    local title = 'Performance'
    local tw, lh = ig.CalcTextSize(ctx, title), ig.GetTextLineHeight(ctx)
    ig.DrawList_AddText(pdl, tx0 + (tbw - tw) / 2, y + pad + (th - lh) / 2, ink, title)
    if pushed then ig.PopFont(ctx) end

    -- the pencil button beside the title box: design mode (Edit mode only; hidden in Show mode)
    if can then
      local ps = th
      -- in design mode, the others to its left: options (later), the magnet, the grid
      local bx0, by0 = tx0 + tbw + bgap, y + pad
      local px, py = bx0, by0
      if S.design then
      ig.SetCursorScreenPos(ctx, bx0, by0)
      ig.InvisibleButton(ctx, 'perf_cog', ps, ps)
      draw_cog_icon(pdl, bx0, by0, ps, ig.IsItemHovered(ctx))
      if ig.IsItemClicked(ctx, 0) then ig.OpenPopup(ctx, 'perf_opts_menu') end
      if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Options') end
      if ig.BeginPopup(ctx, 'perf_opts_menu') then
        ig.TextDisabled(ctx, 'No options here yet.')
        ig.EndPopup(ctx)
      end
      local mx0 = bx0 + ps + bgap
      ig.SetCursorScreenPos(ctx, mx0, by0)
      ig.InvisibleButton(ctx, 'perf_magnet', ps, ps)
      draw_magnet_icon(pdl, mx0, by0, ps, S.perf_magnet, S.perf_hide, ig.IsItemHovered(ctx))
      if ig.IsItemClicked(ctx, 0) then S.perf_magnet = not S.perf_magnet; save_setting('perfmagnet', S.perf_magnet and '1' or '0') end
      if ig.IsItemHovered(ctx) then
        local what = S.perf_hide and 'Controls stick to the sides of the other controls and line up with them'
                                  or 'Controls stick to the grid'
        ig.SetTooltip(ctx, (S.perf_magnet and 'Magnet on: ' or 'Magnet off: controls are placed freely. On: ') .. what:sub(1, 1):lower() .. what:sub(2))
      end
      hint_hovered(S.perf_magnet and 'The magnet is on: click to place controls freely' or 'The magnet is off: click to make controls stick')
      local gx0 = mx0 + ps + bgap
      ig.SetCursorScreenPos(ctx, gx0, by0)
      ig.InvisibleButton(ctx, 'perf_gridbtn', ps, ps)
      draw_grid_icon(pdl, gx0, by0, ps, ig.IsItemHovered(ctx))
      if ig.IsItemClicked(ctx, 0) then ig.OpenPopup(ctx, 'perf_grid_menu') end
      if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Grid') end
      if ig.BeginPopup(ctx, 'perf_grid_menu') then
        for _, o in ipairs({ { 'large', 'Large (one cell)' }, { 'medium', 'Medium (half a cell)' }, { 'small', 'Small (a quarter of a cell)' } }) do
          if ig.MenuItem(ctx, o[2], nil, (S.perf_grid == o[1]), true) then S.perf_grid = o[1]; save_setting('perfgrid', o[1]) end
        end
        ig.Separator(ctx)
        if ig.MenuItem(ctx, 'Hide the grid (the magnet sticks to the other controls)', nil, S.perf_hide == true, true) then
          S.perf_hide = not S.perf_hide
          save_setting('perfhide', S.perf_hide and '1' or '0')
        end
        ig.EndPopup(ctx)
      end
      px = gx0 + ps + bgap
      end      -- (design mode)
      ig.SetCursorScreenPos(ctx, px, py)
      ig.InvisibleButton(ctx, 'perf_pencil', ps, ps)
      draw_pencil(pdl, px, py, ps, S.design, true, ig.IsItemHovered(ctx))
      if ig.IsItemClicked(ctx, 0) then perf_set_design(not S.design) end
      hint_hovered(S.design and 'Leave design mode' or 'Design mode: place and edit the controls of the panel')
      if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, S.design and 'Leave design mode' or 'Design mode') end
    end

    -- the grid area: square cells, starting under the title box
    local cs = CFG.perf_cell
    local gx, gy = x + pad, y + pad + th + pad
    local tab_h = th                                     -- the row of tabs along the bottom of the panel
    local gw, gh = w - 2 * pad, h - (gy - y) - pad - tab_h - pad
    local cols, rows = math.floor(gw / cs), math.floor(gh / cs)
    if cols >= 1 and rows >= 1 then
      PERF_GRID = { x = gx, y = gy, w = cols * cs, h = rows * cs, cs = cs, cols = cols, rows = rows }
      PERF_GUIDES = {}

      -- the area under everything: right-click for the panel menu; in design mode the mouse also selects and resizes
      ig.SetCursorScreenPos(ctx, gx, gy)
      if ig.SetNextItemAllowOverlap then ig.SetNextItemAllowOverlap(ctx) end     -- (the controls above it get the mouse)
      ig.InvisibleButton(ctx, 'perf_bg', gw, gh)
      local over = ig.IsItemHovered(ctx)
      local g = PERF_GRID
      -- design mode: holding Alt / Option plays the controls (they turn and glow as in Show mode) instead of selecting
      -- and moving them
      local alt = S.design and mod_down('alt')
      if alt then PERF_RS, PERF_MV = nil, nil end
      if S.design and not alt then
        local mx, my = ig.GetMousePos(ctx)
        local selection = perf_selection()
        local modk = has_mod('shift') or has_mod('ctrl')           -- Cmd / Shift: add to the selection, or take out of it
        -- the handle of any selected control under the pointer
        local function handle_under()
          for _, c in ipairs(selection) do
            if perf_visible(c, g) then
              local hh = perf_handle_at(c, g, mx, my)
              if hh then return c, hh end
            end
          end
        end
        if PERF_RS then                                           -- a handle is held: that control follows the pointer
          ig.SetMouseCursor(ctx, perf_handle_cursor(PERF_RS.h))
          local rc = perf_find(PERF_RS.id)
          if rc and ig.IsMouseDown(ctx, 0) then
            perf_resize(rc, PERF_RS.h, g, mx, my)
          else
            PERF_RS = nil
            if rc then
              perf_update_owner(rc)
              if rc.type == 'frame' then perf_revalidate(rc) end
            end
            perf_save('Resize a control')
          end
        elseif PERF_MV then                                       -- the selection is being dragged: it moves on the grid
          if ig.IsMouseDown(ctx, 0) then
            if PERF_MV.moving or math.abs(mx - PERF_MV.mx) + math.abs(my - PERF_MV.my) > 3 then
              PERF_MV.moving = true
              ig.SetMouseCursor(ctx, ig.MouseCursor_ResizeAll())
              perf_move(PERF_MV, g, mx, my)
            end
          else
            if PERF_MV.moving then
              for _, c in ipairs(selection) do                    -- (what moved along inside a selected frame keeps its owner)
                local inside = false
                for _, f in ipairs(selection) do if f.type == 'frame' and perf_owned_by(c, f.id) then inside = true end end
                if not inside then perf_update_owner(c) end
              end
              perf_save('Move a control')
            elseif PERF_MV.reduce and perf_find(PERF_MV.id) then   -- a click on one of several: it alone is selected
              PERF_SEL, PERF_MULTI = PERF_MV.id, { [PERF_MV.id] = true }
            end
            PERF_MV = nil
          end
        elseif PERF_BOX then                                      -- a selection box is being drawn
          local b = PERF_BOX
          if ig.IsMouseDown(ctx, 0) then
            if b.on or math.abs(mx - b.x) + math.abs(my - b.y) > 3 then
              b.on = true
              b.touch = perf_box_touch(g, b.x, b.y, mx, my)
            end
          else                                                    -- let go: what it touches is selected
            if b.on then
              local set = b.add and PERF_MULTI or {}
              local last = b.add and PERF_SEL or nil
              for _, id in ipairs(b.touch or {}) do set[id] = true; last = id end
              PERF_MULTI, PERF_SEL = set, last
            end
            PERF_BOX = nil
          end
        elseif over and ig.IsMouseDoubleClicked(ctx, 0) and perf_find(perf_hit(g, mx, my)) then
          PERF_SEL = perf_hit(g, mx, my)                           -- double-click a control: its inspector
          PERF_MULTI = { [PERF_SEL] = true }
          PERF_MV = nil
          perf_open_cinsp()
        elseif over and ig.IsMouseClicked(ctx, 0) then
          local hc, hh = handle_under()
          if hh then
            PERF_RS = { h = hh, id = hc.id }
          else
            local hit = perf_hit(g, mx, my)
            local start, reduce = false, false
            if modk then
              if hit and PERF_SELSET[hit] then                    -- picked again: out of the selection
                PERF_MULTI[hit] = nil
                if PERF_SEL == hit then
                  PERF_SEL = nil
                  for _, c in ipairs(selection) do if c.id ~= hit then PERF_SEL = c.id end end
                end
              elseif hit then
                PERF_MULTI[hit] = true; PERF_SEL = hit; start = true
              else
                PERF_BOX = { x = mx, y = my, add = true }
              end
            elseif hit then
              if PERF_SELSET[hit] and #selection > 1 then         -- one of several: dragging moves them all
                PERF_SEL, start, reduce = hit, true, true
              else
                PERF_SEL, PERF_MULTI, start = hit, { [hit] = true }, true
              end
            else
              PERF_SEL, PERF_MULTI = nil, {}                      -- (nothing there: unselected; dragging draws a selection box)
              PERF_BOX = { x = mx, y = my, add = false }
            end
            if start then                                         -- dragging moves the selection
              local now = perf_selection()
              PERF_MV = { id = PERF_SEL, mx = mx, my = my, reduce = reduce, mem = perf_move_set(now),
                          fx = (mx - g.x) / g.cs, fy = (my - g.y) / g.cs }
            end
          end
        elseif over and ig.IsMouseClicked(ctx, 1) then
          local id = perf_hit(g, mx, my)
          if id then
            if not PERF_SELSET[id] then PERF_SEL, PERF_MULTI = id, { [id] = true } end
            PERF_MENU_ID = id
            ig.OpenPopup(ctx, 'perf_ctl_menu')
          else ig.OpenPopup(ctx, 'perf_menu') end
        end
        if over and not PERF_RS and not PERF_MV then
          local id = perf_hit(g, mx, my)
          local c = perf_find(id)
          local _, hh = handle_under()
          if hh then
            ig.SetMouseCursor(ctx, perf_handle_cursor(hh))
          elseif c then
            ig.SetMouseCursor(ctx, ig.MouseCursor_ResizeAll())      -- it can be dragged
          end
          hint_hovered(c and ('%s %s  \194\183  click: select  \194\183  %s+click: add to / take out of the selection  \194\183  drag: move  \194\183  double-click: its inspector  \194\183  right-click: more  \194\183  hold %s: play it'):format(c.params.label, c.id, mod_label('ctrl') .. ' or Shift', mod_label('alt'))
                         or 'Click empty space: nothing selected  \194\183  drag: select the controls inside the box  \194\183  right-click: the panel menu')
        end
        -- Del / Backspace: delete the selected controls (not while typing somewhere)
        if #selection > 0 and not PERF_MV and not PERF_RS and not PERF_BOX and not ig.IsAnyItemActive(ctx)
           and ig.IsWindowFocused(ctx, ig.FocusedFlags_RootAndChildWindows())
           and (ig.IsKeyPressed(ctx, ig.Key_Delete()) or ig.IsKeyPressed(ctx, ig.Key_Backspace())) then
          perf_delete_selection(selection)
        end
        -- the arrow keys move the selection: a pixel, or one division when the grid is shown; Shift: ten times that
        if #selection > 0 and not PERF_MV and not PERF_RS and not PERF_BOX and not ig.IsAnyItemActive(ctx)
           and ig.IsWindowFocused(ctx, ig.FocusedFlags_RootAndChildWindows()) then
          local kx = (ig.IsKeyPressed(ctx, ig.Key_RightArrow()) and 1 or 0) - (ig.IsKeyPressed(ctx, ig.Key_LeftArrow()) and 1 or 0)
          local ky = (ig.IsKeyPressed(ctx, ig.Key_DownArrow()) and 1 or 0) - (ig.IsKeyPressed(ctx, ig.Key_UpArrow()) and 1 or 0)
          if kx ~= 0 or ky ~= 0 then
            local st = S.perf_hide and (1 / g.cs) or (PERF_STEPS[S.perf_grid] or 1)
            if has_mod('shift') then st = st * 10 end
            perf_nudge(selection, g, kx * st, ky * st)
          end
        end
      else
        if S.midi_learn and not S.design then                  -- MIDI learn out of design mode: a click only selects
          local mx, my = ig.GetMousePos(ctx)
          perf_selection()
          if over and ig.IsMouseClicked(ctx, 0) then
            local hit = perf_hit(g, mx, my)
            if hit and has_mod('ctrl') or hit and has_mod('shift') then
              if PERF_SELSET[hit] then PERF_MULTI[hit] = nil else PERF_MULTI[hit] = true; PERF_SEL = hit end
              if PERF_SEL and not PERF_MULTI[PERF_SEL] then PERF_SEL = next(PERF_MULTI) end
            elseif hit then PERF_SEL, PERF_MULTI = hit, { [hit] = true }
            else PERF_SEL, PERF_MULTI = nil, {} end
          end
          hint_hovered('MIDI learn: click a control to select it, then send a CC or a note  \194\183  ' .. mod_label('ctrl') .. ' or Shift: several controls')
        end
        -- (Alt / Option held in design mode: the controls take the mouse, so the click is looked for on the area itself)
        local rclick = ig.IsItemClicked(ctx, 1)
        if alt and not rclick and ig.IsWindowHovered(ctx) and ig.IsMouseClicked(ctx, 1) then
          local mx, my = ig.GetMousePos(ctx)
          rclick = mx >= gx and mx <= gx + gw and my >= gy and my <= gy + gh
        end
        if rclick then
          local id
          if alt then
            local mx, my = ig.GetMousePos(ctx)
            id = perf_hit(g, mx, my)
          end
          if id then
            if not PERF_SELSET[id] then PERF_SEL, PERF_MULTI = id, { [id] = true } end
            PERF_MENU_ID = id
            ig.OpenPopup(ctx, 'perf_ctl_menu')
          else ig.OpenPopup(ctx, 'perf_menu') end
        end
        hint_hovered('Right-click: the panel menu')
      end

      if S.design then                                  -- the grid: a dot at every corner of a cell
        if not S.perf_hide then
          local dot = (ink & 0xFFFFFF00) | 0x60
          local fine = (ink & 0xFFFFFF00) | 0x38
          local st = PERF_STEPS[S.perf_grid] or 1
          local n = math.floor(1 / st + 0.5)
          for i = 0, cols * n do
            for j = 0, rows * n do
              local big = i % n == 0 and j % n == 0
              ig.DrawList_AddCircleFilled(pdl, gx + i * st * cs, gy + j * st * cs, big and 1.5 or 1, big and dot or fine, 0)
            end
          end
        end
      end

      -- the controls placed (placeholders): frames first, so what sits inside them is drawn over; then the rest;
      -- then the lines
      local order = {}
      for _, c in ipairs(PERF_CTLS) do if c.type == 'frame' then order[#order + 1] = c end end
      table.sort(order, function(a, b) return a.cw * a.ch > b.cw * b.ch end)       -- (a frame inside another is drawn over it)
      for _, c in ipairs(PERF_CTLS) do if c.type ~= 'frame' and c.type ~= 'line' then order[#order + 1] = c end end
      for _, c in ipairs(PERF_CTLS) do if c.type == 'line' then order[#order + 1] = c end end
      -- Controls that overlap: only the one on top (the last placed) takes the mouse. It is looked for when no button is down, so a
      -- drag keeps the control it started on; the others under the pointer are drawn without taking the mouse
      if not S.design and not ig.IsMouseDown(ctx, 0) and not ig.IsMouseDown(ctx, 1) then
        PERF_TOP = nil
        if ig.IsWindowHovered(ctx) then
          local mx, my = ig.GetMousePos(ctx)
          for i = #PERF_CTLS, 1, -1 do
            local c = PERF_CTLS[i]
            if PERF_TOUCH[c.type] and perf_visible(c, g) then
              local x1, y1, x2, y2 = perf_bounds(c, g)
              if mx >= x1 and mx <= x2 and my >= y1 and my <= y2 then PERF_TOP = c.id; break end
            end
          end
        end
      end
      local top_x, top_y = ig.GetMousePos(ctx)
      local lit = (ink & 0xFFFFFF00) | 0x90
      for _, c in ipairs(order) do
        if perf_visible(c, g) then
          local selected = S.design and PERF_SELSET[c.id] == true
          local col = selected and T.glow or lit
          if c.type == 'line' then
            perf_line(c, pdl, g, ink, selected)
          elseif c.type == 'frame' then
            perf_frame(c, pdl, g, ink, selected)
          else
            local cx, cy = gx + c.col * cs, gy + c.row * cs
            local cw, chh = c.cw * cs, c.ch * cs
            local draw = PERF_DRAW[c.type]
            if not draw then
              ig.DrawList_AddRectFilled(pdl, cx + 2, cy + 2, cx + cw - 2, cy + chh - 2, (ink & 0xFFFFFF00) | 0x18, 4)
              ig.DrawList_AddRect(pdl, cx + 2, cy + 2, cx + cw - 2, cy + chh - 2, col, 4, 0, selected and 2 or 1)
            end
            local covered = false                                   -- (under the pointer, but another control is on top of it)
            if PERF_TOP and PERF_TOP ~= c.id and not S.design and PERF_TOUCH[c.type] then
              covered = top_x >= cx and top_x <= cx + cw and top_y >= cy and top_y <= cy + chh
            end
            if draw then
              draw(c, pdl, cx + 2, cy + 2, cw - 4, chh - 4, ink, (S.design and not alt) or S.midi_learn or covered, T.glow, selected)
            else
              local ts = math.min(cw, chh, cs * 1.2) - 8
              ctl_thumb(pdl, c.type, cx + (cw - ts) / 2, cy + (chh - ts) / 2, ts, ink)
              ig.DrawList_AddText(pdl, cx + 6, cy + 4, (ink & 0xFFFFFF00) | 0xB0, fit_text(c.params.label .. '  ' .. c.id, cw - 12))
            end
          end
        end
      end
      -- the handles of the selected control, over everything
      if S.design and PERF_BOX and PERF_BOX.on then            -- the selection box, over everything; what it touches glows
        local mx, my = ig.GetMousePos(ctx)
        for _, id in ipairs(PERF_BOX.touch or {}) do
          local c = perf_find(id)
          if c then
            local x1, y1, x2, y2
            if c.type == 'line' then
              x1, y1, x2, y2 = g.x + math.min(c.col, c.x2) * g.cs, g.y + math.min(c.row, c.y2) * g.cs,
                               g.x + math.max(c.col, c.x2) * g.cs, g.y + math.max(c.row, c.y2) * g.cs
            else x1, y1, x2, y2 = perf_bounds(c, g) end
            ig.DrawList_AddRectFilled(pdl, x1, y1, x2, y2, (T.glow & 0xFFFFFF00) | 0x28, 4)
            ig.DrawList_AddRect(pdl, x1, y1, x2, y2, T.glow, 4, 0, 2)
          end
        end
        ig.DrawList_AddRectFilled(pdl, PERF_BOX.x, PERF_BOX.y, mx, my, (T.glow & 0xFFFFFF00) | 0x14)
        ig.DrawList_AddRect(pdl, PERF_BOX.x, PERF_BOX.y, mx, my, (T.glow & 0xFFFFFF00) | 0xA0, 0, 0, 1)
      end
      if S.design then
        for _, sel in ipairs(perf_selection()) do
          if perf_visible(sel, g) then
            for _, h in ipairs(perf_handles(sel, g)) do
              ig.DrawList_AddRectFilled(pdl, h[2] - HANDLE_R, h[3] - HANDLE_R, h[2] + HANDLE_R, h[3] + HANDLE_R, WHITE, 2)
              ig.DrawList_AddRect(pdl, h[2] - HANDLE_R, h[3] - HANDLE_R, h[2] + HANDLE_R, h[3] + HANDLE_R, T.glow, 2, 0, 1.5)
            end
          end
        end
      end
      if S.midi_learn then perf_midi_overlay(pdl, g) end
      if ig.BeginPopup(ctx, 'perf_ctl_menu') then
        local c = perf_find(PERF_MENU_ID)
        if c and ig.MenuItem(ctx, 'Control inspector...') then perf_open_cinsp() end
        local group = (c and PERF_SELSET[c.id]) and perf_selection() or { c }
        if c then
          ig.Separator(ctx)
          if ig.MenuItem(ctx, 'Cut') then perf_cut(group); c = nil end
          if c and ig.MenuItem(ctx, 'Copy') then perf_copy(group) end
          if ig.MenuItem(ctx, 'Paste', nil, false, PERF_CLIP ~= nil) then perf_paste() end
        end
        if c and ig.BeginMenu(ctx, 'Arrange') then
          local nf = 0
          for _, m in ipairs(group) do if m.type ~= 'frame' then nf = nf + 1 end end
          local ok = nf > 0                                      -- (frames stack by their size)
          if ig.MenuItem(ctx, 'Bring to Front', nil, false, ok) then perf_arrange(group, 'front') end
          if ig.MenuItem(ctx, 'Bring Forward', nil, false, ok) then perf_arrange(group, 'forward') end
          if ig.MenuItem(ctx, 'Send Backward', nil, false, ok) then perf_arrange(group, 'backward') end
          if ig.MenuItem(ctx, 'Send to Back', nil, false, ok) then perf_arrange(group, 'back') end
          ig.EndMenu(ctx)
        end
        if c and c.type == 'xy' and (c.params.pad == 'pairs' or c.params.pad == 'corners') then
          ig.Separator(ctx)
          local any = false
          for _, a in ipairs(PERF_XY_SLOTS) do
            local p = perf_axis(c, a).params
            local t = p.tr and perf_track(p.tr)
            if t and fx_guid_map(t)[p.fx] ~= nil then any = true end
          end
          if ig.MenuItem(ctx, 'Make the current values the defaults', nil, false, any) then
            for _, a in ipairs(PERF_XY_SLOTS) do perf_xy_set_default(c, a) end
          end
          if c.params.pad == 'pairs' then
            ig.Separator(ctx)
            for _, a in ipairs({ 'x', 'y' }) do
              local p = perf_axis(c, a).params
              local on = p.tr and perf_track(p.tr) and p.row and p.row.def ~= nil
              if ig.MenuItem(ctx, ('Center the %s1 default on the pad'):format(a:upper()), nil, p.cen == true, on and true or false) then
                perf_xy_toggle_center(c, a)
              end
            end
          end
          ig.Separator(ctx)
        elseif c and c.type == 'xy' then
          ig.Separator(ctx)
          local function linked(ax) local p = perf_axis(c, ax).params; local t = p.tr and perf_track(p.tr); return t and fx_guid_map(t)[p.fx] ~= nil end
          local lx, ly = linked('x'), linked('y')
          if ig.MenuItem(ctx, 'Make the current X value its default', nil, false, lx) then perf_xy_set_default(c, 'x') end
          if ig.MenuItem(ctx, 'Make the current Y value its default', nil, false, ly) then perf_xy_set_default(c, 'y') end
          if ig.MenuItem(ctx, 'Make both current values the defaults', nil, false, lx and ly) then
            perf_xy_set_default(c, 'x'); perf_xy_set_default(c, 'y')
          end
          ig.Separator(ctx)
          for _, ax in ipairs({ 'x', 'y' }) do
            local p = perf_axis(c, ax).params
            local on = p.tr and perf_track(p.tr) and p.row and p.row.def ~= nil
            if ig.MenuItem(ctx, ('Center the %s default on the pad'):format(ax:upper()), nil, p.cen == true, on and true or false) then
              perf_xy_toggle_center(c, ax)
            end
          end
          ig.Separator(ctx)
        end
        local nsel = 0
        for _ in pairs(PERF_SELSET) do nsel = nsel + 1 end
        if c and nsel > 1 and PERF_SELSET[c.id] and ig.MenuItem(ctx, ('Remove the %d selected controls'):format(nsel)) then
          perf_delete_selection(perf_selection())
        elseif c and not (nsel > 1 and PERF_SELSET[c.id]) and ig.MenuItem(ctx, 'Remove ' .. c.id) then
          perf_delete_one(c)
        end
        ig.EndPopup(ctx)
      end

      -- a control dragged in from the library: its silhouette sticks to the grid; letting go places it
      if PERF_DRAG then
        local mx, my = ig.GetMousePos(ctx)
        local col, row = perf_snap(PERF_DRAG, mx, my)
        if col then
          local def = CTL_TYPES[PERF_DRAG]
          local sx, sy = gx + col * cs, gy + row * cs
          if PERF_DRAG == 'line' then
            ig.DrawList_AddLine(pdl, sx, sy, sx + def.cw * cs, sy, 0xFFFFFFFF, 3)
            ig.DrawList_AddCircleFilled(pdl, sx, sy, 3.5, 0xFFFFFFFF, 0)
            ig.DrawList_AddCircleFilled(pdl, sx + def.cw * cs, sy, 3.5, 0xFFFFFFFF, 0)
          else
            ig.DrawList_AddRectFilled(pdl, sx + 2, sy + 2, sx + def.cw * cs - 2, sy + def.ch * cs - 2, 0xFFFFFF40, 4)
            ig.DrawList_AddRect(pdl, sx + 2, sy + 2, sx + def.cw * cs - 2, sy + def.ch * cs - 2, 0xFFFFFFFF, 4, 0, 2)
          end
          if ig.IsMouseReleased(ctx, 0) then perf_add_control(PERF_DRAG, col, row) end
        end
        if ig.IsMouseReleased(ctx, 0) then PERF_DRAG = nil end
      end

      -- what is sticking shows what it sticks to: a dotted line along the shared side, and the other control outlined
      if S.design and #PERF_GUIDES > 0 and (PERF_MV or PERF_RS or PERF_DRAG) then
        local gc = T.chk_dot
        for _, gd in ipairs(PERF_GUIDES) do
          local a, b = gd.me, gd.to
          ig.DrawList_AddRect(pdl, gx + b[1] * cs, gy + b[2] * cs, gx + b[3] * cs, gy + b[4] * cs, (gc & 0xFFFFFF00) | 0x90, 3, 0, 1)
          local p0, p1, fixed
          if gd.axis == 'x' then p0, p1, fixed = math.min(a[2], b[2]), math.max(a[4], b[4]), gx + gd.v * cs
          else p0, p1, fixed = math.min(a[1], b[1]), math.max(a[3], b[3]), gy + gd.v * cs end
          local base = gd.axis == 'x' and gy or gx
          local q = math.floor(base + p0 * cs) - 6
          local q1 = base + p1 * cs + 6
          fixed = math.floor(fixed)
          while q <= q1 do
            if gd.axis == 'x' then ig.DrawList_AddRectFilled(pdl, fixed, q, fixed + 1, q + 2, gc)
            else ig.DrawList_AddRectFilled(pdl, q, fixed, q + 2, fixed + 1, gc) end
            q = q + 4
          end
        end
      end
    end

    -- the tabs: rounded boxes like the title box; the current page is lit; drag one to reorder (its outline follows
    -- the pointer, a bar shows where it will go); the + (new pages) is for later
    do
      local ty = y + h - pad - tab_h
      local pushed = push_bold(name_font, fs * 0.9)
      local tlh = ig.GetTextLineHeight(ctx)
      local tabs, tx = {}, x + pad
      for i, pg in ipairs(PERF_PAGES) do
        local tw = math.max(80, ig.CalcTextSize(ctx, pg.name) + 28)
        tabs[i] = { x = tx, w = tw }
        tx = tx + tw + pad
      end
      local mx = ig.GetMousePos(ctx)
      local dragged = PERF_TD and PERF_TD.moving and PERF_TD.from
      for i, pg in ipairs(PERF_PAGES) do
        local t = tabs[i]
        ig.SetCursorScreenPos(ctx, t.x, ty)
        ig.InvisibleButton(ctx, 'perf_tab' .. i, t.w, tab_h)
        local on, hov = pg.id == PERF_PAGE_ID, ig.IsItemHovered(ctx)
        if ig.IsItemClicked(ctx, 0) then
          if pg.id ~= PERF_PAGE_ID then PERF_PAGE_ID, PERF_SEL, PERF_RS, PERF_MV = pg.id, nil, nil, nil end
          PERF_TD = { from = i, sx = mx, moving = false }
        end
        if hov and ig.IsMouseDoubleClicked(ctx, 0) and not is_locked() then      -- double-click: rename (Edit mode)
          PERF_TE, PERF_TD = { i = i, text = pg.name, fresh = true }, nil
        end
        local a = (dragged == i) and 0.35 or 1          -- the tab being dragged is left dim where it was
        if on or hov then
          ig.DrawList_AddRectFilled(pdl, t.x, ty, t.x + t.w, ty + tab_h, (ink & 0xFFFFFF00) | math.floor((on and 0x30 or 0x18) * a), ROUNDING)
        end
        ig.DrawList_AddRect(pdl, t.x, ty, t.x + t.w, ty + tab_h, on and ((border & 0xFFFFFF00) | math.floor(0xFF * a)) or ((ink & 0xFFFFFF00) | math.floor(0x70 * a)), ROUNDING, 0, on and 1.5 or 1)
        if PERF_TE and PERF_TE.i == i then
          ig.SetCursorScreenPos(ctx, t.x, ty)
          if PERF_TE.fresh then ig.SetKeyboardFocusHere(ctx); PERF_TE.fresh = false end
          ig.SetNextItemWidth(ctx, t.w)
          local rv, new = ig.InputText(ctx, '##tabname', PERF_TE.text, ig.InputTextFlags_AutoSelectAll())
          if rv then PERF_TE.text = new end
          local act = ig.IsItemActive(ctx)
          if act then PERF_TE.was = true end
          if ig.IsItemDeactivatedAfterEdit(ctx) then
            local nm = PERF_TE.text:gsub('[\r\n]', ' '):match('^%s*(.-)%s*$')
            if nm ~= '' then pg.name = nm; perf_save('Rename a page') end
          end
          if PERF_TE.was and not act then PERF_TE = nil end
        else
          ig.DrawList_AddText(pdl, t.x + (t.w - ig.CalcTextSize(ctx, pg.name)) / 2, ty + (tab_h - tlh) / 2,
                              (ink & 0xFFFFFF00) | math.floor((on and 0xFF or 0xA0) * a), pg.name)
        end
        hint_hovered(is_locked() and 'Click: show this page  \194\183  drag: change the order of the pages'
                     or 'Click: show this page  \194\183  drag: change the order  \194\183  double-click: rename')
      end
      -- the + (a new page): design mode only, at the very right of the panel
      if S.design then
        local ax = x + w - pad - tab_h
        ig.SetCursorScreenPos(ctx, ax, ty)
        ig.InvisibleButton(ctx, 'perf_tab_add', tab_h, tab_h)
        local hov = ig.IsItemHovered(ctx)
        if ig.IsItemClicked(ctx, 0) then
          PERF_NP = { text = 'Page ' .. (#PERF_PAGES + 1), fresh = true }      -- suggests the number it would have
          ig.OpenPopup(ctx, 'New page')
        end
        ig.DrawList_AddRect(pdl, ax, ty, ax + tab_h, ty + tab_h, (ink & 0xFFFFFF00) | (hov and 0xA0 or 0x50), ROUNDING, 0, hov and 1.5 or 1)
        local cx, cy = ax + tab_h / 2, ty + tab_h / 2
        ig.DrawList_AddLine(pdl, cx - 5, cy, cx + 5, cy, (ink & 0xFFFFFF00) | (hov and 0xD0 or 0x80), 2)
        ig.DrawList_AddLine(pdl, cx, cy - 5, cx, cy + 5, (ink & 0xFFFFFF00) | (hov and 0xD0 or 0x80), 2)
        if hov then ig.SetTooltip(ctx, 'New page') end
        hint_hovered('Add a page')

        -- the trash, left of the +: deletes the page shown (and its controls), after asking; not the last page
        local dx0 = ax - pad - tab_h
        local can_del = #PERF_PAGES > 1
        ig.SetCursorScreenPos(ctx, dx0, ty)
        ig.InvisibleButton(ctx, 'perf_tab_del', tab_h, tab_h)
        local dhov = ig.IsItemHovered(ctx)
        if ig.IsItemClicked(ctx, 0) and can_del then
          local pg = perf_page(PERF_PAGE_ID)
          if pg then
            local n = 0
            for _, c in ipairs(PERF_CTLS) do if c.page == pg.id then n = n + 1 end end
            local pid = pg.id
            request_confirm(('Delete the page "%s"%s?'):format(pg.name,
                              n > 0 and (' and the %d control%s on it'):format(n, n == 1 and '' or 's') or ''),
                            function() perf_delete_page(pid) end, 'Delete')
          end
        end
        local dcol = (ink & 0xFFFFFF00) | (not can_del and 0x30 or (dhov and 0xD0 or 0x80))
        ig.DrawList_AddRect(pdl, dx0, ty, dx0 + tab_h, ty + tab_h, (ink & 0xFFFFFF00) | ((dhov and can_del) and 0xA0 or 0x50), ROUNDING, 0, (dhov and can_del) and 1.5 or 1)
        draw_trash_icon(pdl, dx0, ty, tab_h, dcol)
        if dhov then ig.SetTooltip(ctx, can_del and 'Delete this page' or 'The last page can not be deleted') end
        hint_hovered(can_del and 'Delete the page shown, and the controls on it (asks first)' or 'The last page can not be deleted')
      end

      -- a tab being dragged
      if PERF_TD then
        local from = PERF_TD.from
        local f = tabs[from]
        if f and ig.IsMouseDown(ctx, 0) then
          if not PERF_TD.moving and math.abs(mx - PERF_TD.sx) > 4 then PERF_TD.moving = true end
          if PERF_TD.moving then
            ig.SetMouseCursor(ctx, ig.MouseCursor_ResizeAll())
            -- where it would go: after as many of the other tabs as are left of the pointer's tab center
            local gx0 = mx - (PERF_TD.sx - f.x)
            local to, others = 1, {}
            for i, t in ipairs(tabs) do if i ~= from then others[#others + 1] = t end end
            for _, t in ipairs(others) do if gx0 + f.w / 2 > t.x + t.w / 2 then to = to + 1 end end
            PERF_TD.to = to
            local bx = others[to] and (others[to].x - pad / 2) or (others[#others].x + others[#others].w + pad / 2)
            ig.DrawList_AddLine(pdl, bx, ty - 3, bx, ty + tab_h + 3, border, 3)
            ig.DrawList_AddRectFilled(pdl, gx0, ty, gx0 + f.w, ty + tab_h, (ink & 0xFFFFFF00) | 0x30, ROUNDING)
            ig.DrawList_AddRect(pdl, gx0, ty, gx0 + f.w, ty + tab_h, border, ROUNDING, 0, 2)
            local nm = PERF_PAGES[from].name
            ig.DrawList_AddText(pdl, gx0 + (f.w - ig.CalcTextSize(ctx, nm)) / 2, ty + (tab_h - tlh) / 2, ink, nm)
          end
        else
          if PERF_TD.moving and PERF_TD.to and PERF_TD.to ~= from then
            local pg = table.remove(PERF_PAGES, from)
            table.insert(PERF_PAGES, PERF_TD.to, pg)
            perf_save('Reorder the pages')
          end
          PERF_TD = nil
        end
      end
      if pushed then ig.PopFont(ctx) end
    end

    -- naming a new page
    if PERF_NP and ig.BeginPopupModal(ctx, 'New page', nil, ig.WindowFlags_AlwaysAutoResize()) then
      ig.Text(ctx, 'Name of the new page:')
      if PERF_NP.fresh then ig.SetKeyboardFocusHere(ctx); PERF_NP.fresh = false end
      ig.SetNextItemWidth(ctx, 240)
      local rv, new = ig.InputText(ctx, '##newpage', PERF_NP.text, ig.InputTextFlags_AutoSelectAll())
      if rv then PERF_NP.text = new end
      local ok = ig.IsKeyPressed(ctx, ig.Key_Enter()) or ig.IsKeyPressed(ctx, ig.Key_KeypadEnter())
      if ig.Button(ctx, 'Add', 80, 0) then ok = true end
      ig.SameLine(ctx)
      local cancel = ig.Button(ctx, 'Cancel', 80, 0) or ig.IsKeyPressed(ctx, ig.Key_Escape())
      if ok then
        local nm = PERF_NP.text:gsub('[\r\n]', ' '):match('^%s*(.-)%s*$')
        if nm == '' then nm = 'Page ' .. (#PERF_PAGES + 1) end
        local n = 0
        for _, pg in ipairs(PERF_PAGES) do n = math.max(n, tonumber(pg.id:match('%d+')) or 0) end
        local pg = { id = 'p' .. (n + 1), name = nm }
        PERF_PAGES[#PERF_PAGES + 1] = pg
        PERF_PAGE_ID, PERF_SEL, PERF_RS, PERF_MV = pg.id, nil, nil, nil
        perf_save('Add a page')
      end
      if ok or cancel then PERF_NP = nil; ig.CloseCurrentPopup(ctx) end
      ig.EndPopup(ctx)
    end

    if ig.BeginPopup(ctx, 'perf_menu') then
      if ig.MenuItem(ctx, 'Design mode', nil, S.design == true, not is_locked()) then perf_set_design(not S.design) end
      if S.design and ig.MenuItem(ctx, 'Paste', nil, false, PERF_CLIP ~= nil) then perf_paste() end
      ig.EndPopup(ctx)
    end
    ig.EndChild(ctx)
  end
  -- the drag has ended (the library stopped telling us) without the mouse being seen released here
  if PERF_DRAG and FRAME - PERF_DRAG_SEEN > 2 and not ig.IsMouseDown(ctx, 0) then PERF_DRAG = nil end
end

---------------------------------------------------------------- the controls library (a window)

function draw_perf_lib()
  perf_undo_commit()                          -- the undo point of what was done last frame
  perf_load_if_needed()                        -- the open project's controls and panel look (Settings shows them too)
  -- design mode is for Edit mode, in the Performance view only
  if S.design and (is_locked() or S.view ~= 'perf') then perf_set_design(false) end
  if not S.lib_open then return end
  local vis, open = begin_window('perf_lib', 'Controls library', 280, 440, true)
  if vis then
    local ink = perf_ink()
    local ts = math.max(36, math.floor(ig.GetTextLineHeight(ctx) * 2.4))      -- the thumbnails
    ig.TextDisabled(ctx, 'Drag a control onto the panel')
    for _, g in ipairs(CTL_LIB) do
      if section_header(g.group, true, true) then
        for _, it in ipairs(g.items) do
          local x, y = ig.GetCursorScreenPos(ctx)
          local rw = ig.GetContentRegionAvail(ctx)
          local rh = ts + 8
          ig.InvisibleButton(ctx, 'lib_' .. it.type, rw, rh)
          local hov = ig.IsItemHovered(ctx)
          local dl = ig.GetWindowDrawList(ctx)
          ig.DrawList_AddRectFilled(dl, x, y, x + rw, y + rh, (ink & 0xFFFFFF00) | (hov and 0x28 or 0x10), 4)
          ctl_thumb(dl, it.type, x + 4, y + 4, ts, ink)
          ig.DrawList_AddText(dl, x + ts + 14, y + (rh - ig.GetTextLineHeight(ctx)) / 2 - 6, ink, it.name)
          ig.DrawList_AddText(dl, x + ts + 14, y + (rh - ig.GetTextLineHeight(ctx)) / 2 + 8,
                              (ink & 0xFFFFFF00) | 0x80, (it.type == 'line') and 'both ends on the grid' or ('%d x %d cells'):format(it.cw, it.ch))
          if ig.BeginDragDropSource(ctx, ig.DragDropFlags_SourceNoPreviewTooltip()) then
            ig.SetDragDropPayload(ctx, 'FOHCTL', it.type)
            PERF_DRAG, PERF_DRAG_SEEN = it.type, FRAME
            local mx, my = ig.GetMousePos(ctx)
            if not perf_snap(it.type, mx, my) then ig.SetTooltip(ctx, it.name) end   -- over the panel the silhouette shows
            ig.EndDragDropSource(ctx)
          end
        end
      end
    end
    section_close()
    ig.End(ctx)
  end
  if not open then perf_set_design(false) end
end
