-- FOHMate/perf_macro.lua: macros. A macro is a named variable controller kept with the project: one position
-- (0 to 100 %) that drives several parameters, each through its own lane. An encoder or a slider linked to a macro
-- turns that position. A lane holds regions along the travel (from, to, and the parameter's value at each end), so a
-- lane can run backwards or cover only a part of the travel.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT

PERF_MACROS = {}         -- { id, name, pos, lanes = { { tr, fx, idx, pname, on, inv, hold, regions = { { a, b, v0, v1 } } } } }
PMAC = { id = nil, win = false, P = { filter = '', sel = {}, order = {}, open = {}, win = false } }

function perf_macro_find(id)
  if not id then return nil end
  for _, m in ipairs(PERF_MACROS) do if m.id == id then return m end end
end

---------------------------------------------------------------- saving and loading (the master track's data, like the panel)

local function mesc(t) return ((t or ''):gsub('[%%,;|:\n\r]', function(ch) return ('%%%02X'):format(ch:byte()) end)) end

local function macros_encode()
  local lines = {}
  for _, m in ipairs(PERF_MACROS) do
    local lanes = {}
    for _, l in ipairs(m.lanes) do
      local regs = {}
      for _, r in ipairs(l.regions) do regs[#regs + 1] = ('%.6f:%.6f:%.6f:%.6f'):format(r.a, r.b, r.v0, r.v1) end
      lanes[#lanes + 1] = table.concat({ l.tr, l.fx, tostring(l.idx), mesc(l.pname), l.on and '1' or '0', l.inv and '1' or '0',
                                         l.hold == 'none' and 'n' or 'e', table.concat(regs, '/') }, ';')
    end
    lines[#lines + 1] = ('%s,%s,%.6f,%s'):format(m.id, mesc(m.name), m.pos or 0, table.concat(lanes, '|'))
  end
  return table.concat(lines, '\n')
end

local function macros_decode(str)
  local out = {}
  for line in (str or ''):gmatch('[^\n]+') do
    local id, name, pos, lanes = line:match('^([^,]+),([^,]*),([^,]*),(.*)$')
    if id then
      local m = { id = id, name = perf_unesc(name), pos = clamp(tonumber(pos) or 0, 0, 1), lanes = {} }
      for ls in (lanes or ''):gmatch('[^|]+') do
        local f = {}
        for part in (ls .. ';'):gmatch('([^;]*);') do f[#f + 1] = part end
        if f[1] and f[1] ~= '' and tonumber(f[3]) then
          local l = { tr = f[1], fx = f[2], idx = tonumber(f[3]), pname = perf_unesc(f[4]), on = f[5] ~= '0', inv = f[6] == '1',
                      hold = f[7] == 'n' and 'none' or 'edge', regions = {} }
          for a, b, v0, v1 in (f[8] or ''):gmatch('([%d%.%-]+):([%d%.%-]+):([%d%.%-]+):([%d%.%-]+)') do
            l.regions[#l.regions + 1] = { a = tonumber(a), b = tonumber(b), v0 = tonumber(v0), v1 = tonumber(v1) }
          end
          if #l.regions == 0 then l.regions[1] = { a = 0, b = 1, v0 = 0, v1 = 1 } end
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

-- the value (0..1 of the parameter's range) a lane gives at a position of the travel, or nil to leave the parameter alone
function perf_macro_lane_value(l, pos)
  if l.inv then pos = 1 - pos end
  local best, bd = nil, math.huge
  for _, r in ipairs(l.regions) do
    if pos >= r.a and pos <= r.b then best, bd, pos = r, 0, pos; break end
    local d = pos < r.a and (r.a - pos) or (pos - r.b)
    if d < bd then best, bd = r, d end
  end
  if not best then return nil end
  if bd > 0 then                                     -- outside every region: hold the nearest edge, or leave it
    if l.hold == 'none' then return nil end
    pos = clamp(pos, best.a, best.b)
  end
  local span = best.b - best.a
  local t = span > 1e-9 and (pos - best.a) / span or 0
  return clamp(best.v0 + (best.v1 - best.v0) * t, 0, 1)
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
  return { norm = m.pos or 0, text = ('%d %%'):format(math.floor((m.pos or 0) * 100 + 0.5)), name = 'Macro: ' .. m.name,
           apply = function(n)
             m.pos = clamp(n, 0, 1)
             perf_macro_apply(m)
             PERF_MACRO_DIRTY = reaper.time_precise()
           end }
end

---------------------------------------------------------------- making and removing macros

function perf_macro_new(open_editor)
  later[#later + 1] = function()
    local n = 1
    for _, m in ipairs(PERF_MACROS) do n = math.max(n, (tonumber(m.id:match('^m(%d+)$')) or 0) + 1) end
    local ok, name = reaper.GetUserInputs('New macro', 1, 'Macro name:,extrawidth=120', 'Macro ' .. n)
    if not ok then return end
    name = name:match('^%s*(.-)%s*$')
    if name == '' then name = 'Macro ' .. n end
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
      if PMAC.id == m.id then PMAC.win = false end
      perf_save('Delete a macro')
    end, 'Delete')
end

function perf_macro_open(m)
  PMAC.id, PMAC.win, PMAC.P.cache = m.id, true, nil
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
  if not c or (c.type ~= 'encoder' and c.type ~= 'slider') then return end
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
    X.draw_row({ id = key, sel = key, depth = 0, h = X.h_par, check = true, nobox = true, name = m.name, col = X.TXT,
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
        m.lanes[#m.lanes + 1] = { tr = guid, fx = t.guid, idx = t.idx, pname = t.name, on = true, inv = false, hold = 'edge',
                                  regions = { { a = 0, b = 1, v0 = 0, v1 = 1 } } }
      elseif not adding and at then
        table.remove(m.lanes, at)
      end
    end
    perf_save('Change a macro')
  end,
}

-- a lane's value at one end of its range, as the parameter writes it ("-6.0 dB"): read again only when the value changed
local function lane_text(l, key, tr, fxi, v)
  local c = l[key]
  if not c or c.v ~= v then c = { v = v, t = param_text_at(tr, fxi, l.idx, v) }; l[key] = c end
  return c.t
end

local function draw_lanes(m)
  local dark = not S.daylight
  local remove
  for i, l in ipairs(m.lanes) do
    local tr = perf_track(l.tr)
    local fxi = tr and fx_guid_map(tr)[l.fx]
    local sfx = '##ml' .. i
    local rv, on = ig.Checkbox(ctx, sfx .. 'on', l.on)
    if rv then l.on = on; l.last = nil; perf_save('Change a macro') end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Switch this lane off: the macro leaves the parameter alone.') end
    ig.SameLine(ctx)
    if tr and fxi then
      local _, fxname = reaper.TrackFX_GetFXName(tr, fxi, '')
      ig.TextColored(ctx, param_name_color(track_color(tr), dark), ('%s  >  %s  >  %s'):format(raw_name(tr), clean_fx_name(fxname), l.pname))
    else
      ig.TextColored(ctx, 0xFF6060FF, ('%s: not there any more (the FX or the rack was removed or changed).'):format(l.pname))
    end
    local r = l.regions[1]
    ig.Indent(ctx, 24)
    local changed = false
    ig.AlignTextToFramePadding(ctx)
    ig.Text(ctx, 'From')
    ig.SameLine(ctx)
    ig.SetNextItemWidth(ctx, 70)
    local r0, v0 = ig.DragDouble(ctx, sfx .. 'v0', r.v0 * 100, 0.3, 0, 100, '%.1f %%')
    if r0 then r.v0, changed = clamp(v0 / 100, 0, 1), true end
    if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('Change a macro') end
    if tr and fxi then ig.SameLine(ctx); ig.TextDisabled(ctx, lane_text(l, 'tx0', tr, fxi, r.v0)) end
    ig.SameLine(ctx)
    ig.Text(ctx, 'to')
    ig.SameLine(ctx)
    ig.SetNextItemWidth(ctx, 70)
    local r1, v1 = ig.DragDouble(ctx, sfx .. 'v1', r.v1 * 100, 0.3, 0, 100, '%.1f %%')
    if r1 then r.v1, changed = clamp(v1 / 100, 0, 1), true end
    if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('Change a macro') end
    if tr and fxi then ig.SameLine(ctx); ig.TextDisabled(ctx, lane_text(l, 'tx1', tr, fxi, r.v1)) end
    local ri, inv = ig.Checkbox(ctx, 'Invert' .. sfx .. 'inv', l.inv)
    if ri then l.inv, changed = inv, true; perf_save('Change a macro') end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Run the lane the other way along the control\'s travel.') end
    ig.SameLine(ctx)
    if ig.SmallButton(ctx, 'Remove' .. sfx .. 'rm') then remove = i end
    if changed then perf_macro_apply(m, true) end
    ig.Unindent(ctx, 24)
    ig.Separator(ctx)
  end
  if remove then table.remove(m.lanes, remove); perf_save('Change a macro') end
  if #m.lanes == 0 then ig.TextDisabled(ctx, 'No parameter yet: tick some below, then "Add to the macro".') end
end

function draw_perf_macro()
  -- the parameters follow their macros when a project opens (once), and a position turned by a control is saved a moment later
  if PERF_MACRO_APPLY then
    PERF_MACRO_APPLY = nil
    for _, m in ipairs(PERF_MACROS) do perf_macro_apply(m, true) end
  end
  if PERF_MACRO_DIRTY and not ig.IsMouseDown(ctx, 0) and reaper.time_precise() - PERF_MACRO_DIRTY > 0.5 then perf_macros_save() end
  if not PMAC.win then return end
  local vis, open = begin_window('perf_macro', 'Macro', 560, 640, true)
  if vis then
    local m = perf_macro_find(PMAC.id)
    if not m then
      ig.TextDisabled(ctx, 'That macro is gone.')
    else
      ig.AlignTextToFramePadding(ctx)
      ig.Text(ctx, 'Name')
      ig.SameLine(ctx)
      ig.SetNextItemWidth(ctx, 220)
      local rv, nm = ig.InputText(ctx, '##mname', m.name)
      if rv then m.name = nm end
      if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('Change a macro') end
      ig.AlignTextToFramePadding(ctx)
      ig.Text(ctx, 'Position')
      ig.SameLine(ctx)
      ig.SetNextItemWidth(ctx, 220)
      local rp, pv = ig.SliderDouble(ctx, '##mpos', (m.pos or 0) * 100, 0, 100, '%.0f %%')
      if rp then m.pos = clamp(pv / 100, 0, 1); perf_macro_apply(m); PERF_MACRO_DIRTY = reaper.time_precise() end
      ig.Separator(ctx)
      local aw, ah = ig.GetContentRegionAvail(ctx)
      if ig.BeginChild(ctx, '##mlanes', aw, math.max(120, ah * 0.42)) then
        draw_lanes(m)
        ig.EndChild(ctx)
      end
      ig.Separator(ctx)
      ig.TextDisabled(ctx, 'Add or remove parameters, in any rack.')
      draw_tree(PMAC.P, param_pick_data(PMAC.P), PMAC_TREE)
    end
    ig.End(ctx)
  end
  if not open then PMAC.win = false end
end
