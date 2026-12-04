-- FOHMate/perf_macro.lua: macros. A macro is a named variable controller kept with the project: one position
-- (0 to 100 %) that drives several parameters, each through its own lane. An encoder or a slider linked to a macro
-- turns that position. A lane holds regions along the travel (from, to, and the parameter's value at each end), so a
-- lane can run backwards or cover only a part of the travel.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT

PERF_MACROS = {}         -- { id, name, pos, lanes = { { tr, fx, idx, pname, on, hold, def, regions = { { a, b, v0, v1, cv } }, events = { { x, v, name } } } } }
-- a region is a box on the travel, as high as the lane: from a to b across. Its curve (cv: a curve text of curves.lua, nil =
-- straight) gives the value (0..1 of the parameter's range): for a straight or eased curve from v0 at the start to v1 at the end,
-- for custom points as the points say (their first and last are the start and the end values).
PMAC = { id = nil, win = false, P = { filter = '', sel = {}, order = {}, open = {}, win = false } }

-- a macro's color (0xRRGGBB; light blue until one is chosen), as ImGui's 0xRRGGBBAA
function perf_macro_rgb(m) return (m and m.color) or 0x6FB4FF end
function perf_macro_rgba(m) return (perf_macro_rgb(m) << 8) | 0xFF end

function perf_macro_find(id)
  if not id then return nil end
  for _, m in ipairs(PERF_MACROS) do if m.id == id then return m end end
end

---------------------------------------------------------------- saving and loading (the master track's data, like the panel)

local function mesc(t) return ((t or ''):gsub('[%%,;|:/\n\r]', function(ch) return ('%%%02X'):format(ch:byte()) end)) end

local function macros_encode()
  local lines = {}
  for _, m in ipairs(PERF_MACROS) do
    local lanes = {}
    for _, l in ipairs(m.lanes) do
      local regs = {}
      for _, r in ipairs(l.regions) do regs[#regs + 1] = ('%.6f:%.6f:%.6f:%.6f:2:%s'):format(r.a, r.b, r.v0, r.v1, mesc(r.cv or '')) end
      local evs = {}
      for _, e in ipairs(l.events or {}) do evs[#evs + 1] = ('%.6f:%.6f:%s'):format(e.x, e.v, mesc(e.name)) end
      lanes[#lanes + 1] = table.concat({ l.tr, l.fx, tostring(l.idx), mesc(l.pname), l.on and '1' or '0', '0',
                                         (l.hold == 'none' and 'n') or (l.hold == 'default' and 'd') or 'e', table.concat(regs, '/'), table.concat(evs, '/'), l.def and ('%.6f'):format(l.def) or '',
                                         ('%.6f'):format(l.lo or 0), ('%.6f'):format(l.hi or 1) }, ';')
    end
    lines[#lines + 1] = ('%s,%s,%.6f,%s,%s'):format(m.id, mesc(m.name), m.pos or 0, m.color and tostring(m.color) or '', table.concat(lanes, '|'))
  end
  return table.concat(lines, '\n')
end

local function macros_decode(str)
  local out = {}
  for line in (str or ''):gmatch('[^\n]+') do
    local id, name, pos, col, lanes = line:match('^([^,]+),([^,]*),([^,]*),([^,]*),(.*)$')
    if not id then id, name, pos, lanes = line:match('^([^,]+),([^,]*),([^,]*),(.*)$') end      -- (before colors)
    if id then
      local m = { id = id, name = perf_unesc(name), pos = clamp(tonumber(pos) or 0, 0, 1), lanes = {}, color = tonumber(col) }
      for ls in (lanes or ''):gmatch('[^|]+') do
        local f = {}
        for part in (ls .. ';'):gmatch('([^;]*);') do f[#f + 1] = part end
        if f[1] and f[1] ~= '' and tonumber(f[3]) then
          local l = { tr = f[1], fx = f[2], idx = tonumber(f[3]), pname = perf_unesc(f[4]), on = f[5] ~= '0',
                      hold = (f[7] == 'n' and 'none') or (f[7] == 'd' and 'default') or 'edge', regions = {}, events = {}, def = tonumber(f[10]), lo = tonumber(f[11]), hi = tonumber(f[12]) }
          for tok in (f[8] or ''):gmatch('[^/]+') do
            local a, b, v0, v1, rev, cv = tok:match('^([%d%.%-]+):([%d%.%-]+):([%d%.%-]+):([%d%.%-]+):?(%d?):?(.*)$')
            if a then
              v0, v1 = tonumber(v0), tonumber(v1)
              cv = perf_unesc(cv)
              local R = { a = tonumber(a), b = tonumber(b), v0 = v0, v1 = v1, cv = cv ~= '' and cv or nil }
              if rev == '0' or rev == '1' then                   -- (0.15.194: a box with its lowest and highest values, and a direction)
                local lo, hi, up = v0, v1, rev == '0'
                R.v0, R.v1 = up and lo or hi, up and hi or lo
                local c = R.cv and curve_parse(R.cv)
                if c and c.kind == 'pts' then
                  local pts = {}
                  for q, pp in ipairs(c.pts) do pts[q] = { x = pp.x, y = lo + (up and pp.y or 1 - pp.y) * (hi - lo) } end
                  R.cv = curve_spec({ kind = 'pts', smooth = c.smooth, pts = pts })
                end
              end                                               -- ('' : start and end values; '2': start and end values with a curve)
              perf_macro_pts(R)
              l.regions[#l.regions + 1] = R
            end
          end
          for x, v, nm in (f[9] or ''):gmatch('([%d%.%-]+):([%d%.%-]+):([^/:]*)') do
            l.events[#l.events + 1] = { x = tonumber(x), v = tonumber(v), name = perf_unesc(nm) }
          end
          if #l.regions == 0 and #l.events == 0 then l.regions[1] = perf_macro_new_region(0, 1, 0, 1) end
          m.lanes[#m.lanes + 1] = l
        end
      end
      out[#out + 1] = m
    end
  end
  return out
end

-- written with the panel (perf_save), and alone when only a position changed
function perf_macros_save()
  local str = macros_encode()
  perf_set('perf_macros', str)
  PERF_MRAW = str
  PERF_MACRO_DIRTY = nil
end

-- read again when the project changes (a new project, an undo...). A project that was just opened (or the script just
-- started) puts every macro at its position: the parameters follow their macros.
function perf_macros_check()
  local proj, cnt = reaper.EnumProjects(-1), reaper.GetProjectStateChangeCount(0)
  if proj == PERF_MPROJ and cnt == PERF_MCNT then return end
  PERF_MCNT = cnt
  local newproj = proj ~= PERF_MPROJ
  PERF_MPROJ = proj
  local str = perf_get('perf_macros')
  if str == PERF_MRAW and not newproj then return end
  PERF_MRAW = str
  PERF_MACROS = macros_decode(str)
  if newproj then PERF_MACRO_APPLY = true end
end

---------------------------------------------------------------- the runtime

-- the value (0..1 of the parameter's range) a lane gives at a position of the travel, or nil to leave the parameter alone.
-- Inside a region: along the region. Elsewhere: the value of the last thing to the left (the end of a region, or an
-- event: it changes the value at its place and the value holds after it); before everything, the first thing's value.
-- A lane set to 'leave alone' gives nothing outside its regions, except after an event.
-- the value a region gives at x (0..1 along it)
-- a region's curve is always custom points: a straight region is two points, an ease curve is sampled
function perf_macro_pts(r)
  local cv = r.cv and curve_parse(r.cv)
  if cv and cv.kind == 'pts' then return end
  local pts = {}
  if cv then
    for q = 0, 8 do pts[#pts + 1] = { x = q / 8, y = perf_macro_region_value(r, q / 8) } end
  else
    pts = { { x = 0, y = r.v0 or 0 }, { x = 1, y = r.v1 or 1 } }
  end
  r.cv = curve_spec({ kind = 'pts', smooth = cv ~= nil, pts = pts })
  r.v0, r.v1 = pts[1].y, pts[#pts].y
end

function perf_macro_new_region(a, b, v0, v1)
  local r = { a = a, b = b, v0 = v0 or 0, v1 = v1 or 1 }
  perf_macro_pts(r)
  return r
end

function perf_macro_region_value(r, x)
  local cv = r.cv and curve_parse(r.cv)
  if cv and cv.kind == 'pts' then return clamp(curve_eval(cv, x), 0, 1) end
  local sh = cv and curve_eval(cv, x) or x
  return clamp(r.v0 + (r.v1 - r.v0) * sh, 0, 1)
end

local function lane_value_raw(l, pos)
  if #l.regions == 0 and #(l.events or {}) == 0 then return l.def end   -- an empty lane: its default value
  for _, r in ipairs(l.regions) do
    if pos >= r.a and pos <= r.b then
      local span = r.b - r.a
      return perf_macro_region_value(r, span > 1e-9 and (pos - r.a) / span or 0)
    end
  end
  local bx, bv, bev = -1, nil, false                        -- the last thing at or before pos
  for _, r in ipairs(l.regions) do if r.b <= pos and r.b > bx then bx, bv, bev = r.b, perf_macro_region_value(r, 1), false end end
  for _, e in ipairs(l.events or {}) do if e.x <= pos and e.x >= bx then bx, bv, bev = e.x, e.v, true end end
  if bv then
    if bev then return bv end
    if l.hold == 'default' and l.def then return l.def end
    if l.hold ~= 'none' then return bv end
    return nil
  end
  if l.hold == 'default' and l.def then return l.def end
  if l.hold == 'none' then return nil end
  local fx, fv = 2, nil                                      -- before everything: the first thing's value
  for _, r in ipairs(l.regions) do if r.a < fx then fx, fv = r.a, perf_macro_region_value(r, 0) end end
  for _, e in ipairs(l.events or {}) do if e.x < fx then fx, fv = e.x, e.v end end
  return fv
end

-- (the lane's hard limits, set by the two handles at the end of the lane, hold every value)
function perf_macro_lane_value(l, pos)
  local v = lane_value_raw(l, pos)
  if v and (l.lo or l.hi) then v = clamp(v, l.lo or 0, l.hi or 1) end
  return v
end

-- puts the parameters of a macro where its position says (force: even where nothing changed)
function perf_macro_apply(m, force)
  for _, l in ipairs(m.lanes) do
    if l.on then
      local v = perf_macro_lane_value(l, m.pos or 0)
      if force then l.last = nil end
      if v and (l.last == nil or math.abs(v - l.last) > 1e-6) then
        local tr = perf_track(l.tr)
        local fxi = tr and fx_guid_map(tr)[l.fx]
        if fxi then
          reaper.TrackFX_SetParamNormalized(tr, fxi, l.idx, v)
          l.last = v
        end
      end
    end
  end
end

-- what a control linked to a macro works with (the same shape as the property of an XY pad): its position as 0..1
function perf_macro_ctl(c)
  local m = perf_macro_find(c.params.macro)
  if not m then return nil end
  return { norm = m.pos or 0, text = ('%d %%'):format(math.floor((m.pos or 0) * 100 + 0.5)), name = 'Macro: ' .. m.name, base = perf_macro_rgba(m),
           apply = function(n)
             m.pos = clamp(n, 0, 1)
             perf_macro_apply(m)
             PERF_MACRO_DIRTY = reaper.time_precise()
           end }
end

---------------------------------------------------------------- making and removing macros

function perf_macro_name_taken(name, except)
  name = name:match('^%s*(.-)%s*$')
  if name == '' then return true end
  for _, x in ipairs(PERF_MACROS) do if x ~= except and x.name == name then return true end end
  return false
end

function perf_macro_new(open_editor)
  later[#later + 1] = function()
    local n = 1
    for _, m in ipairs(PERF_MACROS) do n = math.max(n, (tonumber(m.id:match('^m(%d+)$')) or 0) + 1) end
    local ok, name = reaper.GetUserInputs('New macro', 1, 'Macro name:,extrawidth=120', 'Macro ' .. n)
    if not ok then return end
    name = name:match('^%s*(.-)%s*$')
    if name == '' then name = 'Macro ' .. n end
    while perf_macro_name_taken(name) do name = name .. ' ' .. n end
    local m = { id = 'm' .. n, name = name, pos = 0, lanes = {} }
    PERF_MACROS[#PERF_MACROS + 1] = m
    perf_save('New macro')
    if open_editor then perf_macro_open(m) end
  end
end

function perf_macro_delete(m)
  request_confirm(('Delete the macro "%s"?\n\nThe parameters stay where they are. The controls linked to it are left without one.'):format(m.name),
    function()
      for i, x in ipairs(PERF_MACROS) do if x == m then table.remove(PERF_MACROS, i); break end end
      if PMAC.id == m.id then                                 -- the editor stays open: on another macro, or empty when there is none
        PMAC.sel, PMAC.edit, PMAC.range, PMAC.msel, PMAC.lane = nil, nil, nil, nil, 1
        PMAC.id = PERF_MACROS[1] and PERF_MACROS[1].id or nil
        PMAC.nm_id = nil
      end
      perf_save('Delete a macro')
    end, 'Delete')
end

function perf_macro_open(m)
  PMAC.id, PMAC.win, PMAC.P.cache = m.id, true, nil
  PMAC.range, PMAC.msel = nil, nil
  PMAC.P.sel, PMAC.P.anchor = {}, nil
  raise_window('perf_macro')
end

-- the row picked in the link window ('MC:<macro id>'): the control turns that macro. Returns true when it was one.
function perf_macro_pick_key(key)
  local id = key:match('^MC:(.+)$')
  if not id then return false end
  local c = perf_find(CPICK.for_id)
  if c and perf_macro_find(id) then
    local pm = c.params
    pm.tr, pm.fx, pm.idx, pm.pname, pm.row = nil, nil, nil, nil, nil
    pm.msrc, pm.mkey, pm.psrc, pm.pkey = nil, nil, nil, nil
    pm.macro = id
    perf_save('Link a control')
  end
  CPICK.win = false
  return true
end

---------------------------------------------------------------- the link window: Macros, between the racks and FOH-Mate

-- X: what draw_tree gives (its row drawing and the places of its lines).
function perf_macro_tree_rows(X)
  local c = perf_find(CPICK.for_id)
  if not c or (c.type ~= 'encoder' and c.type ~= 'slider' and c.type ~= 'axis') then return end
  local P = X.P
  local opened = P.open['MAC'] == true
  X.draw_row({ id = 'MAC', h = X.h_rack, font = head_font, size = HEAD_FONT_SIZE, arrow = true, open = opened, name = 'Macros', col = X.TXT,
               on_toggle = function() P.open['MAC'] = not opened end,
               plus = function() P.open['MAC'] = true; perf_macro_new(true) end, plus_tip = 'New macro' })
  if not opened then return end
  local y0 = X.lastbot()
  X.rowmid[0] = nil
  for _, m in ipairs(PERF_MACROS) do
    local key = 'MC:' .. m.id
    X.draw_row({ id = key, sel = key, depth = 0, h = X.h_par, check = true, nobox = true, name = m.name, col = perf_macro_rgba(m),
                 count = ('(%d parameter%s)'):format(#m.lanes, #m.lanes == 1 and '' or 's'),
                 pencil = function() perf_macro_open(m) end, plus_tip = 'Edit the macro',
                 menu = function()
                   if ig.MenuItem(ctx, 'Edit the macro...') then perf_macro_open(m) end
                   if ig.MenuItem(ctx, 'Delete the macro...') then perf_macro_delete(m) end
                 end })
  end
  if #PERF_MACROS == 0 then
    X.draw_row({ id = 'MAC:none', depth = 0, h = X.h_par, check = true, nobox = true, name = 'No macro yet: the + makes one.', col = T.dim })
  end
  if X.rowmid[0] then X.guide(X.L + X.aw / 2, y0, X.rowmid[0]) end
end

---------------------------------------------------------------- the macro window

-- the tree that adds parameters to a macro (or takes them out): the racks, with a tick box each
PMAC_TREE = {
  in_label = 'in the macro',
  add_label = 'Add to the macro',
  add_tip = 'Give the macro a lane for each selected parameter. It starts as the whole travel, the whole range of the parameter.',
  remove_label = 'Remove from the macro',
  have = function()
    local m = perf_macro_find(PMAC.id)
    local h = {}
    for _, l in ipairs(m and m.lanes or {}) do h[l.fx .. ':' .. l.idx] = true end
    return h
  end,
  apply = function(tr, targets, adding)
    local m = perf_macro_find(PMAC.id)
    if not m then return end
    local guid = reaper.GetTrackGUID(tr)
    for _, t in ipairs(targets) do
      local at
      for i, l in ipairs(m.lanes) do if l.fx == t.guid and l.idx == t.idx then at = i; break end end
      if adding and not at then
        local fxi = fx_guid_map(tr)[t.guid]
        local now = fxi and reaper.TrackFX_GetParamNormalized(tr, fxi, t.idx) or 0
        m.lanes[#m.lanes + 1] = { tr = guid, fx = t.guid, idx = t.idx, pname = t.name, on = true, hold = 'default',
                                  regions = {}, events = {}, def = now }
      elseif not adding and at then
        table.remove(m.lanes, at)
      end
    end
    perf_save('Change a macro')
  end,
}


---------------------------------------------------------------- the editor: a timeline of the control's whole course

PMAC.zx, PMAC.zy, PMAC.off, PMAC.lane = 1, 1, 0, 1      -- zoom across and up, where the view starts (0..1 of the travel), the lane selected
PMAC.sel = nil                                           -- { k = 'region' | 'event', i = index } in the lane selected
PMAC.tree = false                                        -- the tree that adds parameters is shown
local INFO_W, LANE_H, RULER_H, SB_H, FLAG_H = 210, 100, 18, 12, 15
local LIM_W = 34                                         -- the section at the end of a lane: the two handles for its limits
local BAND_H = 12                                        -- the band at the top of a region: the handle to move it (the rest of the box picks an area)
local PADX, PADY = 9, 9                                  -- room around the graph inside the lane's frame, so handles at 0 and 100 % are never cropped

-- the lane's parameter's number in the racks, as "3  Rack name"
local function rack_label(tr)
  local n = 0
  for i, rk in ipairs(param_racks()) do if rk.tr == tr then n = i; break end end
  return ('%d  %s'):format(n, raw_name(tr))
end

-- a ruler across the top or the bottom: ticks and percentages of the control's travel, for what is in view
local function draw_ruler(dl, gx, y, gw, ink, top)
  local zx, off = PMAC.zx, PMAC.off
  local span = 1 / zx
  local step = 0.01
  for _, st in ipairs({ 0.01, 0.02, 0.05, 0.1, 0.2, 0.25, 0.5 }) do
    step = st
    if st * zx * gw >= 56 then break end
  end
  local first = math.ceil(off / step - 1e-9)
  local k = first
  while k * step <= off + span + 1e-9 do
    local p = k * step
    local x = math.floor(gx + (p - off) * zx * gw) + 0.5
    local major = true
    ig.DrawList_AddLine(dl, x, top and (y + RULER_H - 6) or y, x, top and (y + RULER_H) or (y + 6), (ink & 0xFFFFFF00) | 0xA0, 1)
    local t = ('%d%%'):format(math.floor(p * 100 + 0.5))
    ig.DrawList_AddText(dl, x + 3, y + (top and 1 or 5), (ink & 0xFFFFFF00) | 0xB0, t)
    local mx = math.floor(gx + (p + step / 2 - off) * zx * gw) + 0.5       -- a small tick halfway
    if mx > gx and mx < gx + gw and p + step / 2 <= off + span then
      ig.DrawList_AddLine(dl, mx, top and (y + RULER_H - 3) or y, mx, top and (y + RULER_H) or (y + 3), (ink & 0xFFFFFF00) | 0x70, 1)
    end
    k = k + 1
  end
end

-- the limits a region keeps to: it does not go into another region of its lane
local function region_limits(l, r)
  local lo, hi = 0, 1
  for _, o in ipairs(l.regions) do
    if o ~= r then
      if o.b <= r.a + 1e-9 then lo = math.max(lo, o.b) end
      if o.a >= r.b - 1e-9 then hi = math.min(hi, o.a) end
    end
  end
  return lo, hi
end

local function lane_base_color(tr, l)
  if not (tr and fx_guid_map(tr)[l.fx]) then return 0x808080FF end
  return param_row_color(fx_color(tr, l.fx, track_color(tr)), { pname = l.pname })
end

-- a paper basket in brushed metal, on whole pixels: it narrows toward the bottom, a rim at the top, grooves down its side, a
-- lit from the left. a: its opacity (0..255).
local function draw_trash_metal(dl, x, y, s, a)
  local X0, Y0, S = math.floor(x + 0.5), math.floor(y + 0.5), math.floor(s + 0.5)
  local cx = X0 + S // 2
  local light, mid, dark, groove = (0xF2F2F2 << 8) | a, (0xB4B4B4 << 8) | a, (0x686868 << 8) | a, (0x383838 << 8) | a
  local edge = (0x202020 << 8) | a
  local top = Y0 + math.floor(S * 0.3)                       -- the rim
  local bot = Y0 + S - math.floor(S * 0.14)
  local hwt = math.max(5, math.floor(S * 0.34))              -- half width at the top, at the bottom
  local hwb = math.max(3, hwt - math.max(2, math.floor(S * 0.1)))
  local function rect(x1, y1, x2, y2, col) ig.DrawList_AddRectFilled(dl, x1, y1, x2, y2, col) end
  -- the body, a row at a time
  local rows = bot - (top + 3)
  for r = 0, rows - 1 do
    local hw = hwt - math.floor((hwt - hwb) * r / math.max(1, rows - 1) + 0.5)
    local yy = top + 3 + r
    rect(cx - hw, yy, cx + hw, yy + 1, mid)
    rect(cx - hw, yy, cx - hw + 2, yy + 1, light)            -- lit side
    rect(cx + hw - 2, yy, cx + hw, yy + 1, dark)             -- shaded side
    for _, g in ipairs({ -0.45, 0, 0.45 }) do                -- the grooves
      local gxx = cx + math.floor(g * hw)
      if r > 1 and r < rows - 2 then rect(gxx, yy, gxx + 1, yy + 1, groove) end
    end
  end
  rect(cx - hwb, bot - 1, cx + hwb, bot, dark)               -- the bottom edge
  -- the rim: a lit bar with a shaded underside
  rect(cx - hwt - 1, top, cx + hwt + 1, top + 3, mid)
  rect(cx - hwt - 1, top, cx + hwt + 1, top + 1, light)
  rect(cx - hwt - 1, top + 2, cx + hwt + 1, top + 3, dark)
  ig.DrawList_AddRect(dl, cx - hwt - 1.5, top - 0.5, cx + hwt + 1.5, top + 3.5, edge, 0, 0, 1)
end

-- a square toolbar button in the look of the XY pad's (perf_xy_icon_button): shape 'event', 'region' or 'trash'. Returns true when clicked.
-- the toolbar icons of the macro editor, the lane boxes and the Performance panel: one drawing routine, with a border or without
function draw_icon(dl, x, y, sz, shape, enabled, hov, border, on)
  local ink = ig.GetStyleColor(ctx, ig.Col_Text())
  if shape == 'pencil' then draw_pencil(dl, x, y, sz, on, enabled, hov, ink, not border); return end   -- (the design mode's pencil, its own frame)
  local a = enabled and 0xFF or 0x50
  local col = (ink & 0xFFFFFF00) | a
  if border then
    ig.DrawList_AddRectFilled(dl, x, y, x + sz, y + sz, (ink & 0xFFFFFF00) | ((hov and enabled) and 0x30 or 0x18), 4)
    ig.DrawList_AddRect(dl, x, y, x + sz, y + sz, (ink & 0xFFFFFF00) | ((hov and enabled) and 0xC0 or 0x70), 4, 0, 1)
  elseif (hov and enabled) or on then
    ig.DrawList_AddRectFilled(dl, x, y, x + sz, y + sz, (ink & 0xFFFFFF00) | (on and 0x40 or 0x22), 4)
  end
  local function plus()                                                  -- a small green disc with a white + in it, at the bottom right
    local cx, cy, r = math.floor(x + sz * 0.72) + 0.5, math.floor(y + sz * 0.72) + 0.5, math.max(4, sz * 0.22)
    ig.DrawList_AddCircleFilled(dl, cx, cy, r, (0x2FB050 << 8) | a, 0)
    ig.DrawList_AddCircle(dl, cx, cy, r, (0x0E5A24 << 8) | a, 0, 1)
    local w = (0xFFFFFF << 8) | a
    ig.DrawList_AddRectFilled(dl, cx - r * 0.55, cy - 0.5, cx + r * 0.55, cy + 0.5, w)
    ig.DrawList_AddRectFilled(dl, cx - 0.5, cy - r * 0.55, cx + 0.5, cy + r * 0.55, w)
  end
  local function X(v) return math.floor(x + sz * v + 0.5) end                -- (whole pixels)
  local function Y(v) return math.floor(y + sz * v + 0.5) end
  local function C(hex) return (hex << 8) | a end
  local function sheet(x1, y1, x2, y2)                                      -- a white sheet with writing on it
    local l, t, r, b = X(x1), Y(y1), X(x2), Y(y2)
    ig.DrawList_AddRectFilled(dl, l, t, r, b, C(0xFFFFFF))
    ig.DrawList_AddRect(dl, l + 0.5, t + 0.5, r - 0.5, b - 0.5, C(0x505050), 0, 0, 1)
    local k = 0
    for yy = t + 3, b - 3, 3 do
      ig.DrawList_AddLine(dl, l + 2.5, yy + 0.5, r - 2 - (k % 2 == 1 and 3 or 0) - 0.5, yy + 0.5, C(0x6C7EA8), 1)
      k = k + 1
    end
  end
  if shape == 'trash' then
    draw_trash_metal(dl, x, y, sz, a)
  elseif shape == 'copy' then                                            -- two sheets, one over the other
    sheet(0.12, 0.06, 0.62, 0.70)
    sheet(0.38, 0.30, 0.88, 0.94)
  elseif shape == 'cut' then                                             -- scissors: metal blades, red handles
    local bl, ol = C(0xDDE2EA), C(0x56606C)
    ig.DrawList_AddTriangleFilled(dl, X(0.28), Y(0.04), X(0.42), Y(0.62), X(0.58), Y(0.48), bl)
    ig.DrawList_AddTriangle(dl, X(0.28), Y(0.04), X(0.42), Y(0.62), X(0.58), Y(0.48), ol, 1)
    ig.DrawList_AddTriangleFilled(dl, X(0.72), Y(0.04), X(0.58), Y(0.62), X(0.42), Y(0.48), bl)
    ig.DrawList_AddTriangle(dl, X(0.72), Y(0.04), X(0.58), Y(0.62), X(0.42), Y(0.48), ol, 1)
    ig.DrawList_AddLine(dl, X(0.45), Y(0.6), X(0.32), Y(0.74), C(0x707880), 2)
    ig.DrawList_AddLine(dl, X(0.55), Y(0.6), X(0.68), Y(0.74), C(0x707880), 2)
    for _, hx in ipairs({ 0.27, 0.73 }) do
      ig.DrawList_AddCircle(dl, X(hx), Y(0.8), sz * 0.15, C(0x6A0E0E), 0, 4)
      ig.DrawList_AddCircle(dl, X(hx), Y(0.8), sz * 0.15, C(0xE03030), 0, 2.5)
    end
    ig.DrawList_AddCircleFilled(dl, X(0.5), Y(0.53), 1.5, C(0x30343A))
  elseif shape == 'paste' then                                           -- a clipboard: a board, a sheet, a metal clip
    ig.DrawList_AddRectFilled(dl, X(0.14), Y(0.12), X(0.86), Y(0.96), C(0xA47A44), 2)
    ig.DrawList_AddRect(dl, X(0.14) + 0.5, Y(0.12) + 0.5, X(0.86) - 0.5, Y(0.96) - 0.5, C(0x5A3E1E), 2, 0, 1)
    sheet(0.26, 0.26, 0.74, 0.88)
    ig.DrawList_AddRectFilled(dl, X(0.36), Y(0.04), X(0.64), Y(0.24), C(0xC8CCD2), 1)
    ig.DrawList_AddRect(dl, X(0.36) + 0.5, Y(0.04) + 0.5, X(0.64) - 0.5, Y(0.24) - 0.5, C(0x586068), 1, 0, 1)
    ig.DrawList_AddCircleFilled(dl, X(0.5), Y(0.12), 1.5, C(0x586068))
  elseif shape == 'pencil' then                                          -- the design mode's pencil button
    draw_pencil(dl, x, y, sz, on, enabled, hov, ink, not border)
  elseif shape == 'extend' then                                          -- two arrows back to back, pointing away from each other
    local cy = Y(0.5)
    ig.DrawList_AddLine(dl, X(0.5), cy + 0.5, X(0.2), cy + 0.5, col, 1.5)
    ig.DrawList_AddLine(dl, X(0.5), cy + 0.5, X(0.8), cy + 0.5, col, 1.5)
    ig.DrawList_AddTriangleFilled(dl, X(0.06), cy + 0.5, X(0.28), Y(0.28), X(0.28), Y(0.72), col)
    ig.DrawList_AddTriangleFilled(dl, X(0.94), cy + 0.5, X(0.72), Y(0.28), X(0.72), Y(0.72), col)
    ig.DrawList_AddLine(dl, X(0.5) + 0.5, Y(0.3), X(0.5) + 0.5, Y(0.7), col, 1.5)
  elseif shape == 'curve' then                                           -- a curve over two axes, the area under it grey
    local ax, ay, bx, by = X(0.14), Y(0.1), X(0.92), Y(0.86)               -- (the axes meet at the bottom left)
    local pts = {}
    for k = 0, 16 do
      local u = k / 16
      local v = u * u * u * (u * (u * 6 - 15) + 10)
      pts[#pts + 1] = { ax + 2 + u * (bx - ax - 3), by - 2 - v * (by - ay - 5) }
    end
    for k = 1, #pts - 1 do
      ig.DrawList_AddQuadFilled(dl, pts[k][1], pts[k][2], pts[k + 1][1], pts[k + 1][2], pts[k + 1][1], by, pts[k][1], by, (ink & 0xFFFFFF00) | math.floor(a * 0.3))
    end
    ig.DrawList_AddLine(dl, ax + 0.5, ay, ax + 0.5, by + 0.5, col, 1)
    ig.DrawList_AddLine(dl, ax, by + 0.5, bx, by + 0.5, col, 1)
    for k = 1, #pts - 1 do ig.DrawList_AddLine(dl, pts[k][1], pts[k][2], pts[k + 1][1], pts[k + 1][2], col, 1.5) end
  elseif shape == 'ptdel' or shape == 'ptmode' then                      -- a point on a line, or on a curve angled on one side
    local px, py = X(0.5), Y(0.5)
    if shape == 'ptdel' then
      ig.DrawList_AddLine(dl, X(0.08), Y(0.72), X(0.92), Y(0.28), col, 1.5)
    else
      ig.DrawList_AddLine(dl, X(0.08), Y(0.26), px, py, col, 1.5)
      local prev = { px, py }
      for k = 1, 8 do
        local u = k / 8
        local q = { px + u * (X(0.92) - px), py - (u * (2 - u)) * (py - Y(0.2)) }
        ig.DrawList_AddLine(dl, prev[1], prev[2], q[1], q[2], col, 1.5)
        prev = q
      end
    end
    ig.DrawList_AddCircleFilled(dl, px, py, 3, (0xFFD030 << 8) | a)
    ig.DrawList_AddCircle(dl, px, py, 3, C(0x202020), 0, 1)
    if shape == 'ptdel' then
      local cx, cy, rr = X(0.76), Y(0.76), math.max(4, sz * 0.22)
      ig.DrawList_AddCircleFilled(dl, cx, cy, rr, C(0xD83030))
      ig.DrawList_AddCircle(dl, cx, cy, rr, C(0x701010), 0, 1)
      ig.DrawList_AddRectFilled(dl, cx - rr * 0.55, cy - 0.5, cx + rr * 0.55, cy + 0.5, C(0xFFFFFF))
    end
  elseif shape == 'event' then                                           -- a yellow triangle flag on a pole
    local px = math.floor(x + sz * 0.28) + 0.5
    ig.DrawList_AddLine(dl, px, y + sz * 0.14, px, y + sz * 0.86, col, 1.5)
    ig.DrawList_AddTriangleFilled(dl, px, y + sz * 0.14, px + sz * 0.42, y + sz * 0.29, px, y + sz * 0.44, (0xFFC830 << 8) | a)
    ig.DrawList_AddTriangle(dl, px, y + sz * 0.14, px + sz * 0.42, y + sz * 0.29, px, y + sz * 0.44, (0x604000 << 8) | a, 1)
    plus()
  else                                                                   -- a box with a curve in it
    local l, t, r, b = x + sz * 0.14, y + sz * 0.18, x + sz * 0.76, y + sz * 0.7
    ig.DrawList_AddRect(dl, l, t, r, b, col, 1, 0, 1.5)
    local pts = {}
    for i = 0, 10 do
      local u = i / 10
      local v = u * u * (3 - 2 * u)
      pts[#pts + 1] = { l + 2 + u * (r - l - 4), b - 2 - v * (b - t - 4) }
    end
    for i = 1, #pts - 1 do ig.DrawList_AddLine(dl, pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2], col, 1.5) end
    plus()
  end
end

local function macro_icon_button(id, shape, enabled, tip)
  local sz = math.floor(ig.GetFrameHeight(ctx))
  local x, y = ig.GetCursorScreenPos(ctx)
  ig.InvisibleButton(ctx, '##' .. id, sz, sz)
  local hov = ig.IsItemHovered(ctx, ig.HoveredFlags_AllowWhenDisabled())
  local clicked = ig.IsItemClicked(ctx, 0) and enabled
  draw_icon(ig.GetWindowDrawList(ctx), x, y, sz, shape, enabled, hov, true)
  if hov and tip then ig.SetTooltip(ctx, tip) end
  return clicked
end

-- a region the other way along the travel: its curve is read backwards (the start and end values swap, an ease in becomes an
-- ease out, custom points are mirrored)
local function reverse_region(r)
  local cv = r.cv and curve_parse(r.cv)
  if cv and cv.kind == 'pts' then
    local pts = {}
    for q = #cv.pts, 1, -1 do local mm = cv.pts[q].m; pts[#pts + 1] = { x = 1 - cv.pts[q].x, y = cv.pts[q].y, m = (mm == 'sa' and 'as') or (mm == 'as' and 'sa') or mm } end
    r.cv = curve_spec({ kind = 'pts', smooth = cv.smooth, pts = pts })
  else
    r.v0, r.v1 = r.v1, r.v0
    if cv then r.cv = curve_spec({ kind = cv.kind == 'in' and 'out' or 'in', k = cv.k }) end
  end
end

-- the whole lane the other way along the travel: its regions and events change places, and the curves are read backwards
local function reverse_lane(l)
  for _, r in ipairs(l.regions) do
    reverse_region(r)
    r.a, r.b = 1 - r.b, 1 - r.a
  end
  for _, e in ipairs(l.events or {}) do e.x = 1 - e.x end
end

-- the curve kinds of a region, in the menu of the region being edited
local function curve_menu(r)
  local cv = r.cv and curve_parse(r.cv)
  local function set(spec) r.cv = spec; perf_macro_pts(r); perf_save('Change a macro') end
  if cv and cv.kind == 'pts' then
    local function all(code)                                  -- every point the same
      local pts = {}
      for q, pp in ipairs(cv.pts) do pts[q] = { x = pp.x, y = pp.y, m = code } end
      set(curve_spec({ kind = 'pts', smooth = cv.smooth, pts = pts }))
    end
    if ig.MenuItem(ctx, 'All points: angle') then all('a') end
    if ig.MenuItem(ctx, 'All points: smooth') then all('s') end
    ig.Separator(ctx)
  end
  local function shape(f, code)                               -- 5 points of a quick shape
    local pts = {}
    for q = 0, 4 do pts[#pts + 1] = { x = q / 4, y = f(q / 4), m = code } end
    set(curve_spec({ kind = 'pts', smooth = code == 's', pts = pts }))
  end
  if ig.MenuItem(ctx, 'Linear') then set(curve_spec({ kind = 'pts', pts = { { x = 0, y = 0, m = 'a' }, { x = 1, y = 1, m = 'a' } } })) end
  if ig.MenuItem(ctx, 'Ease in') then shape(function(x) return x ^ 2.5 end, 's') end
  if ig.MenuItem(ctx, 'Ease out') then shape(function(x) return 1 - (1 - x) ^ 2.5 end, 's') end
  if ig.MenuItem(ctx, 'S curve') then shape(function(x) return x < 0.5 and 0.5 * (2 * x) ^ 2.5 or 1 - 0.5 * (2 * (1 - x)) ^ 2.5 end, 's') end
end

-- the points of a region's curve with a point changed or removed, as a new curve text (custom points only)
local function with_points(r, change)
  local cv = r.cv and curve_parse(r.cv)
  if not (cv and cv.kind == 'pts') then return false end
  local pts = {}
  for q, pp in ipairs(cv.pts) do pts[q] = { x = pp.x, y = pp.y, m = pp.m } end
  change(pts)
  r.cv = curve_spec({ kind = 'pts', smooth = cv.smooth, pts = pts })
  return true
end

-- the start value (which = 1) or the end value (2) of a region, set
local function set_end_value(r, which, v)
  if not with_points(r, function(pts) pts[which == 1 and 1 or #pts].y = v end) then
    if which == 1 then r.v0 = v else r.v1 = v end
  end
end

-- the menu of a curve point: its type, and delete at the bottom (the two ends stay)
local function point_menu(m, r, q)
  local cv = r.cv and curve_parse(r.cv)
  local pt = cv and cv.kind == 'pts' and cv.pts[q]
  if not pt then return end
  local ins, outs = curve_pt_sides(cv, pt)
  local cur = (ins and outs and 's') or (ins and 'sa') or (outs and 'as') or 'a'
  local function set(code)
    with_points(r, function(pts) pts[q].m = code end)
    perf_macro_apply(m, true); perf_save('Change a macro')
  end
  if ig.MenuItem(ctx, 'Angle', nil, cur == 'a') then set('a') end
  if ig.MenuItem(ctx, 'Smooth', nil, cur == 's') then set('s') end
  if ig.MenuItem(ctx, 'Smooth in, angle out', nil, cur == 'sa') then set('sa') end
  if ig.MenuItem(ctx, 'Angle in, smooth out', nil, cur == 'as') then set('as') end
  ig.Separator(ctx)
  if ig.MenuItem(ctx, 'Delete', nil, false, q > 1 and q < #cv.pts) then
    with_points(r, function(pts) table.remove(pts, q) end)
    if PMAC.edit then PMAC.edit.pt = nil end
    perf_macro_apply(m, true); perf_save('Change a macro')
  end
end

-- one lane: its info box (left, fixed) and its graph (the timeline, scrolled and zoomed)

---------------------------------------------------------------- copy, cut, paste (across lanes and macros)

PMAC_CLIP = nil                                           -- { k = 'region' | 'event', it = a copy of it }

local function msel_list(m)
  local out = {}
  for k, l in ipairs(m.lanes) do
    for _, r in ipairs(l.regions) do if PMAC.msel and PMAC.msel[r] then out[#out + 1] = { l = l, r = r, k = k } end end
  end
  return out
end

local function macro_item(l, sel)
  if not (l and sel) then return nil end
  return sel.k == 'region' and l.regions[sel.i] or (sel.k == 'event' and l.events and l.events[sel.i]) or nil
end

local function macro_copy(m, l, sel, cut)
  local ms = msel_list(m)
  if #ms > 1 then                                             -- several regions picked (all in one lane): they go together, keeping their distances
    for _, x in ipairs(ms) do if x.l ~= ms[1].l then return end end
    table.sort(ms, function(p, q) return p.r.a < q.r.a end)
    local a0, list = ms[1].r.a, {}
    for _, x in ipairs(ms) do list[#list + 1] = { a = x.r.a - a0, b = x.r.b - a0, v0 = x.r.v0, v1 = x.r.v1, cv = x.r.cv } end
    PMAC_CLIP = { k = 'regions', list = list }
    if cut then
      for _, x in ipairs(ms) do
        for q, r in ipairs(x.l.regions) do if r == x.r then table.remove(x.l.regions, q); break end end
      end
      PMAC.sel, PMAC.edit, PMAC.msel = nil, nil, nil
      perf_macro_apply(m, true)
      perf_save('Change a macro')
    end
    return
  end
  local it = macro_item(l, sel)
  if not it then return end
  local c = {}
  for k, v in pairs(it) do if type(v) ~= 'table' then c[k] = v end end
  PMAC_CLIP = { k = sel.k, it = c }
  if cut then
    table.remove(sel.k == 'event' and l.events or l.regions, sel.i)
    PMAC.sel, PMAC.edit = nil, nil
    perf_macro_apply(m, true)
    perf_save('Change a macro')
  end
end

local function macro_delete(m, l, sel)
  if not macro_item(l, sel) then return end
  table.remove(sel.k == 'event' and l.events or l.regions, sel.i)
  PMAC.sel, PMAC.edit = nil, nil
  perf_macro_apply(m, true)
  perf_save('Change a macro')
end

local function region_fn(R) return function(p) return perf_macro_region_value(R, (p - R.a) / (R.b - R.a)) end end

-- A region's points, as absolute positions, each with its type spelled out ('a' angle, 's' smooth, 'sa' smooth in / angle out, 'as')
local function region_abs_points(R)
  local cv = curve_parse(R.cv)
  local out = {}
  for q, p in ipairs(cv.pts) do
    local ins, outs = curve_pt_sides(cv, p)
    out[q] = { x = R.a + p.x * (R.b - R.a), y = p.y, m = (ins and outs and 's') or (ins and 'sa') or (outs and 'as') or 'a' }
  end
  return out
end
local function side_smooth(m, which) return (which == 'in' and (m == 's' or m == 'sa')) or (which == 'out' and (m == 's' or m == 'as')) end
local function mode_code(ins, outs) return (ins and outs and 's') or (ins and 'sa') or (outs and 'as') or 'a' end

-- a region made from points (absolute positions, types spelled out)
local function region_from_points(list, lo, hi)
  local pts = {}
  for _, p in ipairs(list) do
    local u = (p.x - lo) / (hi - lo)
    if #pts == 0 or u - pts[#pts].x > 0.002 then pts[#pts + 1] = { x = u, y = p.y, m = p.m } end
  end
  pts[1].x, pts[#pts].x = 0, 1
  return { a = lo, b = hi, v0 = pts[1].y, v1 = pts[#pts].y, cv = curve_spec({ kind = 'pts', smooth = false, pts = pts }) }
end

-- the part of a region between s and e: its own points inside keep their types; a new end where it was cut gets the type that keeps
-- the shape next to it
local function region_piece(R, s, e)
  local ap, fn = region_abs_points(R), region_fn(R)
  local list = {}
  local function cut_end(x)
    local A, B
    for q = 1, #ap - 1 do if x >= ap[q].x and x <= ap[q + 1].x then A, B = ap[q], ap[q + 1] end end
    local sm = A and B and side_smooth(A.m, 'out') and side_smooth(B.m, 'in')
    return { x = x, y = fn(x), m = sm and 's' or 'a' }
  end
  list[1] = (s <= R.a + 1e-9) and ap[1] or cut_end(s)
  for _, p in ipairs(ap) do if p.x > s + 1e-6 and p.x < e - 1e-6 then list[#list + 1] = p end end
  list[#list + 1] = (e >= R.b - 1e-9) and ap[#ap] or cut_end(e)
  return region_from_points(list, s, e)
end

-- a region with its start moved to na and its end to nb, the curve staying where it is (cropped where the region gets shorter; where it
-- gets longer, the end value goes on flat). R is left alone: a new region table is returned
local function region_crop(R, na, nb)
  local s, e = math.max(na, R.a), math.min(nb, R.b)
  if e - s < 0.002 then return region_piece(R, na, nb) end
  if na >= R.a - 1e-9 and nb <= R.b + 1e-9 then return region_piece(R, na, nb) end
  local list = region_abs_points(region_piece(R, s, e))
  if na < s - 1e-9 then table.insert(list, 1, { x = na, y = list[1].y, m = 'a' }) end
  if nb > e + 1e-9 then list[#list + 1] = { x = nb, y = list[#list].y, m = 'a' } end
  return region_from_points(list, na, nb)
end
local function region_set(R, N) R.a, R.b, R.v0, R.v1, R.cv = N.a, N.b, N.v0, N.v1, N.cv end
local function region_snap(R) return { a = R.a, b = R.b, v0 = R.v0, v1 = R.v1, cv = R.cv } end

-- N goes in; the regions it overlaps are split around it (mode 'split': the pieces left over keep their points) or become one region
-- with N (mode 'combine': where the two overlap, the curves are averaged; every point of each keeps its type, and the points where
-- one curve takes over from the other get a mixed type (angle in, smooth out...) so the shape next to them is kept)
local function macro_place_region(m, l, N, mode)
  perf_macro_pts(N)
  local over, out = {}, {}
  for _, r in ipairs(l.regions) do
    if r.a < N.b - 1e-9 and r.b > N.a + 1e-9 then over[#over + 1] = r else out[#out + 1] = r end
  end
  local nfn = region_fn(N)
  local placed
  if mode == 'split' then
    local cuts = { N.a, N.b }
    for _, r in ipairs(over) do cuts[#cuts + 1] = r.a; cuts[#cuts + 1] = r.b end
    table.sort(cuts)
    for k = 1, #cuts - 1 do
      local s, e = cuts[k], cuts[k + 1]
      local mid = (s + e) / 2
      if e - s > 1e-6 and not (mid > N.a and mid < N.b) then
        for _, R in ipairs(over) do if mid > R.a and mid < R.b then out[#out + 1] = region_piece(R, s, e) end end
      end
    end
    out[#out + 1] = N
    placed = N
  elseif mode == 'replace' then
    -- the pasted points take the place of the old curve over the pasted span only: the old curve outside it stays as it was
    local lo, hi = N.a, N.b
    local eps = 0.004 * math.max(N.b - N.a, 0.05)
    local left, right
    for _, r in ipairs(over) do
      if r.a < N.a - eps and r.b > N.a - eps then left = r end
      if r.b > N.b + eps and r.a < N.b + eps then right = r end
    end
    local list = {}
    local np = region_abs_points(N)
    local function cut(R, x, side)                             -- the old curve's value where it stops, and the type that keeps its shape
      local ap = region_abs_points(R)
      local A, B
      for q = 1, #ap - 1 do if x >= ap[q].x and x <= ap[q + 1].x then A, B = ap[q], ap[q + 1] end end
      local sm = A and B and side_smooth(A.m, 'out') and side_smooth(B.m, 'in')
      local code
      if side == 'left' then code = sm and 'sa' or 'a' else code = sm and 'as' or 'a' end
      return { x = x, y = region_fn(R)(x), m = code }, ap
    end
    if left then
      lo = left.a
      local c, ap = cut(left, N.a - eps, 'left')
      for _, p in ipairs(ap) do if p.x < N.a - eps - 1e-6 then list[#list + 1] = p end end
      list[#list + 1] = c
      np[1].m = side_smooth(np[1].m, 'out') and 'as' or 'a'
    end
    local tail = {}
    if right then
      hi = right.b
      local c, ap = cut(right, N.b + eps, 'right')
      tail[1] = c
      for _, p in ipairs(ap) do if p.x > N.b + eps + 1e-6 then tail[#tail + 1] = p end end
      np[#np].m = side_smooth(np[#np].m, 'in') and 'sa' or 'a'
    end
    for _, p in ipairs(np) do list[#list + 1] = p end
    for _, p in ipairs(tail) do list[#list + 1] = p end
    placed = region_from_points(list, lo, hi)
    out[#out + 1] = placed
  else
    local lo, hi = N.a, N.b
    local srcs, fns = { N }, { nfn }
    for _, r in ipairs(over) do lo, hi = math.min(lo, r.a), math.max(hi, r.b); srcs[#srcs + 1] = r; fns[#fns + 1] = region_fn(r) end
    local xs = {}                                              -- every point of every curve: its position, its type (interior points)
    for k, R in ipairs(srcs) do
      local ap = region_abs_points(R)
      for q, p in ipairs(ap) do xs[#xs + 1] = { x = p.x, m = (q > 1 and q < #ap) and p.m or nil } end
    end
    table.sort(xs, function(p, q) return p.x < q.x end)
    local list = {}
    for _, p in ipairs(xs) do
      local last = list[#list]
      if last and p.x - last.x < 1e-4 then
        if p.m and not last.m then last.m = p.m end
      else list[#list + 1] = { x = p.x, m = p.m } end
    end
    local function F(x)
      local R, rf
      for k = 2, #srcs do if x >= srcs[k].a - 1e-9 and x <= srcs[k].b + 1e-9 then R, rf = srcs[k], fns[k] end end
      local inN = x >= N.a - 1e-9 and x <= N.b + 1e-9
      if R and inN then return (rf(x) + nfn(x)) / 2 end
      if R then return rf(x) end
      return nfn(x)
    end
    for k, p in ipairs(list) do
      p.y = F(p.x)
      if not p.m then                                          -- a place where one curve takes over from the other
        local L, Rn = list[k - 1], list[k + 1]
        p.m = mode_code(L and L.m and side_smooth(L.m, 'out') or false, Rn and Rn.m and side_smooth(Rn.m, 'in') or false)
      end
    end
    placed = region_from_points(list, lo, hi)
    out[#out + 1] = placed
  end
  table.sort(out, function(x, y) return x.a < y.a end)
  l.regions = out
  PMAC.sel, PMAC.edit = nil, nil
  for i, r in ipairs(out) do if r == placed then PMAC.sel = { k = 'region', i = i } end end
  perf_macro_apply(m, true)
  perf_save('Change a macro')
end

-- the clipboard goes into the lane at the macro's position; anything it would overwrite is asked about first
local function macro_paste(m, l)
  local c = PMAC_CLIP
  if not (c and l) then return end
  local pos = m.pos or 0
  if c.k == 'event' then
    local e = { x = pos, v = c.it.v or 0, name = c.it.name or 'E' }
    l.events = l.events or {}
    local same
    for i, x in ipairs(l.events) do if math.abs(x.x - pos) < 1e-4 then same = i end end
    local function put()
      if same then l.events[same] = e else l.events[#l.events + 1] = e; same = #l.events end
      PMAC.sel, PMAC.edit = { k = 'event', i = same }, nil
      perf_macro_apply(m, true)
      perf_save('Change a macro')
    end
    if same then request_confirm(('Replace the event "%s" at this position?'):format(l.events[same].name), put, 'Replace') else put() end
    return
  end
  if c.k == 'regions' then                                    -- several regions: from the macro's position on, as far apart as they were
    local news = {}
    for _, x in ipairs(c.list) do
      local na, nb = pos + x.a, math.min(1, pos + x.b)
      if nb - na >= 0.005 then
        local R = { a = na, b = nb, v0 = x.v0, v1 = x.v1, cv = x.cv }
        perf_macro_pts(R)
        news[#news + 1] = R
      end
    end
    if #news == 0 then return end
    local clash = false
    for _, N in ipairs(news) do
      for _, r in ipairs(l.regions) do if r.a < N.b - 1e-9 and r.b > N.a + 1e-9 then clash = true end end
    end
    local function put_all(mode)
      if not mode then
        local ms = {}
        for _, N in ipairs(news) do l.regions[#l.regions + 1] = N; ms[N] = true end
        PMAC.msel, PMAC.edit = ms, nil
        PMAC.sel = { k = 'region', i = #l.regions }
        perf_macro_apply(m, true)
        perf_save('Change a macro')
      else
        for _, N in ipairs(news) do macro_place_region(m, l, N, mode) end
      end
    end
    if not clash then put_all(nil); return end
    request_confirm('The pasted regions overlap regions of this lane.\n\nSplit the existing regions to make room, replace the old curves under them (the rest of the old curves stay), or combine the curves where they overlap?',
      function() put_all('split') end, 'Split the existing',
      nil, { { label = 'Replace the curves', fn = function() put_all('replace') end },
             { label = 'Combine the curves', fn = function() put_all('combine') end } })
    return
  end
  local it = c.it
  local N = { a = pos, b = math.min(1, pos + (it.b - it.a)), v0 = it.v0, v1 = it.v1, cv = it.cv }
  perf_macro_pts(N)
  if N.b - N.a < 0.005 then return end
  local clash = false
  for _, r in ipairs(l.regions) do if r.a < N.b - 1e-9 and r.b > N.a + 1e-9 then clash = true end end
  if not clash then
    l.regions[#l.regions + 1] = N
    PMAC.sel, PMAC.edit = { k = 'region', i = #l.regions }, nil
    perf_macro_apply(m, true)
    perf_save('Change a macro')
    return
  end
  request_confirm('The pasted region overlaps a region of this lane.\n\nSplit the existing region to make room for it, replace the old curve under it (the rest of the old curve stays), or combine the two curves where they overlap?',
    function() macro_place_region(m, l, N, 'split') end, 'Split the existing',
    nil, { { label = 'Replace the curve', fn = function() macro_place_region(m, l, N, 'replace') end },
           { label = 'Combine the curves', fn = function() macro_place_region(m, l, N, 'combine') end } })
end

local function macro_rename_event(e)
  later[#later + 1] = function()
    local ok, name = reaper.GetUserInputs('Event name', 1, 'Name:,extrawidth=80', e.name)
    if ok and name:match('%S') then e.name = name:match('^%s*(.-)%s*$'); perf_save('Change a macro') end
  end
end

-- the regions picked with Cmd-click (several at once: a set keyed by the region itself), the area picked by dragging in the lanes
-- (PMAC.range = { a, b, l1, l2 }: from a to b along the travel, in lanes l1 to l2)
local function range_regions(m)                                 -- the regions the area touches, with the lane
  local rg, out = PMAC.range, {}
  if not rg then return out end
  for k = rg.l1, rg.l2 do
    local l = m.lanes[k]
    if l then for _, r in ipairs(l.regions) do if r.a < rg.b - 1e-9 and r.b > rg.a + 1e-9 then out[#out + 1] = { l = l, r = r, k = k } end end end
  end
  return out
end

local function range_split(m)                                   -- cut the regions at the area's two edges
  local rg = PMAC.range
  if not rg then return end
  for k = rg.l1, rg.l2 do
    local l = m.lanes[k]
    if l then
      local out = {}
      for _, r in ipairs(l.regions) do
        local cuts = { r.a }
        for _, x in ipairs({ rg.a, rg.b }) do if x > r.a + 0.002 and x < r.b - 0.002 then cuts[#cuts + 1] = x end end
        cuts[#cuts + 1] = r.b
        if #cuts == 2 then out[#out + 1] = r
        else for q = 1, #cuts - 1 do out[#out + 1] = region_piece(r, cuts[q], cuts[q + 1]) end end
      end
      l.regions = out
    end
  end
  PMAC.sel, PMAC.edit, PMAC.msel = nil, nil, nil
  perf_macro_apply(m, true)
  perf_save('Change a macro')
end

local function range_copy(m)                                    -- the parts of the regions in the area (of its first lane) go to the clipboard, keeping their distances
  local rg = PMAC.range
  local l = rg and m.lanes[rg.l1]
  if not l then return false end
  local pieces = {}
  for _, r in ipairs(l.regions) do
    if r.a < rg.b - 1e-9 and r.b > rg.a + 1e-9 then
      local s_, e_ = math.max(r.a, rg.a), math.min(r.b, rg.b)
      if e_ - s_ >= 0.002 then pieces[#pieces + 1] = region_piece(r, s_, e_) end
    end
  end
  if #pieces == 0 then return false end
  table.sort(pieces, function(x, y) return x.a < y.a end)
  if #pieces == 1 then
    local pc = pieces[1]
    PMAC_CLIP = { k = 'region', it = { a = pc.a, b = pc.b, v0 = pc.v0, v1 = pc.v1, cv = pc.cv } }
  else
    local a0, list = pieces[1].a, {}
    for _, pc in ipairs(pieces) do list[#list + 1] = { a = pc.a - a0, b = pc.b - a0, v0 = pc.v0, v1 = pc.v1, cv = pc.cv } end
    PMAC_CLIP = { k = 'regions', list = list }
  end
  return true
end

local function range_delete(m)                                  -- take the area out: regions cut around it, events in it removed
  local rg = PMAC.range
  if not rg then return end
  for k = rg.l1, rg.l2 do
    local l = m.lanes[k]
    if l then
      local out = {}
      for _, r in ipairs(l.regions) do
        if r.b <= rg.a + 1e-9 or r.a >= rg.b - 1e-9 then out[#out + 1] = r
        else
          if r.a < rg.a - 0.002 then out[#out + 1] = region_piece(r, r.a, rg.a) end
          if r.b > rg.b + 0.002 then out[#out + 1] = region_piece(r, rg.b, r.b) end
        end
      end
      table.sort(out, function(x, y) return x.a < y.a end)
      l.regions = out
      local evs = {}
      for _, e in ipairs(l.events or {}) do if e.x < rg.a or e.x > rg.b then evs[#evs + 1] = e end end
      l.events = evs
    end
  end
  PMAC.range, PMAC.sel, PMAC.edit, PMAC.msel = nil, nil, nil, nil
  perf_macro_apply(m, true)
  perf_save('Change a macro')
end

local function range_cut(m)                                     -- copy the area's regions, then take the area out (no question)
  if range_copy(m) then range_delete(m) end
end

-- Backspace, Delete, the trash and the menus: whatever is selected goes (the area, the Cmd-clicked regions, or the region or event);
-- more than one region: asked first
local function delete_selection(m)
  local l = m.lanes[PMAC.lane]
  local ms = msel_list(m)
  if PMAC.range then
    local n = #range_regions(m)
    if n > 1 then
      request_confirm(('Delete the selected area? It cuts %d regions.'):format(n), function() range_delete(m) end, 'Delete')
    else range_delete(m) end
  elseif #ms > 1 then
    request_confirm(('Delete the %d selected regions?'):format(#ms), function()
      for _, x in ipairs(ms) do
        for q, r in ipairs(x.l.regions) do if r == x.r then table.remove(x.l.regions, q); break end end
      end
      PMAC.sel, PMAC.edit, PMAC.msel = nil, nil, nil
      perf_macro_apply(m, true)
      perf_save('Change a macro')
    end, 'Delete')
  elseif l and PMAC.sel then
    PMAC.msel = nil
    macro_delete(m, l, PMAC.sel)
  end
end

-- moving a limit pushes everything in the lane back inside it: the points of the curves, the events' values, the default. It starts again
-- from what the lane held when the drag began, so dragging the limit back gives the values back.
local function lane_limit_snap(l)
  local snap = { regions = {}, events = {}, def = l.def }
  for _, r in ipairs(l.regions) do snap.regions[#snap.regions + 1] = { r = r, cv = r.cv, v0 = r.v0, v1 = r.v1 } end
  for _, e in ipairs(l.events or {}) do snap.events[#snap.events + 1] = { e = e, v = e.v } end
  return snap
end

local function lane_apply_limits(l, snap)
  local lo, hi = l.lo or 0, l.hi or 1
  for _, x in ipairs(snap.regions) do
    x.r.cv, x.r.v0, x.r.v1 = x.cv, x.v0, x.v1
    with_points(x.r, function(pts) for _, p in ipairs(pts) do p.y = clamp(p.y, lo, hi) end end)
    local cv = x.r.cv and curve_parse(x.r.cv)
    if cv and cv.kind == 'pts' then x.r.v0, x.r.v1 = cv.pts[1].y, cv.pts[#cv.pts].y end
  end
  for _, x in ipairs(snap.events) do x.e.v = clamp(x.v, lo, hi) end
  if snap.def then l.def = clamp(snap.def, lo, hi) end
end

-- the region that starts where r ends (touching), or nil: there the two grips become three (the left region's end, both, the right region's start)
local function region_touching(l, r)
  for oi, o in ipairs(l.regions) do if o ~= r and math.abs(o.a - r.b) < 1e-4 then return o, oi end end
end
local GRIP_GAP = 6

local function draw_lane(m, i, l, lx, ly, lh, gx, gw, ink)
  local dl = ig.GetWindowDrawList(ctx)
  local tr = perf_track(l.tr)
  local fxi = tr and fx_guid_map(tr)[l.fx]
  local base = lane_base_color(tr, l)
  local rc = rack_colors(base, false)
  local dark = not S.daylight
  local hh = lh - 4
  local zx, off = PMAC.zx, PMAC.off
  local function px(p) return gx + (p - off) * zx * gw end
  local gv = lh - 2 * PADY                                   -- the graph's height (0..1 of the value)
  local function vy(v) return ly + PADY + (1 - v) * gv end
  local selected = PMAC.lane == i

  ---- the info box
  ig.DrawList_AddRectFilled(dl, lx, ly, lx + INFO_W, ly + hh + 4, rc.bg, 4)
  ig.DrawList_AddRect(dl, lx, ly, lx + INFO_W, ly + hh + 4, selected and rc.ink or rc.border, 4, 0, selected and 2 or 1)
  local fh = math.floor(ig.GetFrameHeight(ctx))
  local th0 = ig.GetTextLineHeight(ctx)
  -- the shorter the lane, the less its info box shows: first the rack and FX names, then the value, then the drop down, then the buttons
  local show_rack, show_val, show_hold = lh >= 118, lh >= 80, lh >= 46
  local bh = th0 + 12                                        -- (the Current and Default boxes)
  local show_btn = lh >= 3 * fh + 14
  ig.SetCursorScreenPos(ctx, lx + 4, ly + 4)
  local rv, on = ig.Checkbox(ctx, '##mon' .. i, l.on)
  if rv then l.on = on; l.last = nil; perf_save('Change a macro') end
  if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Active. Off: the macro leaves this parameter alone.') end
  local th = ig.GetTextLineHeight(ctx)
  if show_btn then
    local tx0, ty0 = lx + 4, ly + 4 + fh + 3
    ig.SetCursorScreenPos(ctx, tx0, ty0)
    ig.InvisibleButton(ctx, '##mrm' .. i, fh, fh)
    local thov = ig.IsItemHovered(ctx)
    if ig.IsItemClicked(ctx, 0) then
      local idx = i
      request_confirm(('Remove "%s" from the macro "%s"?'):format(l.pname, m.name), function()
        table.remove(m.lanes, idx); PMAC.sel, PMAC.edit = nil, nil; perf_save('Change a macro')
      end, 'Remove')
    end
    draw_icon(dl, tx0, ty0, fh, 'trash', true, thov, true)
    if thov then ig.SetTooltip(ctx, 'Remove this lane from the macro') end
    -- reverse: the lane the other way along the travel (the arrow the XY pad uses)
    do                                                       -- (a border, like the trash)
      local inkc = ig.GetStyleColor(ctx, ig.Col_Text())
      local rhov = mouse_in(tx0, ty0 + fh + 3, tx0 + fh, ty0 + 2 * fh + 3)
      ig.DrawList_AddRectFilled(dl, tx0, ty0 + fh + 3, tx0 + fh, ty0 + 2 * fh + 3, (inkc & 0xFFFFFF00) | (rhov and 0x30 or 0x18), 4)
      ig.DrawList_AddRect(dl, tx0, ty0 + fh + 3, tx0 + fh, ty0 + 2 * fh + 3, (inkc & 0xFFFFFF00) | (rhov and 0xC0 or 0x70), 4, 0, 1)
    end
    ig.SetCursorScreenPos(ctx, tx0, ty0 + fh + 3)
    if return_button('##minv' .. i, false, fh, 'Reverse the lane: its regions, events and curves go the other way along the travel') then
      reverse_lane(l); l.last = nil; perf_macro_apply(m, true); perf_save('Change a macro')
    end
  end

  local nx = lx + 4 + fh + 8
  local nw = lx + INFO_W - nx - 4
  local ty = show_rack and (ly + 4) or (ly + 4 + math.floor((fh - th) / 2))
  local name_rect                                            -- where the parameter's name is: grab it to move the lane
  if tr and fxi then
    local _, fxname = reaper.TrackFX_GetFXName(tr, fxi, '')
    if show_rack then
      local rn, rname = rack_label(tr):match('^(%d+)%s+(.*)$')   -- the rack's number in a frame, then its name
      rn = rn or '0'
      local rw = ig.CalcTextSize(ctx, rn)
      ig.DrawList_AddRect(dl, nx - 3, ty - 1, nx + rw + 3, ty + th + 1, (rc.ink & 0xFFFFFF00) | 0xC0, 3, 0, 1)
      ig.DrawList_AddText(dl, nx, ty, rc.ink, rn)
      ig.DrawList_AddText(dl, nx + rw + 9, ty, rc.ink, fit_text(rname or '', nw - rw - 12))
      ty = ty + 3
      ty = ty + th + 1
      ig.DrawList_AddText(dl, nx, ty, (rc.ink & 0xFFFFFF00) | 0xC8, fit_text(clean_fx_name(fxname), nw))
      ty = ty + th + 3
    end
    local pnx, pnw = nx, nw
    if not show_rack then                                      -- the rack names are gone: its framed number stays, before the parameter name
      local rn = rack_label(tr):match('^(%d+)') or '0'
      local rw = ig.CalcTextSize(ctx, rn)
      ig.DrawList_AddRect(dl, nx - 3, ty - 1, nx + rw + 3, ty + th + 1, (rc.ink & 0xFFFFFF00) | 0xC0, 3, 0, 1)
      ig.DrawList_AddText(dl, nx, ty, rc.ink, rn)
      pnx, pnw = nx + rw + 9, nw - rw - 9
    end
    local pushed = push_bold(sect_font, SECT_FONT_SIZE)
    ig.DrawList_AddText(dl, pnx, ty, rc.ink, fit_text(l.pname, pnw))
    if pushed then ig.PopFont(ctx) end
    name_rect = { pnx, ty - 1, pnx + pnw, ty + th + 2 }
    if show_val then
      -- two boxes side by side: what the parameter has at the macro's position (Current), and what an empty lane gives (Default)
      local function two(n)                                   -- a text with every number kept to two decimals at most
        return (n:gsub('%-?%d+%.%d+', function(x) return ((('%.2f'):format(tonumber(x)):gsub('0+$', ''):gsub('%.$', ''))) end))
      end
      local v = perf_macro_lane_value(l, m.pos or 0)
      local c = l.vt
      local key = v and ('%.5f'):format(v) or 'now'
      if not c or c.key ~= key or FRAME - (c.f or -99) > 20 then
        local txt
        if v then txt = param_text_at(tr, fxi, l.idx, v)
        else local _, t2 = reaper.TrackFX_GetFormattedParamValue(tr, fxi, l.idx); txt = t2 or '' end
        c = { key = key, t = two(txt), f = FRAME }
        l.vt = c
      end
      local dkey = l.def and ('%.5f'):format(l.def) or 'none'
      local dc = l.dt
      if not dc or dc.key ~= dkey or FRAME - (dc.f or -99) > 20 then
        dc = { key = dkey, t = l.def and two(param_text_at(tr, fxi, l.idx, l.def)) or '-', f = FRAME }
        l.dt = dc
      end
      local by1 = ly + hh + 4 - bh - 4
      local hw = math.floor((nw - 4) / 2)
      local empty = #l.regions == 0 and #(l.events or {}) == 0
      local function box(x, cap, txt, alpha)
        ig.DrawList_AddRect(dl, x, by1, x + hw, by1 + bh, (rc.ink & 0xFFFFFF00) | 0x80, 3, 0, 1)
        local pb = push_bold(sect_font, 9)
        ig.DrawList_AddText(dl, x + 4, by1 + 1, (rc.ink & 0xFFFFFF00) | 0xA0, cap)
        if pb then ig.PopFont(ctx) end
        ig.DrawList_AddText(dl, x + 4, by1 + bh - th0 - 2, (rc.ink & 0xFFFFFF00) | alpha, fit_text(txt, hw - 8))
      end
      box(nx, 'Current', c.t, 0xE0)
      box(nx + hw + 4, 'Default', dc.t, empty and 0xE0 or 0x80)
      -- the default box is a field: drag it sideways to change the value (Shift: finer), double-click: the parameter as it is now
      ig.SetCursorScreenPos(ctx, nx + hw + 4, by1)
      ig.InvisibleButton(ctx, '##mdef' .. i, hw, bh)
      if ig.IsItemHovered(ctx) or ig.IsItemActive(ctx) then set_drag_cursor('h') end
      if ig.IsItemActive(ctx) then
        local dx = ig.GetMouseDelta(ctx)
        if dx ~= 0 then
          local fine = has_mod('shift')
          l.def = clamp((l.def or 0) + dx / (fine and 1000 or 150), 0, 1)
          l.last = nil; perf_macro_apply(m, true)
        end
      end
      if ig.IsItemDeactivated(ctx) then perf_save('Change a macro') end
      if ig.IsItemHovered(ctx) and ig.IsMouseDoubleClicked(ctx, 0) then
        l.def = reaper.TrackFX_GetParamNormalized(tr, fxi, l.idx)
        l.last = nil; perf_macro_apply(m, true); perf_save('Change a macro')
      end
      if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'The default value: what the parameter gets while the lane is empty (no region, no event). Drag sideways to change it (Shift: finer), double-click: the parameter as it is now. The handle at the left of the lane does the same.') end
    end
  else
    ig.DrawList_AddText(dl, nx, ty, 0xFF6060FF, fit_text(l.pname .. ': not there any more', nw))
  end
  -- what the parameter does where no region is: holds the nearest edge, or is left alone
  if show_hold then
    ig.SetCursorScreenPos(ctx, nx, show_val and (ly + hh + 4 - bh - 8 - fh) or (ly + lh - fh - 3))
    ig.SetNextItemWidth(ctx, nw)
    local now = (l.hold == 'none' and 'Outside: leave alone') or (l.hold == 'default' and 'Outside: default value') or 'Outside: hold the edge'
    if ig.BeginCombo(ctx, '##mhold' .. i, now) then
      if ig.Selectable(ctx, 'Go to the default value', l.hold == 'default') then l.hold = 'default'; l.last = nil; perf_macro_apply(m, true); perf_save('Change a macro') end
      if ig.Selectable(ctx, 'Hold the nearest edge', l.hold ~= 'none' and l.hold ~= 'default') then l.hold = 'edge'; l.last = nil; perf_macro_apply(m, true); perf_save('Change a macro') end
      if ig.Selectable(ctx, 'Leave the parameter alone', l.hold == 'none') then l.hold = 'none'; l.last = nil; perf_save('Change a macro') end
      ig.EndCombo(ctx)
    end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Where no region covers the control\'s position: the parameter goes to the lane\'s default value, holds the value of the nearest edge, or is left alone. (After an event, the event\'s value holds.)') end
  end
  -- (submitted after the check box, the trash and the combo: they keep their clicks)
  ig.SetCursorScreenPos(ctx, lx, ly)
  ig.InvisibleButton(ctx, '##minfo' .. i, INFO_W, hh + 4)
  if ig.IsItemClicked(ctx, 0) then
    PMAC.lane, PMAC.sel, PMAC.edit = i, nil, nil
    local imx, imy = ig.GetMousePos(ctx)
    if name_rect and imx >= name_rect[1] and imx <= name_rect[3] and imy >= name_rect[2] and imy <= name_rect[4] then PMAC.ldrag = { l = l } end
  end
  if PMAC.ldrag and PMAC.ldrag.l == l and ig.IsMouseDown(ctx, 0) then     -- the lane held by its name follows the pointer up and down
    set_drag_cursor('v')
    local _, dmy = ig.GetMousePos(ctx)
    local tgt = clamp(i + math.floor((dmy - ly) / (lh + 4)), 1, #m.lanes)
    if tgt ~= i then PMAC.lreorder = { from = i, to = tgt } end
  end

  ---- the graph
  local bg = rc.sec_bg
  local fx1, fx2 = gx - PADX, gx + gw + PADX                   -- the lane's frame
  ig.DrawList_AddRectFilled(dl, fx1, ly, fx2, ly + hh + 4, bg, 4)
  ig.DrawList_PushClipRect(dl, fx1, ly, fx2, ly + hh + 4, true)
  local gridc = (ink & 0xFFFFFF00) | 0x1C
  for q = 0, 4 do local y = math.floor(ly + PADY + q * 0.25 * gv) + 0.5; ig.DrawList_AddLine(dl, fx1, y, fx2, y, gridc, 1) end
  do                                                        -- the vertical grid: the ruler's steps
    local span = 1 / zx
    local step = 0.01
    for _, st in ipairs({ 0.01, 0.02, 0.05, 0.1, 0.2, 0.25, 0.5 }) do step = st; if st * zx * gw >= 56 then break end end
    local k = math.ceil(off / step - 1e-9)
    while k * step <= off + span + 1e-9 do
      local x = math.floor(px(k * step)) + 0.5
      ig.DrawList_AddLine(dl, x, ly, x, ly + hh + 4, gridc, 1)
      k = k + 1
    end
  end
  local lc = param_name_color(base, dark)
  do                                                         -- the values the limits keep out of reach: striped
    local lo_, hi_ = l.lo or 0, l.hi or 1
    local function stripes(y1, y2)
      if y2 - y1 < 1 then return end
      ig.DrawList_PushClipRect(dl, fx1, y1, fx2, y2, true)
      ig.DrawList_AddRectFilled(dl, fx1, y1, fx2, y2, (ink & 0xFFFFFF00) | 0x14)
      local h = y2 - y1
      local x = fx1 - h
      while x < fx2 do
        ig.DrawList_AddLine(dl, x, y2, x + h, y1, (ink & 0xFFFFFF00) | 0x40, 1)
        x = x + 7
      end
      ig.DrawList_PopClipRect(dl)
    end
    if hi_ < 1 - 1e-6 then stripes(ly + PADY - 1, ly + PADY + (1 - hi_) * gv) end
    if lo_ > 1e-6 then stripes(ly + PADY + (1 - lo_) * gv, ly + PADY + gv + 1) end
  end
  local editing = PMAC.edit and PMAC.edit.lane == i and PMAC.edit.i
  -- the regions: a box as high as the lane, its curve inside, a grip in the middle of each side, a handle at the start value and the end value
  local top, bot = ly + PADY, ly + PADY + gv
  for ri, r in ipairs(l.regions) do
    local sel = (selected and PMAC.sel and PMAC.sel.k == 'region' and PMAC.sel.i == ri) or (PMAC.msel and PMAC.msel[r] and true or false)
    local bx1, bx2 = px(r.a), px(r.b)
    ig.DrawList_AddRectFilled(dl, bx1, top, bx2, bot, (lc & 0xFFFFFF00) | (sel and 0x48 or 0x18), 3)
    if sel then                                              -- a glow around the selected region
      for g = 5, 1, -1 do
        ig.DrawList_AddRect(dl, bx1 - g, top - g, bx2 + g, bot + g, (lc & 0xFFFFFF00) | (0x14 + (6 - g) * 0x0C), 3 + g, 0, 2)
      end
    end
    ig.DrawList_AddRect(dl, bx1, top, bx2, bot, (lc & 0xFFFFFF00) | (sel and 0xFF or 0x90), 3, 0, sel and 3 or 1)
    ig.DrawList_AddRectFilled(dl, bx1, top, bx2, top + BAND_H, (lc & 0xFFFFFF00) | (sel and 0x60 or 0x38), 3)   -- the band to move it by
    if bx2 - bx1 > 26 then
      local cxm = math.floor((bx1 + bx2) / 2)
      for q = -1, 1 do ig.DrawList_AddLine(dl, cxm - 6, top + BAND_H / 2 + q * 3 + 0.5, cxm + 6, top + BAND_H / 2 + q * 3 + 0.5, (lc & 0xFFFFFF00) | 0xE0, 1) end
    end
    local n = math.max(8, math.min(96, math.floor((bx2 - bx1) / 3)))
    local prev
    for q = 0, n do
      local x = q / n
      local cx, cy = bx1 + x * (bx2 - bx1), vy(perf_macro_region_value(r, x))
      if prev then ig.DrawList_AddLine(dl, prev[1], prev[2], cx, cy, lc, 2) end
      prev = { cx, cy }
    end
    local gcol = (lc & 0xFFFFFF00) | (sel and 0xFF or 0xC0)
    local mym = (top + bot) / 2
    local gh = math.min(18, gv * 0.3)
    local gl, gr = bx1, bx2                                  -- the grips; three side by side where two regions touch
    local nxt = region_touching(l, r)
    if nxt then
      gr = bx2 - GRIP_GAP
      ig.DrawList_AddRectFilled(dl, bx2 - 2, mym - gh / 2, bx2 + 2, mym + gh / 2, (lc & 0xFFFFFF00) | 0xFF, 2)
    end
    for _, o in ipairs(l.regions) do if o ~= r and math.abs(o.b - r.a) < 1e-4 then gl = bx1 + GRIP_GAP end end
    ig.DrawList_AddRectFilled(dl, gl - 2, mym - gh / 2, gl + 2, mym + gh / 2, gcol, 2)
    ig.DrawList_AddRectFilled(dl, gr - 2, mym - gh / 2, gr + 2, mym + gh / 2, gcol, 2)
    for _, h in ipairs({ { bx1, perf_macro_region_value(r, 0) }, { bx2, perf_macro_region_value(r, 1) } }) do
      ig.DrawList_AddCircleFilled(dl, h[1], vy(h[2]), sel and 6 or 5, lc)
      ig.DrawList_AddCircle(dl, h[1], vy(h[2]), sel and 6 or 5, bg, 0, 1.5)
    end
    if editing == ri then                                    -- editing its curve: the points between the start and the end
      local cv = r.cv and curve_parse(r.cv)
      if cv and cv.kind == 'pts' then
        for q = 2, #cv.pts - 1 do
          local p = cv.pts[q]
          local isel = PMAC.edit and PMAC.edit.pt == q
          ig.DrawList_AddCircleFilled(dl, bx1 + p.x * (bx2 - bx1), vy(p.y), 4.5, isel and 0xFFD030FF or 0xFFFFFFFF)
          ig.DrawList_AddCircle(dl, bx1 + p.x * (bx2 - bx1), vy(p.y), isel and 5.5 or 4.5, 0x202020FF, 0, 1.5)
        end
      end
    end
  end
  -- the lane's value outside the regions (what the parameter does there: held, or after an event), as a thin line
  do
    local prev
    local x = gx
    while x <= gx + gw + 2 do
      local p = clamp(off + (x - gx) / (zx * gw), 0, 1)
      local inside = false
      for _, r in ipairs(l.regions) do if p >= r.a and p <= r.b then inside = true; break end end
      local v = (not inside) and perf_macro_lane_value(l, p) or nil
      local y = v and vy(v) or nil
      if prev and y then ig.DrawList_AddLine(dl, x - 2, prev, x, y, (lc & 0xFFFFFF00) | 0xA0, 1.5) end
      prev = y
      x = x + 2
    end
  end
  -- the events: a pole, a dot at its value, a flag with its name at the top (the handle to drag it along)
  local flags = {}
  for ei, e in ipairs(l.events or {}) do
    local x = px(e.x)
    local sel = selected and PMAC.sel and PMAC.sel.k == 'event' and PMAC.sel.i == ei
    local ec = sel and 0xFFE070FF or 0xFFB830FF
    ig.DrawList_AddLine(dl, x, ly + 1, x, ly + hh + 3, (ec & 0xFFFFFF00) | 0xA0, sel and 2 or 1)
    ig.DrawList_AddCircleFilled(dl, x, vy(e.v), 4, ec)
    local tw = ig.CalcTextSize(ctx, e.name)
    ig.DrawList_AddRectFilled(dl, x, ly + 1, x + tw + 8, ly + 1 + FLAG_H, ec, 2)
    ig.DrawList_AddText(dl, x + 4, ly + 1 + (FLAG_H - th) / 2, 0x101010FF, e.name)
    flags[ei] = { x, ly + 1, x + tw + 8, ly + 1 + FLAG_H }
  end
  if l.def then                                              -- the default value's handle, at the left of the lane
    local hy = vy(l.def)
    local empty = #l.regions == 0 and #(l.events or {}) == 0
    local hc = (lc & 0xFFFFFF00) | (empty and 0xFF or 0xA0)
    ig.DrawList_AddTriangleFilled(dl, fx1 + 1, hy - 6, fx1 + 1, hy + 6, gx - 2, hy, hc)
    ig.DrawList_AddTriangle(dl, fx1 + 1, hy - 6, fx1 + 1, hy + 6, gx - 2, hy, bg, 0.0 + 1)
  end
  do                                                         -- the area picked by dragging
    local rg = PMAC.range
    if rg and i >= rg.l1 and i <= rg.l2 then
      local x1, x2 = px(rg.a), px(rg.b)
      ig.DrawList_AddRectFilled(dl, x1, ly, x2, ly + hh + 4, 0xFFFFFF30)
      ig.DrawList_AddLine(dl, x1 + 0.5, ly, x1 + 0.5, ly + hh + 4, 0xFFFFFFC0, 1)
      ig.DrawList_AddLine(dl, x2 - 0.5, ly, x2 - 0.5, ly + hh + 4, 0xFFFFFFC0, 1)
    end
  end
  -- where the macro is now
  local ppx = px(m.pos or 0)
  if ppx >= gx - 0.5 and ppx <= gx + gw + 0.5 then ig.DrawList_AddLine(dl, ppx, ly, ppx, ly + hh + 4, 0xFF5050FF, 1.5) end
  ig.DrawList_PopClipRect(dl)
  ig.DrawList_AddRect(dl, fx1, ly, fx2, ly + hh + 4, selected and rc.ink or rc.border, 4, 0, selected and 2 or 1)
  if not l.on then                                           -- inactive: greyed out, the info box as well
    local wb = (ig.GetStyleColor(ctx, ig.Col_WindowBg()) & 0xFFFFFF00) | 0xB4
    ig.DrawList_AddRectFilled(dl, lx, ly, fx2, ly + hh + 4, wb, 4)
  end

  ---- the mouse on the graph: events (flag, dot), then a region's start and end values, its sides, its curve's points, its box, the lane
  ig.SetCursorScreenPos(ctx, fx1, ly)
  ig.InvisibleButton(ctx, '##mg' .. i, fx2 - fx1, hh + 4)
  local mx, my = ig.GetMousePos(ctx)
  local function pos_at(xx) return clamp(off + (xx - gx) / (zx * gw), 0, 1) end
  local function val_at(yy) return clamp(1 - (yy - top) / gv, 0, 1) end
  local function point_at(r)                                  -- a point of the curve being edited, between its ends, under the pointer
    local cv = r.cv and curve_parse(r.cv)
    if not (cv and cv.kind == 'pts') then return nil end
    local bx1, bx2 = px(r.a), px(r.b)
    for q = 2, #cv.pts - 1 do
      local p = cv.pts[q]
      if (mx - (bx1 + p.x * (bx2 - bx1))) ^ 2 + (my - vy(p.y)) ^ 2 < 64 then return q end
    end
  end
  local function find_hit(adding)                             -- what is under the pointer (adding: a click in an edited box adds a point)
    local hit
    if l.def and mx < gx - 1 and math.abs(my - vy(l.def)) <= 8 then hit = { k = 'def', i = 0, mode = 'def' } end
    do                                                        -- the red line (the macro's position): grab it anywhere along the lane
      local ppx = px(m.pos or 0)
      if not hit and ppx >= gx - 0.5 and ppx <= gx + gw + 0.5 and math.abs(mx - ppx) <= 3 then hit = { k = 'play', i = 0, mode = 'play' } end
    end
    for ei, e in ipairs(hit and {} or (l.events or {})) do
      local f = flags[ei]
      if mx >= f[1] and mx <= f[3] and my >= f[2] and my <= f[4] then hit = { k = 'event', i = ei, mode = 'x' }; break end
      if (mx - px(e.x)) ^ 2 + (my - vy(e.v)) ^ 2 <= 64 then hit = { k = 'event', i = ei, mode = 'v' }; break end
    end
    if not hit then
      for ri, r in ipairs(l.regions) do
        local bx1, bx2 = px(r.a), px(r.b)
        local nxt, noi = region_touching(l, r)
        local gl, gr = bx1, bx2
        if nxt then gr = bx2 - GRIP_GAP end
        for _, o in ipairs(l.regions) do if o ~= r and math.abs(o.b - r.a) < 1e-4 then gl = bx1 + GRIP_GAP end end
        if nxt and math.abs(mx - bx2) <= 3 and my >= top - 5 and my <= bot + 5 then hit = { k = 'region', i = ri, mode = 'both', o = noi }
        elseif (mx - bx1) ^ 2 + (my - vy(perf_macro_region_value(r, 0))) ^ 2 <= 80 then hit = { k = 'region', i = ri, mode = 'vs' }
        elseif (mx - bx2) ^ 2 + (my - vy(perf_macro_region_value(r, 1))) ^ 2 <= 80 then hit = { k = 'region', i = ri, mode = 've' }
        elseif editing == ri and point_at(r) then hit = { k = 'region', i = ri, mode = 'pt', q = point_at(r) }
        elseif math.abs(mx - gl) <= (gl ~= bx1 and 3 or 5) and my >= top - 5 and my <= bot + 5 then hit = { k = 'region', i = ri, mode = 'a' }
        elseif math.abs(mx - gr) <= (gr ~= bx2 and 3 or 5) and my >= top - 5 and my <= bot + 5 then hit = { k = 'region', i = ri, mode = 'b' }
        elseif mx >= bx1 and mx <= bx2 and my >= top and my <= bot then
          hit = { k = 'region', i = ri, mode = (my <= top + BAND_H) and 'move' or 'body' }
          if adding and editing == ri and hit.mode == 'body' then                     -- editing its points: a click in the box adds one there
            local xv = (mx - bx1) / math.max(1, bx2 - bx1)
            local at
            with_points(r, function(pts)
              for q = 2, #pts do if xv < pts[q].x then at = q; break end end
              if at and xv - pts[at - 1].x > 0.01 and pts[at].x - xv > 0.01 then
                table.insert(pts, at, { x = xv, y = val_at(my) })
              else at = nil end
            end)
            if at then hit.mode, hit.q = 'pt', at end
          end
        end
        if hit then break end
      end
    end
    return hit
  end
  -- the mouse cursor says how the handle under the pointer drags (or the one being dragged)
  if ig.IsItemHovered(ctx) or (PMAC.drag and PMAC.drag.lane == i and ig.IsItemActive(ctx)) then
    local h = (PMAC.drag and PMAC.drag.lane == i and ig.IsItemActive(ctx)) and PMAC.drag or find_hit(false)
    if h and h.mode then
      local md = h.mode
      if md ~= 'body' then set_drag_cursor((md == 'vs' or md == 've' or md == 'v' or md == 'def') and 'v' or ((md == 'pt' or md == 'move') and 'all' or 'h')) end
    end
  end
  if ig.IsItemActivated(ctx) then
    local prev_lane, prev_sel = PMAC.lane, PMAC.sel
    PMAC.lane = i
    local hit = find_hit(true)
    if hit and hit.k == 'region' and has_mod('ctrl') then                     -- Cmd: add the region to the picked ones, or take it out
      local ms = PMAC.msel or {}
      if next(ms) == nil and prev_sel and prev_sel.k == 'region' then
        local pr = m.lanes[prev_lane] and m.lanes[prev_lane].regions[prev_sel.i]
        if pr then ms[pr] = true end
      end
      local r = l.regions[hit.i]
      if ms[r] then ms[r] = nil else ms[r] = true end
      PMAC.msel, PMAC.range, PMAC.edit, PMAC.drag = ms, nil, nil, nil
      PMAC.sel = { k = 'region', i = hit.i }
      hit = false
    end
    local in_group = hit and hit.k == 'region' and PMAC.msel and PMAC.msel[l.regions[hit.i]]
    if hit ~= false and not (hit and hit.k == 'play') and not in_group then PMAC.msel = nil end
    if hit ~= false and not (hit and hit.k == 'play') then PMAC.range = nil end
    if hit == false then
      -- (done above)
    else
    if hit and hit.k == 'region' and editing ~= hit.i then PMAC.edit = nil end
    if not hit then PMAC.edit = nil end
    if hit and hit.k == 'play' then hit = { k = 'play', i = 0, mode = 'play' } end
    PMAC.sel = (hit and hit.k ~= 'def' and hit.k ~= 'play') and { k = hit.k, i = hit.i } or ((hit and hit.k == 'play') and PMAC.sel or nil)
    if hit and hit.k == 'def' then PMAC.edit = nil end
    if PMAC.edit then PMAC.edit.pt = (hit and hit.mode == 'pt') and hit.q or nil end
    if hit and hit.mode then
      local r = hit.k == 'region' and l.regions[hit.i]
      PMAC.drag = { lane = i, k = hit.k, i = hit.i, o = hit.o, orig = r and region_snap(r), orig2 = (hit.o and l.regions[hit.o]) and region_snap(l.regions[hit.o]) or nil, mode = hit.mode, q = hit.q, p0 = pos_at(mx), a0 = r and r.a, b0 = r and r.b }
      local md = hit.mode
      if md == 'body' then                                     -- the middle of a region: a click picks it, a drag picks an area
        PMAC.drag = { lane = i, k = 'range', mode = 'range', p0 = pos_at(mx), i0 = i, mx0 = mx }
      elseif md == 'move' then                                 -- the band: moves it (and the picked ones), from lane to lane too; Alt/Opt: moves a copy
        local list = in_group and msel_list(m) or { { l = l, r = l.regions[hit.i], k = i } }
        local grp, gset, dragged = {}, {}, l.regions[hit.i]
        for _, x in ipairs(list) do grp[#grp + 1] = { r = x.r, k0 = x.k, cl = x.l, snap = region_snap(x.r) }; gset[x.r] = true end
        if has_mod('alt') then
          local ms
          for _, g in ipairs(grp) do
            local c = { a = g.r.a, b = g.r.b, v0 = g.r.v0, v1 = g.r.v1, cv = g.r.cv }
            g.cl.regions[#g.cl.regions + 1] = c
            gset[g.r] = nil; gset[c] = true
            if g.r == dragged then dragged = c end
            if in_group then ms = ms or {}; ms[c] = true end
            g.r = c
          end
          if ms then PMAC.msel = ms end
          for q, r in ipairs(l.regions) do if r == dragged then PMAC.sel = { k = 'region', i = q } end end
        end
        PMAC.drag.group, PMAC.drag.gset, PMAC.drag.dr, PMAC.drag.last_dp, PMAC.drag.last_dl = grp, gset, dragged, 0, 0
      elseif in_group and (md == 'a' or md == 'b' or md == 'both' or md == 'vs' or md == 've') then
        -- several regions picked: the same drag goes to all of them (the middle grip: only to regions that share an edge)
        local grp, prs, dragged = {}, {}, nil
        for _, x in ipairs(msel_list(m)) do
          grp[#grp + 1] = { r = x.r, l = x.l, snap = region_snap(x.r) }
          local o = region_touching(x.l, x.r)
          if o and PMAC.msel[o] then prs[#prs + 1] = { r = x.r, o = o, s1 = region_snap(x.r), s2 = region_snap(o) } end
        end
        if md == 'both' and hit.o and l.regions[hit.o] then
          local a_, b_ = l.regions[hit.i], l.regions[hit.o]
          for _, pr in ipairs(prs) do if pr.r == a_ and pr.o == b_ then dragged = true end end
          if not dragged then prs[#prs + 1] = { r = a_, o = b_, s1 = region_snap(a_), s2 = region_snap(b_) } end
        end
        PMAC.drag.group, PMAC.drag.pairs, PMAC.drag.vstart = grp, prs, val_at(my)
      end
    elseif not hit then                                        -- nothing under the pointer: dragging picks an area
      PMAC.drag = { lane = i, k = 'range', mode = 'range', p0 = pos_at(mx), i0 = i, mx0 = mx, empty = true }
    else
      PMAC.drag = nil
    end
    end
  end
  -- a double click on a region: its curve is edited (another region selected, or the lane: it stops)
  if ig.IsItemHovered(ctx) and ig.IsMouseDoubleClicked(ctx, 0) and PMAC.sel and PMAC.sel.k == 'region' and selected then
    PMAC.edit = { lane = i, i = PMAC.sel.i }
  end
  -- a double click on an empty place of the lane: all of its regions are picked (move them together, delete them...)
  if ig.IsItemHovered(ctx) and ig.IsMouseDoubleClicked(ctx, 0) and #l.regions > 0 and not PMAC.sel and not find_hit(false) then
    local ms = {}
    for _, r in ipairs(l.regions) do ms[r] = true end
    PMAC.msel, PMAC.range, PMAC.edit, PMAC.drag, PMAC.lane = ms, nil, nil, nil, i
    PMAC.sel = { k = 'region', i = 1 }
  end
  local d = PMAC.drag
  if d and d.lane == i and ig.IsItemActive(ctx) then
    local p, v = pos_at(mx), val_at(my)
    if d.k == 'range' then
      if PMAC.range or math.abs(mx - d.mx0) >= 3 then
        local cur = clamp(i + math.floor((my - ly) / (lh + 4)), 1, #m.lanes)
        PMAC.range = { a = math.min(d.p0, p), b = math.max(d.p0, p), l1 = math.min(d.i0, cur), l2 = math.max(d.i0, cur) }
        PMAC.sel, PMAC.edit, PMAC.msel = nil, nil, nil
      end
    elseif d.k == 'play' then m.pos = p; PERF_MACRO_DIRTY = reaper.time_precise()
    elseif d.k == 'def' then l.def = v; l.last = nil
    elseif d.k == 'event' then
      local e = l.events[d.i]
      if e then if d.mode == 'x' then e.x = p else e.v = v end end
    elseif d.mode == 'move' and d.group then                   -- the band: all picked regions together, to other lanes where there is room
      local dp = p - d.p0
      local dl = clamp(i + math.floor((my - ly) / (lh + 4)), 1, #m.lanes) - d.lane
      local function place(dpx, dlx)
        for _, g in ipairs(d.group) do
          local tl = m.lanes[g.k0 + dlx]
          if not tl then return false end
          local na, nb = g.snap.a + dpx, g.snap.b + dpx
          if na < -1e-9 or nb > 1 + 1e-9 then return false end
          for _, o in ipairs(tl.regions) do
            if not d.gset[o] and o.a < nb - 1e-9 and o.b > na + 1e-9 then return false end
          end
        end
        for _, g in ipairs(d.group) do
          local tl = m.lanes[g.k0 + dlx]
          if tl ~= g.cl then
            for q, o in ipairs(g.cl.regions) do if o == g.r then table.remove(g.cl.regions, q); break end end
            tl.regions[#tl.regions + 1] = g.r
            g.cl = tl
          end
          g.r.a, g.r.b = g.snap.a + dpx, g.snap.b + dpx
        end
        return true
      end
      local ok = place(dp, dl)
      if not ok then                                           -- stop against the neighbours (in the lanes it would go to)
        local lo_d, hi_d = -1, 1
        for _, g in ipairs(d.group) do
          local tl = m.lanes[g.k0 + dl]
          if tl then
            local lo, hi = 0, 1
            for _, o in ipairs(tl.regions) do
              if not d.gset[o] then
                if o.b <= g.snap.a + 1e-9 then lo = math.max(lo, o.b) end
                if o.a >= g.snap.b - 1e-9 then hi = math.min(hi, o.a) end
              end
            end
            lo_d = math.max(lo_d, lo - g.snap.a); hi_d = math.min(hi_d, hi - g.snap.b)
          end
        end
        if lo_d <= 0 and hi_d >= 0 then ok = place(clamp(dp, lo_d, hi_d), dl); if ok then dp = clamp(dp, lo_d, hi_d) end end
      end
      if ok then d.last_dp, d.last_dl = dp, dl end
      for k2, lane in ipairs(m.lanes) do                       -- (the dragged one is selected, in whichever lane it is now)
        for q, o in ipairs(lane.regions) do if o == d.dr then PMAC.lane, PMAC.sel = k2, { k = 'region', i = q } end end
      end
    elseif d.group and d.mode ~= 'pt' then
      local dp, dv = p - d.p0, v - d.vstart
      local md = d.mode
      local alt = has_mod('alt')
      if false then
      elseif md == 'a' or md == 'b' then                       -- the same grip on every one (Alt: crop the curves)
        for _, g in ipairs(d.group) do
          local lo, hi = region_limits(g.l, g.r)
          region_set(g.r, g.snap)
          if md == 'a' then
            local na = clamp(g.snap.a + dp, lo, g.snap.b - 0.002)
            if alt then region_set(g.r, region_crop(g.snap, na, g.snap.b)) else g.r.a = na end
          else
            local nb = clamp(g.snap.b + dp, g.snap.a + 0.002, hi)
            if alt then region_set(g.r, region_crop(g.snap, g.snap.a, nb)) else g.r.b = nb end
          end
        end
      elseif md == 'vs' or md == 've' then                     -- the same value handle on every one
        for _, g in ipairs(d.group) do
          region_set(g.r, g.snap)
          set_end_value(g.r, md == 'vs' and 1 or 2, clamp((md == 'vs' and g.snap.v0 or g.snap.v1) + dv, 0, 1))
        end
      elseif md == 'both' then                                 -- only where two picked regions share an edge
        for _, pr in ipairs(d.pairs) do
          local np = clamp(pr.s1.b + dp, pr.s1.a + 0.002, pr.s2.b - 0.002)
          region_set(pr.r, pr.s1); region_set(pr.o, pr.s2)
          if np < pr.s1.b then region_set(pr.r, region_crop(pr.s1, pr.s1.a, np)); pr.o.a = np
          else pr.r.b = np; region_set(pr.o, region_crop(pr.s2, np, pr.s2.b)) end
        end
      end
    else
      local r = l.regions[d.i]
      if r then
        local lo, hi = region_limits(l, r)
        local og = d.orig
        if og and (d.mode == 'a' or d.mode == 'b') then        -- (from the region as it was when the drag began; Alt: crop the curve, else stretch it)
          region_set(r, og)
          if d.mode == 'a' then
            local na = clamp(p, lo, og.b - 0.002)
            if has_mod('alt') then region_set(r, region_crop(og, na, og.b)) else r.a = na end
          else
            local nb = clamp(p, og.a + 0.002, hi)
            if has_mod('alt') then region_set(r, region_crop(og, og.a, nb)) else r.b = nb end
          end
        elseif d.mode == 'a' then r.a = clamp(p, lo, r.b - 0.002)
        elseif d.mode == 'b' then r.b = clamp(p, r.a + 0.002, hi)
        elseif d.mode == 'both' then                           -- the end of this region and the start of the next, together
          local o = l.regions[d.o]
          local og, og2 = d.orig, d.orig2
          if o and og and og2 then                             -- the one that gets shorter is cropped, the other one stretched
            local np = clamp(p, og.a + 0.002, og2.b - 0.002)
            region_set(r, og); region_set(o, og2)
            if np < og.b then region_set(r, region_crop(og, og.a, np)); o.a = np
            else r.b = np; region_set(o, region_crop(og2, np, og2.b)) end
          end
        elseif d.mode == 'vs' then set_end_value(r, 1, v)
        elseif d.mode == 've' then set_end_value(r, 2, v)
        elseif d.mode == 'pt' then
          with_points(r, function(pts)
            local pt = pts[d.q]
            if not pt then return end
            if d.q > 1 and d.q < #pts then
              local xv = clamp((mx - px(r.a)) / math.max(1, px(r.b) - px(r.a)), 0, 1)
              pt.x = clamp(xv, pts[d.q - 1].x + 0.01, pts[d.q + 1].x - 0.01)
            end
            pt.y = v
          end)
        end
      end
    end
    perf_macro_apply(m, true)
  end
  if d and d.lane == i and ig.IsItemDeactivated(ctx) then
    PMAC.drag = nil
    if d.k ~= 'range' then perf_save('Change a macro')
    elseif d.empty and not PMAC.range then                     -- a single click on an empty place: the playhead goes there
      m.pos = d.p0
      perf_macro_apply(m)
      PERF_MACRO_DIRTY = reaper.time_precise()
    end
  end
  -- right-click: an event's flag (its name), a curve point being edited (remove it), a region being edited (the curve menu)
  if ig.IsItemClicked(ctx, 1) then
    local done = false
    local rg = PMAC.range
    if rg and i >= rg.l1 and i <= rg.l2 and mx >= px(rg.a) and mx <= px(rg.b) then
      done = true
      ig.OpenPopup(ctx, '##mrange' .. i)
    end
    for ei, f in ipairs(flags) do
      if mx >= f[1] and mx <= f[3] and my >= f[2] and my <= f[4] then
        done = true
        PMAC.lane, PMAC.sel, PMAC.edit = i, { k = 'event', i = ei }, nil
        ig.OpenPopup(ctx, '##mctx' .. i)
      end
    end
    if not done and editing then
      local r = l.regions[editing]
      local q = r and point_at(r)
      if q then
        done = true
        PMAC.edit.pt = q
        ig.OpenPopup(ctx, '##mptm' .. i)
      elseif r and mx >= px(r.a) and mx <= px(r.b) then
        done = true
        ig.OpenPopup(ctx, '##mcvm' .. i)
      end
    end
    if not done then                                          -- a region, or the lane: the copy, cut, paste menu
      PMAC.lane, PMAC.sel = i, nil
      for ri, r in ipairs(l.regions) do
        if mx >= px(r.a) and mx <= px(r.b) then PMAC.sel, PMAC.edit = { k = 'region', i = ri }, nil end
      end
      ig.OpenPopup(ctx, '##mctx' .. i)
    end
  end
  if ig.BeginPopup(ctx, '##mrange' .. i) then
    local has = #range_regions(m) > 0
    if ig.MenuItem(ctx, 'Split region at selection', nil, false, has) then range_split(m) end
    if ig.MenuItem(ctx, 'Copy region from selection', nil, false, has) then range_copy(m) end
    ig.Separator(ctx)
    if ig.MenuItem(ctx, 'Delete selection') then delete_selection(m) end
    ig.EndPopup(ctx)
  end
  if ig.BeginPopup(ctx, '##mctx' .. i) then
    local sel = PMAC.lane == i and PMAC.sel or nil
    local it = macro_item(l, sel)
    if it then
      if ig.MenuItem(ctx, 'Copy') then macro_copy(m, l, sel, false) end
      if ig.MenuItem(ctx, 'Cut') then macro_copy(m, l, sel, true) end
    end
    if ig.MenuItem(ctx, 'Paste', nil, false, PMAC_CLIP ~= nil) then macro_paste(m, l) end
    if it then
      ig.Separator(ctx)
      if sel.k == 'event' and ig.MenuItem(ctx, 'Rename...') then macro_rename_event(it) end
      if sel.k == 'region' then                                -- two regions, cut where the red line is (the curve keeps its shape)
        local pos = m.pos or 0
        local can = pos > it.a + 0.002 and pos < it.b - 0.002
        if ig.MenuItem(ctx, 'Split region at playhead', nil, false, can) then
          local k = sel.i
          local left, right = region_piece(it, it.a, pos), region_piece(it, pos, it.b)
          l.regions[k] = left
          table.insert(l.regions, k + 1, right)
          PMAC.sel, PMAC.edit = { k = 'region', i = k }, nil
          perf_macro_apply(m, true)
          perf_save('Change a macro')
        end
        ig.Separator(ctx)
      end
      if ig.MenuItem(ctx, 'Delete') then delete_selection(m) end
    end
    ig.EndPopup(ctx)
  end
  if ig.BeginPopup(ctx, '##mptm' .. i) then
    local r = editing and l.regions[editing]
    if r and PMAC.edit and PMAC.edit.pt then point_menu(m, r, PMAC.edit.pt) end
    ig.EndPopup(ctx)
  end
  if ig.BeginPopup(ctx, '##mcvm' .. i) then
    local r = editing and l.regions[editing]
    if r then curve_menu(r); perf_macro_apply(m, true) end
    ig.EndPopup(ctx)
  end
  if ig.IsItemHovered(ctx) then
    for ei, f in ipairs(flags) do
      if mx >= f[1] and mx <= f[3] and my >= f[2] and my <= f[4] then ig.SetTooltip(ctx, 'Drag to move the event. Right-click: rename it.') end
    end
    if editing then ig.SetTooltip(ctx, 'Editing the curve: click in the box to add a point, drag a point, right-click a point for its type and delete, right-click in the box for the curve menu. The big dots are the start and the end values.') end
  end
  -- (last: it has an item of its own, and the graph's mouse handling above reads the item before it)
  do                                                         -- the section at the end of the lane: two handles, dragged up and down, set its limits
    local sx1, sx2 = fx2 + 4, fx2 + 4 + LIM_W
    local ccx = (sx1 + sx2) / 2
    local lo_, hi_ = l.lo or 0, l.hi or 1
    ig.DrawList_AddRectFilled(dl, sx1, ly, sx2, ly + hh + 4, bg, 4)
    ig.DrawList_AddLine(dl, ccx, top, ccx, bot, (lc & 0xFFFFFF00) | 0x50, 1)
    ig.DrawList_AddRectFilled(dl, ccx - 3, vy(hi_), ccx + 3, vy(lo_), (lc & 0xFFFFFF00) | 0x60, 2)
    for _, hy in ipairs({ vy(hi_), vy(lo_) }) do
      ig.DrawList_AddRectFilled(dl, sx1 + 5, hy - 2, sx2 - 5, hy + 2, lc, 2)
      ig.DrawList_AddRect(dl, sx1 + 5, hy - 2, sx2 - 5, hy + 2, bg, 2, 0, 1)
    end
    ig.DrawList_AddRect(dl, sx1, ly, sx2, ly + hh + 4, selected and rc.ink or rc.border, 4, 0, selected and 2 or 1)
    ig.SetCursorScreenPos(ctx, sx1, ly)
    ig.InvisibleButton(ctx, '##mlim' .. i, LIM_W, hh + 4)
    local _, lmy = ig.GetMousePos(ctx)
    if ig.IsItemActivated(ctx) then
      PMAC.lane = i
      PMAC.limit = { lane = i, which = math.abs(lmy - vy(hi_)) <= math.abs(lmy - vy(lo_)) and 'hi' or 'lo', snap = lane_limit_snap(l) }
    end
    if ig.IsItemHovered(ctx) or ig.IsItemActive(ctx) then
      set_drag_cursor('v')
      if ig.IsItemHovered(ctx) and not ig.IsItemActive(ctx) then
        ig.SetTooltip(ctx, ('Limits of the lane: %d %% to %d %%. Drag a handle up or down: the values never go past them.'):format(math.floor(lo_ * 100 + 0.5), math.floor(hi_ * 100 + 0.5)))
      end
    end
    local ld = PMAC.limit
    if ld and ld.lane == i and ig.IsItemActive(ctx) then
      local v = val_at(lmy)
      if ld.which == 'hi' then l.hi = clamp(v, (l.lo or 0) + 0.01, 1) else l.lo = clamp(v, 0, (l.hi or 1) - 0.01) end
      lane_apply_limits(l, ld.snap)
      l.last = nil; perf_macro_apply(m, true)
    end
    if ld and ld.lane == i and ig.IsItemDeactivated(ctx) then PMAC.limit = nil; perf_save('Change a macro') end
  end
end

-- the scroll bar across the lanes: the thumb is the part of the travel in view
local function draw_hscroll(gx, y, gw, ink)
  local dl = ig.GetWindowDrawList(ctx)
  local zx = PMAC.zx
  ig.DrawList_AddRectFilled(dl, gx, y, gx + gw, y + SB_H, (ink & 0xFFFFFF00) | 0x14, 4)
  if zx <= 1.0001 then return end                               -- all of the travel is in view: nothing to scroll
  local tw = gw / zx
  ig.SetCursorScreenPos(ctx, gx, y)
  ig.InvisibleButton(ctx, '##mhs', gw, SB_H)
  if zx > 1.0001 and (ig.IsItemHovered(ctx) or ig.IsItemActive(ctx)) then set_drag_cursor('h') end
  if zx > 1.0001 and ig.IsItemActive(ctx) then
    local mx = ig.GetMousePos(ctx)
    PMAC.off = clamp((mx - gx - tw / 2) / gw, 0, 1 - 1 / zx)
  end
  local tx = gx + PMAC.off * gw
  ig.DrawList_AddRectFilled(dl, tx, y + 1, tx + tw, y + SB_H - 1, (ink & 0xFFFFFF00) | ((ig.IsItemHovered(ctx) or ig.IsItemActive(ctx)) and 0x80 or 0x55), 4)
end

local function selected_lane(m) return m.lanes[PMAC.lane] end

-- the toolbar under the lanes: events, regions, delete, reverse (left); the two zooms (right)
-- the floating toolbar of the selected region (trash, reverse) or event (trash): right above it, or below it near the top of the view
-- (never over the ruler). Submitted BEFORE the lanes (the first item under the pointer wins the click) and drawn on top of them
-- (float_paint, after the lanes).
-- the room for a new region at the macro's position: where it would end, and whether it fits
local function region_room(l, pos)
  local rend, rok = 1, true
  for _, r in ipairs(l.regions) do
    if pos > r.a - 1e-9 and pos < r.b - 1e-9 then rok = false end
    if r.a > pos + 1e-9 then rend = math.min(rend, r.a) end
  end
  for _, e in ipairs(l.events or {}) do if e.x > pos + 1e-9 then rend = math.min(rend, e.x) end end
  if rend - pos < 0.005 then rok = false end
  return rend, rok
end

local function float_begin(m, i, l, lane_top, lh, gx, gw)
  local sel = PMAC.sel
  local rg = PMAC.range
  local ranged = rg and rg.l1 == i                              -- an area is picked: the toolbar sits above it
  if not (l and (PMAC.lane == i or ranged)) then return end
  if ranged then sel = nil end
  local pos = m.pos or 0
  local item = sel and ((sel.k == 'region' and l.regions[sel.i]) or (sel.k == 'event' and l.events and l.events[sel.i]))
  if not item then sel = nil end
  local function px(p) return gx + (p - PMAC.off) * PMAC.zx * gw end
  local x1, x2
  if sel then
    local a, b
    if sel.k == 'region' then a, b = item.a, item.b else a, b = item.x, item.x end
    x1, x2 = px(a), px(b)
    if x2 < gx or x1 > gx + gw then return end
  else
    x1 = clamp(px(pos), gx, gx + gw); x2 = x1                 -- nothing selected: at the macro's position
  end
  if ranged then x1, x2 = px(rg.a), px(rg.b); if x2 < gx or x1 > gx + gw then return end end
  local fh = math.floor(ig.GetFrameHeight(ctx))
  local nms = ranged and 0 or #msel_list(m)
  local editing = sel and PMAC.edit and PMAC.edit.lane == i and PMAC.edit.i == sel.i
  local rend, rok = region_room(l, pos)
  rend = math.min(rend, pos + 0.1)                              -- a new region is 10 % long at most
  local btns = {
    { 'region', rok and 'Add a region in this lane: from the macro\'s position to the end of the travel, or to the next region or event.'
                or 'Put the macro\'s position (the red line) where the region starts: not inside another region, and not at the end.', false, rok },
    { 'event', 'Add an event in this lane, at the macro\'s position: the value changes at once when the control passes it.', false, true },
    { 'copy', 'Copy the ' .. (sel and sel.k or 'region or event') .. ' (select one first)', false, sel ~= nil, sep = true },
    { 'cut', 'Cut the ' .. (sel and sel.k or 'region or event') .. ' (select one first)', false, sel ~= nil },
    { 'paste', PMAC_CLIP and ('Paste the copied ' .. PMAC_CLIP.k .. ' in this lane, at the macro\'s position.') or 'Copy or cut a region or an event first.', false, PMAC_CLIP ~= nil } }
  if ranged then
    btns = { { 'copy', 'Copy the regions in the selection (the parts inside it)', false, #range_regions(m) > 0 },
             { 'cut', 'Cut the regions in the selection (copy them, then take the area out)', false, #range_regions(m) > 0 },
             { 'paste', PMAC_CLIP and 'Paste what was copied or cut, at the macro\'s position.' or 'Copy or cut a region or an event first.', false, PMAC_CLIP ~= nil },
             { 'trash', 'Delete the selection: the area is taken out, regions cut around it', false, true, sep = true } }
  elseif nms > 1 then
    local ms1 = msel_list(m)
    local one = true
    for _, x in ipairs(ms1) do if x.l ~= ms1[1].l then one = false end end
    local why = one and '' or ' (only when the picked regions are all in one lane)'
    btns = { { 'copy', ('Copy the %d picked regions'):format(nms) .. why, false, one }, { 'cut', ('Cut the %d picked regions'):format(nms) .. why, false, one },
             { 'paste', PMAC_CLIP and 'Paste what was copied or cut, at the macro\'s position.' or 'Copy or cut a region or an event first.', false, PMAC_CLIP ~= nil },
             { 'trash', ('Delete the %d selected regions'):format(nms), false, true, sep = true } }
  elseif sel and sel.k == 'region' then
    local cvp = item.cv and curve_parse(item.cv)
    local q = editing and PMAC.edit.pt
    local haspt = editing and cvp and cvp.kind == 'pts'
    local lo, hi = region_limits(l, item)
    for _, e in ipairs(l.events or {}) do
      if e.x <= item.a + 1e-9 then lo = math.max(lo, e.x) end
      if e.x >= item.b - 1e-9 then hi = math.min(hi, e.x) end
    end
    btns[#btns + 1] = { 'extend', 'Extend the region both ways to fill the voids: up to the neighbouring regions or events, or the ends of the travel.', false,
                        lo < item.a - 1e-6 or hi > item.b + 1e-6, sep = true }
    btns[#btns + 1] = { 'pencil', editing and 'Stop editing the curve' or 'Edit the curve: points, and the curve menu on a right-click', editing, true, sep = true }
    if haspt then
      btns[#btns + 1] = { 'ptdel', 'Delete the selected point (click a point first; the ends stay)', false, q ~= nil and q > 1 and q < #cvp.pts }
      btns[#btns + 1] = { 'ptmode', 'The selected point: angle, smooth or asymmetrical, and delete (click a point first; right-click a point does the same)', false, q ~= nil }
    end
    btns[#btns + 1] = { 'curve', 'The curve: linear, ease in, ease out, S curve, all points angle or smooth', false, true }
    btns[#btns + 1] = { 'rev', 'Reverse the region: its curve goes the other way along the travel.', false, true }
    btns[#btns + 1] = { 'trash', 'Delete the region', false, true, sep = true }
  elseif sel then
    btns[#btns + 1] = { 'trash', 'Delete the event', false, true, sep = true }
  end
  local pad, gap, sepw = 4, 3, 6
  local w = 2 * pad - gap
  for _, b in ipairs(btns) do if b[4] == nil then b[4] = true end; w = w + fh + gap + (b.sep and sepw or 0) end
  local h = fh + 2 * pad
  local mid = (math.max(x1, gx) + math.min(x2, gx + gw)) / 2
  local x = math.floor(clamp(mid - w / 2, gx, gx + gw - w))
  local wx, wy = ig.GetWindowPos(ctx)
  local ww, wh = ig.GetWindowSize(ctx)
  local y = lane_top - h - 4
  if y < wy then
    y = lane_top + lh + 4
    if y + h > wy + wh then y = lane_top + 4 end
  end
  y = math.floor(y)
  local clicked
  local bx = x + pad
  for _, b in ipairs(btns) do
    if b.sep then bx = bx + sepw end
    ig.SetCursorScreenPos(ctx, bx, y + pad)
    ig.InvisibleButton(ctx, '##f' .. b[1], fh, fh)
    b.x, b.hov = bx, ig.IsItemHovered(ctx, ig.HoveredFlags_AllowWhenDisabled())
    if ig.IsItemClicked(ctx, 0) and b[4] then clicked = b[1] end
    bx = bx + fh + gap
  end
  PMAC.fl = { x = x, y = y, w = w, h = h, pad = pad, fh = fh, btns = btns }
  if clicked == 'curve' then ig.OpenPopup(ctx, '##fcurve') end
  if clicked == 'ptmode' then ig.OpenPopup(ctx, '##fptm') end
  if ig.BeginPopup(ctx, '##fcurve') then
    if sel and sel.k == 'region' and l.regions[sel.i] then curve_menu(l.regions[sel.i]); perf_macro_apply(m, true) end
    ig.EndPopup(ctx)
  end
  if ig.BeginPopup(ctx, '##fptm') then
    if sel and sel.k == 'region' and l.regions[sel.i] and PMAC.edit and PMAC.edit.pt then point_menu(m, l.regions[sel.i], PMAC.edit.pt) end
    ig.EndPopup(ctx)
  end
  if clicked == 'region' then
    l.regions[#l.regions + 1] = perf_macro_new_region(pos, rend, 0, 1)
    PMAC.sel, PMAC.edit = { k = 'region', i = #l.regions }, nil
    perf_macro_apply(m, true)
    perf_save('Change a macro')
  elseif clicked == 'event' then
    local v = perf_macro_lane_value(l, pos)
    if v == nil then
      local tr = perf_track(l.tr); local fxi = tr and fx_guid_map(tr)[l.fx]
      v = fxi and reaper.TrackFX_GetParamNormalized(tr, fxi, l.idx) or 0
    end
    l.events = l.events or {}
    local n = #l.events + 1
    l.events[n] = { x = pos, v = v, name = 'E' .. n }
    PMAC.sel, PMAC.edit = { k = 'event', i = n }, nil
    perf_macro_apply(m, true)
    perf_save('Change a macro')
  elseif clicked == 'paste' then macro_paste(m, l)
  elseif clicked == 'extend' then
    local lo, hi = region_limits(l, item)
    for _, e in ipairs(l.events or {}) do
      if e.x <= item.a + 1e-9 then lo = math.max(lo, e.x) end
      if e.x >= item.b - 1e-9 then hi = math.min(hi, e.x) end
    end
    item.a, item.b = lo, hi
    perf_macro_apply(m, true)
    perf_save('Change a macro')
  elseif clicked == 'copy' then if ranged then range_copy(m) else macro_copy(m, l, sel, false) end
  elseif clicked == 'cut' then if ranged then range_cut(m) else macro_copy(m, l, sel, true) end
  elseif clicked == 'trash' then delete_selection(m); PMAC.fl = nil
  elseif clicked == 'pencil' then PMAC.edit = (not editing) and { lane = i, i = sel.i } or nil
  elseif clicked == 'ptdel' then
    local q = PMAC.edit.pt
    with_points(item, function(pts) table.remove(pts, q) end)
    PMAC.edit.pt = nil
    perf_macro_apply(m, true)
    perf_save('Change a macro')
  elseif clicked == 'rev' then
    reverse_region(item)
    perf_macro_apply(m, true)
    perf_save('Change a macro')
  end
end

-- ... and painted after the lanes, on top of them
local function float_paint()
  local f = PMAC.fl
  if not f then return end
  local dl = ig.GetWindowDrawList(ctx)
  local ink = ig.GetStyleColor(ctx, ig.Col_Text())
  ig.DrawList_AddRectFilled(dl, f.x, f.y, f.x + f.w, f.y + f.h, (ig.GetStyleColor(ctx, ig.Col_WindowBg()) & 0xFFFFFF00) | 0xF0, 6)
  ig.DrawList_AddRect(dl, f.x, f.y, f.x + f.w, f.y + f.h, (ink & 0xFFFFFF00) | 0x70, 6, 0, 1)
  for _, b in ipairs(f.btns) do
    local by = f.y + f.pad
    if b.sep and b.x > f.x + f.pad + 1 then ig.DrawList_AddLine(dl, b.x - 5.5, by + 3, b.x - 5.5, by + f.fh - 3, (ink & 0xFFFFFF00) | 0x50, 1) end
    if b[1] == 'rev' then paint_return_arrow(dl, b.x, by, f.fh, false, b.hov, false)
    else draw_icon(dl, b.x, by, f.fh, b[1], b[4], b.hov, false, b[3]) end
    if b.hov and not ig.IsPopupOpen(ctx, '##fcurve') and not ig.IsPopupOpen(ctx, '##fptm') then ig.SetTooltip(ctx, b[2]) end
  end
end

local function draw_toolbar(m, aw)
  -- the parameters button, at the left
  local bl = PMAC.tree and 'Hide the parameters' or 'Add parameters...'
  if ig.Button(ctx, bl) then PMAC.tree = not PMAC.tree end
  if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Show the racks: tick parameters to give the macro a lane each.') end
  ig.SameLine(ctx)

  -- the zooms, at the right
  local zw = 110
  local lw = ig.CalcTextSize(ctx, 'Horizontal') + ig.CalcTextSize(ctx, 'Vertical') + 2 * zw + 40
  ig.SameLine(ctx)
  ig.SetCursorPosX(ctx, math.max(ig.GetCursorPosX(ctx) + 12, aw - lw))
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, 'Horizontal')
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, zw)
  local flag = ig.SliderFlags_Logarithmic and ig.SliderFlags_Logarithmic() or 0
  local rz, nz = ig.SliderDouble(ctx, '##mzx', PMAC.zx, 1, 40, '%.1fx', flag)
  if rz then
    local centre = PMAC.off + 0.5 / PMAC.zx
    PMAC.zx = nz
    PMAC.off = clamp(centre - 0.5 / nz, 0, math.max(0, 1 - 1 / nz))
  end
  if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Zoom across the control\'s travel') end
  ig.SameLine(ctx)
  ig.Text(ctx, 'Vertical')
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, zw)
  local ry, ny = ig.SliderDouble(ctx, '##mzy', PMAC.zy, 0.3, 4, '%.1fx')
  if ry then PMAC.zy = ny end
  if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Make the lanes taller or shorter (the info box shows less when they get short)') end
end

-- the frames of the editor's top and bottom sections: roomier than the inspector's groups, on a neutral grey background. The background
-- is drawn first, with the height the frame had last frame.
local MFRAME = {}
local function mframe_begin(key)
  local x, y = ig.GetCursorScreenPos(ctx)
  local w = ig.GetContentRegionAvail(ctx)
  MFRAME[#MFRAME + 1] = { key = key, x = x, y = y, w = w }
  local h = PMAC.fh and PMAC.fh[key]
  local mc = perf_macro_find(PMAC.id)                         -- (the macro's color tints the background)
  local rgb = mc and perf_macro_rgb(mc) or 0x808080
  if h then ig.DrawList_AddRectFilled(ig.GetWindowDrawList(ctx), x, y, x + w, y + h, (rgb << 8) | (S.daylight and 0x30 or 0x3C), 5) end
  ig.Dummy(ctx, 1, 4)
  ig.BeginGroup(ctx)
  ig.Indent(ctx, 12)
end

local function mframe_end()
  local f = table.remove(MFRAME)
  if not f then return end
  ig.Unindent(ctx, 12)
  ig.EndGroup(ctx)
  ig.Dummy(ctx, 1, 4)
  local _, y2 = ig.GetItemRectMax(ctx)
  PMAC.fh = PMAC.fh or {}
  PMAC.fh[f.key] = y2 - f.y
  local mcc = perf_macro_find(PMAC.id)
  ig.DrawList_AddRect(ig.GetWindowDrawList(ctx), f.x + 0.5, f.y, f.x + f.w - 0.5, y2, ((mcc and perf_macro_rgb(mcc) or 0x808080) << 8) | 0xB0, 5, 0, 1)
  if f.key == 'top' then
    local m = perf_macro_find(PMAC.id)
    if m then ig.DrawList_AddRectFilled(ig.GetWindowDrawList(ctx), f.x + 1, f.y + 3, f.x + 6, y2 - 3, perf_macro_rgba(m), 2) end
  end
  ig.Dummy(ctx, 0, 2)
end

function draw_perf_macro()
  -- the parameters follow their macros when a project opens (once), and a position turned by a control is saved a moment later
  if PERF_MACRO_APPLY then
    PERF_MACRO_APPLY = nil
    for _, m in ipairs(PERF_MACROS) do perf_macro_apply(m, true) end
  end
  if PERF_MACRO_DIRTY and not ig.IsMouseDown(ctx, 0) and reaper.time_precise() - PERF_MACRO_DIRTY > 0.5 then perf_macros_save() end
  if not PMAC.win then return end
  local vis, open = begin_window('perf_macro', 'Macro Editor', 900, 640, true)
  if vis then
    CONFIRM_HOST = 'perf_macro'                               -- a question asked here opens here, in front
    local m = perf_macro_find(PMAC.id)
    if not m and PERF_MACROS[1] then m = PERF_MACROS[1]; PMAC.id, PMAC.lane, PMAC.sel, PMAC.edit, PMAC.nm_id = m.id, 1, nil, nil, nil end
    if not m then                                             -- no macro at all: an empty editor
      mframe_begin('top')
      ig.TextDisabled(ctx, 'No macro yet.')
      if ig.Button(ctx, 'New macro...') then perf_macro_new(true) end
      mframe_end()
      ig.TextDisabled(ctx, 'A macro is a position that turns several parameters at once, each along its own lane of regions and events.')
    else
      -- the macro's name: a box you can type in (saved at once, unless another macro has that name: then it is red and the last
      -- good name stays), and a list to pick the macro to edit, with "New macro..." on top
      if PMAC.nm_id ~= m.id then PMAC.nm_id, PMAC.nm, PMAC.nm_bad = m.id, m.name, false end
      mframe_begin('top')                                        -- the top section, framed
      local pcap = push_bold(sect_font, 9)                       -- a tiny caption over the title box
      ig.TextDisabled(ctx, 'Title')
      if pcap then ig.PopFont(ctx) end
      local bigf = push_bold(sect_font, SECT_FONT_SIZE + 5)      -- the title in a bigger font
      ig.SetNextItemWidth(ctx, 300)
      if PMAC.nm_bad then ig.PushStyleColor(ctx, ig.Col_FrameBg(), 0xA02020FF) end
      local rv, nm = ig.InputText(ctx, '##mname', PMAC.nm)
      if PMAC.nm_bad then ig.PopStyleColor(ctx) end
      if rv then
        PMAC.nm = nm
        PMAC.nm_bad = perf_macro_name_taken(nm, m)
        if not PMAC.nm_bad then m.name = nm end
      end
      if PMAC.nm_bad and ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Another macro already has this name (or it is empty): the last good name is kept.') end
      if ig.IsItemDeactivated(ctx) then
        if PMAC.nm_bad then PMAC.nm, PMAC.nm_bad = m.name, false end
        perf_save('Change a macro')
      end
      ig.SameLine(ctx, 0, 2)
      if ig.ArrowButton(ctx, '##mlist', ig.Dir_Down()) then ig.OpenPopup(ctx, 'perf_macro_list') end
      if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'The macros: pick the one to edit') end
      ig.SameLine(ctx, 0, 8)                                      -- the trash: deletes this macro, after a question
      do
        local dh = math.floor(ig.GetFrameHeight(ctx))
        local dx0, dy0 = ig.GetCursorScreenPos(ctx)
        ig.InvisibleButton(ctx, '##mdelm', dh, dh)
        local dhov = ig.IsItemHovered(ctx)
        draw_icon(ig.GetWindowDrawList(ctx), dx0, dy0, dh, 'trash', true, dhov, true)
        if dhov then ig.SetTooltip(ctx, 'Delete this macro (asks first). The parameters stay where they are.') end
        if ig.IsItemClicked(ctx, 0) then perf_macro_delete(m) end
      end
      ig.SameLine(ctx, 0, 8)                                      -- the macro's color: it is used wherever the macro shows up in the app
      do
        local rvk, ncol = ig.ColorEdit3(ctx, '##mcolor', perf_macro_rgb(m), ig.ColorEditFlags_NoInputs())
        if rvk then m.color = ncol & 0xFFFFFF; perf_save('Change a macro') end
        if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'The macro\'s color: its controls, its axes and its rows in the link window use it.') end
      end
      if bigf then ig.PopFont(ctx) end
      if ig.BeginPopup(ctx, 'perf_macro_list') then
        if ig.Selectable(ctx, 'New macro...') then perf_macro_new(true) end
        ig.Separator(ctx)
        for _, x in ipairs(PERF_MACROS) do
          ig.PushStyleColor(ctx, ig.Col_Text(), perf_macro_rgba(x))
          local picked_m = ig.Selectable(ctx, x.name .. '##ml' .. x.id, x.id == m.id)
          ig.PopStyleColor(ctx)
          if picked_m and x.id ~= m.id then perf_macro_open(x); PMAC.lane, PMAC.sel, PMAC.edit = 1, nil, nil end
        end
        ig.EndPopup(ctx)
      end
      do                                                         -- what is in the macro, and what turns it
        local nr, ne = 0, 0
        for _, l in ipairs(m.lanes) do nr = nr + #l.regions; ne = ne + #(l.events or {}) end
        local nc = 0
        for _, c in ipairs(PERF_CTLS) do
          if c.params then
            if c.params.macro == m.id then nc = nc + 1 end
            if c.type == 'xy' then
              for _, a in ipairs({ 'y', 'x2', 'y2' }) do local q = c.params[a]; if type(q) == 'table' and q.macro == m.id then nc = nc + 1 end end
            end
          end
        end
        local function pl(n, w) return ('%d %s%s'):format(n, w, n == 1 and '' or 's') end
        ig.TextDisabled(ctx, ('%s   -   %s   -   %s   -   %s linked'):format(pl(#m.lanes, 'parameter lane'), pl(nr, 'region'), pl(ne, 'event'), pl(nc, 'control')))
      end
      mframe_end()

      if PMAC.lane > #m.lanes then PMAC.lane, PMAC.sel, PMAC.edit = math.max(1, #m.lanes), nil, nil end
      PMAC.zx = clamp(PMAC.zx, 1, 40)
      PMAC.off = clamp(PMAC.off, 0, math.max(0, 1 - 1 / PMAC.zx))
      local ink = ig.GetStyleColor(ctx, ig.Col_Text())
      local aw, ah = ig.GetContentRegionAvail(ctx)
      local fh = ig.GetFrameHeightWithSpacing(ctx)
      local lx, y0 = ig.GetCursorScreenPos(ctx)
      local sbw = 16                                             -- (the lanes' own scroll bar)
      local gx, gw = lx + INFO_W + 8 + PADX, aw - INFO_W - 8 - sbw - 2 * PADX - (LIM_W + 6)
      local dl = ig.GetWindowDrawList(ctx)
      local below = fh + SB_H + RULER_H + 36                      -- the bottom ruler, the scroll bar, the toolbar
      local avail = ah - RULER_H - 4 - below
      local lanes_h = PMAC.tree and math.max(120, avail * 0.5) or math.max(120, avail)

      do                                                         -- the position, above the lanes' info boxes
        ig.SetCursorScreenPos(ctx, lx, y0)
        ig.PushStyleVar(ctx, ig.StyleVar_FramePadding(), 4, math.max(0, math.floor((RULER_H - ig.GetTextLineHeight(ctx)) / 2)))
        ig.SetNextItemWidth(ctx, INFO_W)
        local rp, pv = ig.SliderDouble(ctx, '##mpos', (m.pos or 0) * 100, 0, 100, 'Position  %.1f %%')
        ig.PopStyleVar(ctx)
        if rp then m.pos = clamp(pv / 100, 0, 1); perf_macro_apply(m); PERF_MACRO_DIRTY = reaper.time_precise() end
        if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'The macro\'s position: what its controls show. The red line in the lanes.') end
      end
      draw_ruler(dl, gx, y0, gw, ink, true)                      -- the top ruler: click or drag to put the macro's position
      ig.SetCursorScreenPos(ctx, gx, y0)
      ig.InvisibleButton(ctx, '##mrt', gw, RULER_H)
      if ig.IsItemHovered(ctx) or ig.IsItemActive(ctx) then set_drag_cursor('h') end
      if ig.IsItemActive(ctx) then
        local mx = ig.GetMousePos(ctx)
        m.pos = clamp(PMAC.off + (mx - gx) / (PMAC.zx * gw), 0, 1)
        perf_macro_apply(m)
        PERF_MACRO_DIRTY = reaper.time_precise()
      end
      local ppx = gx + ((m.pos or 0) - PMAC.off) * PMAC.zx * gw
      if ppx >= gx and ppx <= gx + gw then
        ig.DrawList_AddTriangleFilled(dl, ppx - 5, y0 + 2, ppx + 5, y0 + 2, ppx, y0 + RULER_H - 2, 0xFF5050FF)
      end
      ig.SetCursorScreenPos(ctx, lx, y0 + RULER_H + 4)
      if ig.BeginChild(ctx, '##mlanes', aw, lanes_h) then
        if #m.lanes == 0 then ig.TextDisabled(ctx, 'No parameter yet: "Add parameters..." shows the racks, tick some there.') end
        local cx, cy = ig.GetCursorScreenPos(ctx)
        local lh = math.floor(LANE_H * PMAC.zy)
        PMAC.fl = nil
        for i, l in ipairs(m.lanes) do
          if PMAC.lane == i or (PMAC.range and PMAC.range.l1 == i) then float_begin(m, i, l, cy + (i - 1) * (lh + 4), lh, gx, gw) end
        end
        for i, l in ipairs(m.lanes) do
          draw_lane(m, i, l, cx, cy + (i - 1) * (lh + 4), lh, gx, gw, ink)
        end
        float_paint()
        local lr = PMAC.lreorder                                 -- (a lane moved: after the lanes are drawn, not in the middle of them)
        PMAC.lreorder = nil
        if lr and m.lanes[lr.from] then
          local moved = table.remove(m.lanes, lr.from)
          table.insert(m.lanes, lr.to, moved)
          if PMAC.lane == lr.from then PMAC.lane = lr.to end
          if PMAC.edit and PMAC.edit.lane == lr.from then PMAC.edit.lane = lr.to end
          PMAC.fl = nil
        end
        if PMAC.ldrag and not ig.IsMouseDown(ctx, 0) then PMAC.ldrag = nil; perf_save('Move a lane') end
        ig.SetCursorScreenPos(ctx, cx, cy + #m.lanes * (lh + 4))
        ig.Dummy(ctx, 1, 1)
        ig.EndChild(ctx)
      end
      local by = y0 + RULER_H + 4 + lanes_h + 4
      draw_ruler(dl, gx, by, gw, ink, false)                      -- the bottom ruler
      ig.SetCursorScreenPos(ctx, lx, by + RULER_H + 2)
      draw_hscroll(gx, by + RULER_H + 2, gw, ink)
      ig.SetCursorScreenPos(ctx, lx, by + RULER_H + SB_H + 8)
      mframe_begin('bottom')                                     -- the bottom section, framed as well
      draw_toolbar(m, aw - 20)
      mframe_end()
      -- the mouse wheel over the lanes and rulers: Shift (or the sideways wheel) scrolls along the travel when zoomed in,
      -- Cmd zooms across (round the pointer), Opt / Alt zooms the lanes' height
      do
        local mx, my = ig.GetMousePos(ctx)
        local wv, wh = ig.GetMouseWheel(ctx)
        if (wv ~= 0 or wh ~= 0) and mx >= lx and mx <= lx + aw and my >= y0 and my <= by + RULER_H + SB_H + 4
           and ig.IsWindowHovered(ctx, ig.HoveredFlags_ChildWindows()) then
          if has_mod('ctrl') then
            local nz = clamp(PMAC.zx * 1.15 ^ (wv ~= 0 and wv or wh), 1, 40)
            local pp = PMAC.off + (mx - gx) / (PMAC.zx * gw)
            PMAC.zx = nz
            PMAC.off = clamp(pp - (mx - gx) / (nz * gw), 0, math.max(0, 1 - 1 / nz))
          elseif has_mod('alt') then
            PMAC.zy = clamp(PMAC.zy * 1.15 ^ (wv ~= 0 and wv or wh), 0.3, 4)
          elseif PMAC.zx > 1.0001 then
            local dw = wh ~= 0 and wh or (has_mod('shift') and wv or 0)
            if dw ~= 0 then
              local span = 1 / PMAC.zx
              PMAC.off = clamp(PMAC.off - dw * span * 0.15, 0, math.max(0, 1 - span))
            end
          end
        end
      end
      -- the keyboard: Cmd+C, Cmd+X, Cmd+V, Backspace and Delete (not while typing in a box or dragging)
      if ig.IsWindowFocused(ctx, ig.FocusedFlags_RootAndChildWindows()) and not ig.IsAnyItemActive(ctx) and not confirm then
        local l = m.lanes[PMAC.lane]
        if has_mod('ctrl') then
          if ig.IsKeyPressed(ctx, ig.Key_C(), false) then
            if PMAC.range and not PMAC.sel then range_copy(m) elseif l then macro_copy(m, l, PMAC.sel, false) end
          elseif ig.IsKeyPressed(ctx, ig.Key_X(), false) then
            if PMAC.range and not PMAC.sel then range_cut(m) elseif l then macro_copy(m, l, PMAC.sel, true) end
          elseif ig.IsKeyPressed(ctx, ig.Key_V(), false) then
            if l then macro_paste(m, l) end
          end
        elseif ig.IsKeyPressed(ctx, ig.Key_Delete()) or ig.IsKeyPressed(ctx, ig.Key_Backspace()) then
          delete_selection(m)
        elseif ig.IsKeyPressed(ctx, ig.Key_Escape()) then
          PMAC.range, PMAC.msel = nil, nil
        end
      end
      if PMAC.tree then
        ig.Separator(ctx)
        ig.TextDisabled(ctx, 'Add or remove parameters, in any rack.')
        draw_tree(PMAC.P, param_pick_data(PMAC.P), PMAC_TREE)
      end
    end
    draw_confirm('perf_macro')
    CONFIRM_HOST = nil
    ig.End(ctx)
  end
  if confirm and confirm.host == 'perf_macro' and not (vis and open) then confirm = nil end   -- closed while asking: Cancel
  if not open then PMAC.win = false end
end
