-- FOHMate/perf_meter.lua: the Performance panel's Meter control.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT
--
-- A meter shows one reading of one rack at one point. It reads what the rack's meter JSFX publishes through
-- meter_update (widgets.lua), which reads once a frame whoever asks: the Racks window and any number of meters share it.
-- pm.mrack: the rack's track GUID, pm.mpt: the point, pm.mrd: the reading.

PERF_METER_PTS = { { 'in', 'Input', 'The signal entering the rack.' },
                   { 'out', 'Output', 'The signal leaving the rack (the level of its track).' } }
PERF_METER_RDS = { { 'peak', 'Peak', 'The highest sample: a line holds the peak for a while, the square lights above 0 dB.' },
                   { 'rmsf', 'RMS fast', 'The averaged level over about 50 ms: follows the signal closely.' },
                   { 'rmss', 'RMS slow', 'The averaged level over about 300 ms: closer to what the ear hears.' } }

function perf_meter_find(list, key)
  for _, it in ipairs(list) do if it[1] == key then return it end end
  return list[1]
end

-- the place of a rack's track in the racks list (the number its meter JSFX answers to)
function perf_meter_slot(tr)
  for i, t in ipairs(racks) do if t == tr then return math.min(i - 1, 255) end end
end

function perf_meter(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  local tr = pm.mrack and perf_track(pm.mrack)
  local slot = tr and perf_meter_slot(tr)
  local pt, rd = (pm.mpt or 'out'), (pm.mrd or 'peak')
  local grey = (ink & 0xFFFFFF00)
  ig.DrawList_AddRectFilled(dl, x, y, x + w, y + h, grey | 0x10, 4)
  if design then ig.DrawList_AddRect(dl, x, y, x + w, y + h, grey | 0x30, 4, 0, 1) end
  if selected then ig.DrawList_AddRect(dl, x - PERF_SEL_PAD, y - PERF_SEL_PAD, x + w + PERF_SEL_PAD, y + h + PERF_SEL_PAD, sel_col, 6, 0, 2) end
  local lh = ig.GetTextLineHeight(ctx)
  local name = (pm.caption and pm.caption ~= '') and pm.caption or perf_meter_find(PERF_METER_RDS, rd)[2]
  local ty = y + h - lh - 2
  local by2 = (pm.show_name ~= false) and (ty - 2) or (y + h - 3)
  if not slot then
    ig.DrawList_PushClipRect(dl, x + 2, y + 2, x + w - 2, y + h - 2, true)
    ig.DrawList_AddText(dl, x + 4, y + 4, grey | 0x90, fit_text(pm.mrack and 'Rack missing' or 'No rack', w - 8))
    ig.DrawList_PopClipRect(dl)
    return
  end
  local m
  if not S.no_meters then
    local m0 = meters[reaper.GetTrackGUID(tr)]
    if m0 and m0.f == FRAME then m = m0
    else
      local info = chain_info(tr)
      m = meter_update(tr, slot, info.in_fx, info.out_fx)
    end
  else
    m = meters[reaper.GetTrackGUID(tr)] or new_meter_state()
  end
  local io_in, io_out = rack_io(tr)
  local mono = (pt == 'in' and io_in or io_out) == W_MONO
  local lv, hold, clip
  local off, nohold = { -150, -150 }, { false, false }
  if pt == 'in' then
    lv = (rd == 'rmsf' and m.rf_in) or (rd == 'rmss' and m.rs_in) or m.lv_in
    hold, clip = m.hold_in, m.clip_in
  else
    lv = (rd == 'rmsf' and m.rf_out) or (rd == 'rmss' and m.rs_out) or m.lv_out
    hold, clip = m.hold_out, m.clip_out
  end
  if rd ~= 'peak' then hold, clip = off, nohold end
  local gw = math.min(w - 8, METER_W * 1.6)                     -- the bars, in the middle
  local gx = x + (w - gw) / 2
  local by1 = y + 4
  if rd == 'peak' then                                           -- the clip squares
    local cc = function(on) return on and 0xFF2020FF or T.clip_off end
    if mono then ig.DrawList_AddRectFilled(dl, gx, by1, gx + gw, by1 + CLIP_H, cc(clip[1] or clip[2]), 2)
    else
      local bw = (gw - 2) / 2
      ig.DrawList_AddRectFilled(dl, gx, by1, gx + bw, by1 + CLIP_H, cc(clip[1]), 2)
      ig.DrawList_AddRectFilled(dl, gx + bw + 2, by1, gx + gw, by1 + CLIP_H, cc(clip[2]), 2)
    end
    by1 = by1 + CLIP_H + 2
  end
  if mono then
    draw_bar(dl, gx, by1, by2, gw, math.max(lv[1], lv[2]), math.max(hold[1], hold[2]), clip[1] or clip[2])
  else
    local bw = (gw - 2) / 2
    draw_bar(dl, gx, by1, by2, bw, lv[1], hold[1], clip[1])
    draw_bar(dl, gx + bw + 2, by1, by2, bw, lv[2], hold[2], clip[2])
  end
  if pm.show_name ~= false then
    local t = fit_text(name, w - 4)
    ig.DrawList_AddText(dl, math.floor(x + (w - ig.CalcTextSize(ctx, t)) / 2), math.floor(ty), (ink & 0xFFFFFF00) | 0xB0, t)
  end
  if not design then                                            -- a click resets the peak hold and the clip squares
    ig.SetCursorScreenPos(ctx, x, y)
    ig.InvisibleButton(ctx, '##mt' .. c.id, w, h)
    if ig.IsItemClicked(ctx, 0) then reset_markers() end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Click to reset peak hold and clip markers (all racks)') end
  end
end

PERF_DRAW.meter = perf_meter                                   -- (this module loads after perf_panel)

-- a drop-down of choices { key, label, tip }: returns the new key when one is picked
function perf_meter_combo(id, list, cur)
  local picked
  ig.SetNextItemWidth(ctx, field_right())
  if ig.BeginCombo(ctx, '##' .. id, perf_meter_find(list, cur)[2]) then
    for _, it in ipairs(list) do
      if ig.Selectable(ctx, it[2] .. '##' .. id .. it[1], it[1] == cur) then picked = it[1] end
      if it[3] and ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, it[3]) end
    end
    ig.EndCombo(ctx)
  end
  return picked
end

-- the Inspector: which rack, where on it, what to show
function perf_meter_options(c, several)
  local pm = c.params
  if several then ig.TextDisabled(ctx, 'Each meter keeps its own rack and reading.'); return end
  local COL = 70
  field_caption('Rack', COL)
  local racks_l, cur_name = {}, nil
  for _, rk in ipairs(param_racks()) do
    local nm = (rk.name:gsub('^' .. PREFIX .. '%s*', ''))
    racks_l[#racks_l + 1] = { rk.guid, nm ~= '' and nm or rk.name }
    if rk.guid == pm.mrack then cur_name = racks_l[#racks_l][2] end
  end
  ig.SetNextItemWidth(ctx, field_right())
  if ig.BeginCombo(ctx, '##mrack', cur_name or (pm.mrack and 'Rack missing' or 'Choose a rack...')) then
    for _, it in ipairs(racks_l) do
      if ig.Selectable(ctx, it[2] .. '##mr' .. it[1], it[1] == pm.mrack) then pm.mrack = it[1]; perf_save('Change a control') end
    end
    ig.EndCombo(ctx)
  end
  field_caption('Point', COL)
  local k = perf_meter_combo('mpt', PERF_METER_PTS, pm.mpt or 'out')
  if k then pm.mpt = k; perf_save('Change a control') end
  field_caption('Reading', COL)
  k = perf_meter_combo('mrd', PERF_METER_RDS, pm.mrd or 'peak')
  if k then pm.mrd = k; perf_save('Change a control') end
  local rv, v = ig.Checkbox(ctx, 'Show the name under the meter', pm.show_name ~= false)
  if rv then pm.show_name = v; perf_save('Change a control') end
  local rc, cap = ig.InputTextWithHint(ctx, '##mcap', 'Name (the reading\'s name when empty)', pm.caption or '')
  if rc then pm.caption = (cap ~= '') and cap or nil end
  if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('Change a control') end
  ig.TextDisabled(ctx, 'Click a meter on the panel to reset its peak hold.')
end
