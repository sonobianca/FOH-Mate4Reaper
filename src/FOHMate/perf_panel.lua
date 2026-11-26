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
    { type = 'encoder', name = 'Encoder',           cw = 2, ch = 2 },
    { type = 'hslider', name = 'Horizontal slider', cw = 4, ch = 1 },
    { type = 'vslider', name = 'Vertical slider',   cw = 1, ch = 4 },
    { type = 'button',  name = 'Button',            cw = 2, ch = 1 },
    { type = 'xy',      name = 'XY pad',            cw = 4, ch = 4 },
  } },
  { group = 'Passive controls', items = {
    { type = 'label', name = 'Label', cw = 3, ch = 1 },
    { type = 'frame', name = 'Frame', cw = 4, ch = 3 },
    { type = 'line',  name = 'Line',  cw = 4, ch = 1 },
  } },
  { group = 'Display controls', items = {
    { type = 'valuebox', name = 'Value box', cw = 2, ch = 1 },
    { type = 'meter',    name = 'Meter',     cw = 1, ch = 4 },
  } },
}

CTL_TYPES = {}
for _, g in ipairs(CTL_LIB) do for _, it in ipairs(g.items) do CTL_TYPES[it.type] = it end end

PERF_CTLS = {}      -- the controls placed on the panel (saved with the project)
PERF_SEQ  = 0       -- the last identifier given: every control gets its own, never reused
PERF_PROJ = nil     -- the project they were read from (and PERF_CNT: its state count then)
PERF_CNT, PERF_RAW = nil, nil
PERF_DRAG = nil     -- the kind being dragged from the library (nil: none)
PERF_DRAG_SEEN = -10
PERF_GRID = nil     -- the grid of the panel this frame: { x, y, w, h, cs, cols, rows }

-- a simple picture of a kind of control, in a square of side s at (x, y)
function ctl_thumb(dl, kind, x, y, s, ink)
  local dim = (ink & 0xFFFFFF00) | 0x70
  local m = s * 0.12
  local cx, cy = x + s / 2, y + s / 2
  if kind == 'encoder' then
    ig.DrawList_AddCircle(dl, cx, cy, s * 0.36, ink, 0, 2)
    ig.DrawList_AddLine(dl, cx, cy, cx + s * 0.18, cy - s * 0.24, ink, 2)
  elseif kind == 'hslider' then
    ig.DrawList_AddLine(dl, x + m, cy, x + s - m, cy, dim, 3)
    ig.DrawList_AddRectFilled(dl, cx - s * 0.08, cy - s * 0.2, cx + s * 0.08, cy + s * 0.2, ink, 2)
  elseif kind == 'vslider' then
    ig.DrawList_AddLine(dl, cx, y + m, cx, y + s - m, dim, 3)
    ig.DrawList_AddRectFilled(dl, cx - s * 0.2, cy - s * 0.08, cx + s * 0.2, cy + s * 0.08, ink, 2)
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

function perf_save_cfg()
  local str = perf_proj_cfg()
  reaper.SetProjExtState(0, EXT_SECTION, 'perf_cfg', str)
  PERF_RAW = nil                       -- (read the whole thing again next time: cheap, and always right)
  PERF_CFG_SAVED = str
end

function perf_save()
  local lines = {}
  for _, c in ipairs(PERF_CTLS) do
    lines[#lines + 1] = ('%s,%s,%d,%d,%d,%d'):format(c.id, c.type, c.col, c.row, c.cw, c.ch)
  end
  reaper.SetProjExtState(0, EXT_SECTION, 'perf_controls', table.concat(lines, '\n'))
  reaper.SetProjExtState(0, EXT_SECTION, 'perf_seq', tostring(PERF_SEQ))
  PERF_RAW = nil
end

-- read again when the project changes (a project tab, a new, closed or opened project, an undo): it is the
-- project's own saved text that counts, so the controls are always the open project's
function perf_load_if_needed()
  local proj = reaper.EnumProjects(-1)
  local cnt = reaper.GetProjectStateChangeCount(0)
  if proj == PERF_PROJ and cnt == PERF_CNT then return end
  PERF_PROJ, PERF_CNT = proj, cnt
  local _, str = reaper.GetProjExtState(0, EXT_SECTION, 'perf_controls')
  local _, seq = reaper.GetProjExtState(0, EXT_SECTION, 'perf_seq')
  local _, look = reaper.GetProjExtState(0, EXT_SECTION, 'perf_cfg')
  local raw = (str or '') .. '|' .. (seq or '') .. '|' .. (look or '')
  if raw == PERF_RAW then return end
  PERF_RAW = raw
  -- the panel's look: this project's, or the defaults when it has none yet
  local vals = {}
  for k, v in (look or ''):gmatch('([%w_]+)=([^;]*)') do vals[k] = tonumber(v) end
  for _, e in ipairs(SCHEMA) do
    if e.proj then CFG[e.key] = clamp(vals[e.key] or e.def, e.min or 0, e.max or 0xFFFFFF) end
  end
  PERF_CTLS = {}
  for line in (str or ''):gmatch('[^\n]+') do
    local id, kind, col, row, cw, ch = line:match('^([^,]+),([^,]+),(-?%d+),(-?%d+),(%d+),(%d+)$')
    if id and CTL_TYPES[kind] then
      PERF_CTLS[#PERF_CTLS + 1] = { id = id, type = kind, col = tonumber(col), row = tonumber(row),
                                    cw = tonumber(cw), ch = tonumber(ch), params = { label = CTL_TYPES[kind].name } }
    end
  end
  PERF_SEQ = tonumber(seq) or 0
  for _, c in ipairs(PERF_CTLS) do PERF_SEQ = math.max(PERF_SEQ, tonumber(c.id:match('%d+')) or 0) end
end

function perf_add_control(kind, col, row)
  local def = CTL_TYPES[kind]
  PERF_SEQ = PERF_SEQ + 1
  PERF_CTLS[#PERF_CTLS + 1] = { id = 'c' .. PERF_SEQ, type = kind, col = col, row = row, cw = def.cw, ch = def.ch,
                                params = { label = def.name } }
  perf_save()
end

---------------------------------------------------------------- design mode

function perf_set_design(on)
  on = on and S.view == 'perf' and not is_locked()
  if on and not S.design then raise_window('perf_lib') end
  S.design = on
  S.lib_open = on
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

-- the cell under a dragged control of w x h cells, kept inside the grid; nil when the pointer is outside
function perf_snap(kind, mx, my)
  local g = PERF_GRID
  local def = CTL_TYPES[kind]
  if not g or not def or def.cw > g.cols or def.ch > g.rows then return nil end
  if mx < g.x or my < g.y or mx > g.x + g.w or my > g.y + g.h then return nil end
  local col = math.floor((mx - g.x) / g.cs - def.cw / 2 + 0.5)
  local row = math.floor((my - g.y) / g.cs - def.ch / 2 + 0.5)
  return clamp(col, 0, g.cols - def.cw), clamp(row, 0, g.rows - def.ch)
end

---------------------------------------------------------------- the panel

-- The panel at the bottom of the window. It never scrolls (only the row of racks above it does); its content
-- may scroll later. A title box, then the grid area where the controls sit.
function draw_perf_panel(w, h, M)
  perf_load_if_needed()
  local x, y = ig.GetCursorScreenPos(ctx)
  local bg = ((S.daylight and CFG.perf_panel_col_day or CFG.perf_panel_col) << 8) | 0xFF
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
    local bgap = pad                                         -- the pencil button sits beside the title box, as tall as it
    local tbw = w - 2 * pad - th - bgap
    ig.DrawList_AddRect(pdl, x + pad, y + pad, x + pad + tbw, y + pad + th, border, ROUNDING, 0, 1)
    local pushed = push_bold(name_font, fs)
    local title = 'Performance'
    local tw, lh = ig.CalcTextSize(ctx, title), ig.GetTextLineHeight(ctx)
    ig.DrawList_AddText(pdl, x + pad + (tbw - tw) / 2, y + pad + (th - lh) / 2, ink, title)
    if pushed then ig.PopFont(ctx) end

    -- the pencil button beside the title box: design mode (Edit mode only)
    local can = not is_locked()
    local ps = th
    local px, py = x + pad + tbw + bgap, y + pad
    ig.SetCursorScreenPos(ctx, px, py)
    ig.InvisibleButton(ctx, 'perf_pencil', ps, ps)
    draw_pencil(pdl, px, py, ps, S.design, can, ig.IsItemHovered(ctx))
    if can and ig.IsItemClicked(ctx, 0) then perf_set_design(not S.design) end
    hint_hovered(can and (S.design and 'Leave design mode' or 'Design mode: place and edit the controls of the panel')
                     or 'Design mode is for Edit mode')
    if ig.IsItemHovered(ctx) then
      ig.SetTooltip(ctx, can and (S.design and 'Leave design mode' or 'Design mode') or 'Design mode: switch to Edit mode first')
    end

    -- the grid area: square cells, starting under the title box
    local cs = CFG.perf_cell
    local gx, gy = x + pad, y + pad + th + pad
    local gw, gh = w - 2 * pad, h - (gy - y) - pad
    local cols, rows = math.floor(gw / cs), math.floor(gh / cs)
    if cols >= 1 and rows >= 1 then
      PERF_GRID = { x = gx, y = gy, w = cols * cs, h = rows * cs, cs = cs, cols = cols, rows = rows }

      -- empty space: right-click for the menu
      ig.SetCursorScreenPos(ctx, gx, gy)
      ig.InvisibleButton(ctx, 'perf_bg', gw, gh)
      if ig.IsItemClicked(ctx, 1) then ig.OpenPopup(ctx, 'perf_menu') end
      hint_hovered('Right-click: the panel menu')

      if S.design then                                  -- the grid: a dot at every corner of a cell
        local dot = (ink & 0xFFFFFF00) | 0x60
        for i = 0, cols do
          for j = 0, rows do ig.DrawList_AddCircleFilled(pdl, gx + i * cs, gy + j * cs, 1.5, dot, 0) end
        end
      end

      -- the controls placed (placeholders: a frame, the thumbnail, the name and the identifier)
      for _, c in ipairs(PERF_CTLS) do
        if c.col + c.cw <= cols and c.row + c.ch <= rows then
          local cx, cy = gx + c.col * cs, gy + c.row * cs
          local cw, chh = c.cw * cs, c.ch * cs
          ig.DrawList_AddRectFilled(pdl, cx + 2, cy + 2, cx + cw - 2, cy + chh - 2, (ink & 0xFFFFFF00) | 0x18, 4)
          ig.DrawList_AddRect(pdl, cx + 2, cy + 2, cx + cw - 2, cy + chh - 2, (ink & 0xFFFFFF00) | 0x90, 4, 0, 1)
          local ts = math.min(cw, chh, cs * 1.2) - 8
          ctl_thumb(pdl, c.type, cx + (cw - ts) / 2, cy + (chh - ts) / 2, ts, ink)
          ig.DrawList_AddText(pdl, cx + 6, cy + 4, (ink & 0xFFFFFF00) | 0xB0, fit_text(c.params.label .. '  ' .. c.id, cw - 12))
          ig.SetCursorScreenPos(ctx, cx, cy)
          ig.InvisibleButton(ctx, 'ctl_' .. c.id, cw, chh)
          if S.design then
            if ig.IsItemClicked(ctx, 1) then ig.OpenPopup(ctx, 'perf_ctl_' .. c.id) end
            hint_hovered(('%s %s  \194\183  right-click: remove it'):format(c.params.label, c.id))
            if ig.BeginPopup(ctx, 'perf_ctl_' .. c.id) then
              if ig.MenuItem(ctx, 'Remove ' .. c.id) then
                local id = c.id
                later[#later + 1] = function()
                  for i, k in ipairs(PERF_CTLS) do if k.id == id then table.remove(PERF_CTLS, i); break end end
                  perf_save()
                end
              end
              ig.EndPopup(ctx)
            end
          end
        end
      end

      -- a control dragged in from the library: its silhouette sticks to the grid; letting go places it
      if PERF_DRAG then
        local mx, my = ig.GetMousePos(ctx)
        local col, row = perf_snap(PERF_DRAG, mx, my)
        if col then
          local def = CTL_TYPES[PERF_DRAG]
          local sx, sy = gx + col * cs, gy + row * cs
          ig.DrawList_AddRectFilled(pdl, sx + 2, sy + 2, sx + def.cw * cs - 2, sy + def.ch * cs - 2, 0xFFFFFF40, 4)
          ig.DrawList_AddRect(pdl, sx + 2, sy + 2, sx + def.cw * cs - 2, sy + def.ch * cs - 2, 0xFFFFFFFF, 4, 0, 2)
          if ig.IsMouseReleased(ctx, 0) then perf_add_control(PERF_DRAG, col, row) end
        end
        if ig.IsMouseReleased(ctx, 0) then PERF_DRAG = nil end
      end
    end

    if ig.BeginPopup(ctx, 'perf_menu') then
      if ig.MenuItem(ctx, 'Design mode', nil, S.design == true, not is_locked()) then perf_set_design(not S.design) end
      ig.EndPopup(ctx)
    end
    ig.EndChild(ctx)
  end
  -- the drag has ended (the library stopped telling us) without the mouse being seen released here
  if PERF_DRAG and FRAME - PERF_DRAG_SEEN > 2 and not ig.IsMouseDown(ctx, 0) then PERF_DRAG = nil end
end

---------------------------------------------------------------- the controls library (a window)

function draw_perf_lib()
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
      if section_header(g.group, true) then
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
                              (ink & 0xFFFFFF00) | 0x80, ('%d x %d cells'):format(it.cw, it.ch))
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
    ig.End(ctx)
  end
  if not open then perf_set_design(false) end
end
