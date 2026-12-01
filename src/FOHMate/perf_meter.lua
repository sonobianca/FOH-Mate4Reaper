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

PERF_METER_LVL_FONT = 7                                        -- the level numbers: smaller still
PERF_METER_LV = {}                                             -- (per meter: the numbers shown, kept between refreshes)
PERF_METER_FONT = 9                                            -- the tiny text of the labels and the scale
PERF_METER_TICKS = { 5, 0, -5, -10, -20, -40, -80 }          -- the scale's marks (those inside the meter's range)

function perf_meter_rack_name(tr)
  local nm = (track_name(tr):gsub('^' .. PREFIX .. '%s*', ''))
  return nm
end

function perf_meter(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  local tr = pm.mrack and perf_track(pm.mrack)
  local slot = tr and perf_meter_slot(tr)
  local pt, rd = (pm.mpt or 'out'), (pm.mrd or 'peak')
  local grey = (ink & 0xFFFFFF00)
  local live = slot ~= nil
  local rc = live and rack_colors(track_color(tr), false)
  if not live then
    ig.DrawList_AddRectFilled(dl, x, y, x + w, y + h, grey | 0x10, 4)
    ig.DrawList_AddRect(dl, x, y, x + w, y + h, grey | 0x30, 4, 0, 1)
  end
  if selected then ig.DrawList_AddRect(dl, x - PERF_SEL_PAD, y - PERF_SEL_PAD, x + w + PERF_SEL_PAD, y + h + PERF_SEL_PAD, sel_col, 6, 0, 2) end
  local pushed = push_bold(reg_font, PERF_METER_FONT)
  local lh = ig.GetTextLineHeight(ctx)
  if not live then
    ig.DrawList_PushClipRect(dl, x + 2, y + 2, x + w - 2, y + h - 2, true)
    ig.DrawList_AddText(dl, x + 4, y + 4, grey | 0x90, fit_text(pm.mrack and 'Rack missing' or 'No rack', w - 8))
    ig.DrawList_PopClipRect(dl)
    if pushed then ig.PopFont(ctx) end
    return
  end
  local show_rack, show_pt = pm.srack ~= false, pm.spoint ~= false
  local show_scale, show_lvl = pm.sscale ~= false, pm.slevel == true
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
  local txt = (ink & 0xFFFFFF00) | 0xC8
  local function label(t, cx, ty, maxw)
    t = fit_text(t, maxw)
    ig.DrawList_AddText(dl, math.floor(cx - ig.CalcTextSize(ctx, t) / 2), math.floor(ty), txt, t)
  end
  ig.DrawList_PushClipRect(dl, x + 1, y + 1, x + w - 1, y + h - 1, true)
  -- from the top: the rack's name, the clip squares, the bars (with the scale), the levels, the point
  -- the labels' frames are outside the meter's own frame, as wide as it: the rack's name above, the point below
  local fh = lh + 4
  local function framed(t, ty)
    ig.DrawList_AddRectFilled(dl, x, ty, x + w, ty + fh, rc.name_bg, 3)
    ig.DrawList_AddRect(dl, x, ty, x + w, ty + fh, rc.border, 3, 0, 1)
    label(t, x + w / 2, ty + 2, w - 8)
  end
  local fy1, fy2 = y, y + h
  if show_rack then
    framed((pm.caption and pm.caption ~= '') and pm.caption or perf_meter_rack_name(tr), fy1)
    fy1 = fy1 + fh + 2
  end
  if show_pt then
    fy2 = fy2 - fh
    framed(perf_meter_find(PERF_METER_PTS, pt)[2], fy2)
    fy2 = fy2 - 2
  end
  ig.DrawList_AddRectFilled(dl, x, fy1, x + w, fy2, rc.sec_bg, 4)                -- the meter's frame
  ig.DrawList_AddRect(dl, x, fy1, x + w, fy2, rc.border, 4, 0, 1)
  local top, bot = fy1 + 4, fy2 - 4
  local lvl_y
  local lhs = lh                                                         -- the level numbers' own line height (a smaller text)
  if show_lvl then
    local ps = push_bold(reg_font, PERF_METER_LVL_FONT)
    lhs = ig.GetTextLineHeight(ctx)
    if ps then ig.PopFont(ctx) end
    bot = bot - lhs; lvl_y = bot; bot = bot - 1
  end
  -- the bars as one group in the middle, with a comfortable margin to the edges: a stereo meter's two bars are apart by
  -- half a bar's width at least. The scale is marks only: a short line across each bar's edges (the 0 over the bar)
  local MG, EXT = 8, 3                                                   -- the margin to the control's edge, the marks' reach
  local bw, gx, x2
  if mono then
    bw = math.min(w - 2 * (MG + EXT), METER_W * 1.6)
    gx = x + (w - bw) / 2
  else
    bw = math.min((w - 2 * MG) / 2.5, METER_W * 0.8)
    gx = x + (w - 2.5 * bw) / 2
    x2 = gx + 1.5 * bw
  end
  bw = math.max(bw, 3)
  local by1 = top
  if rd == 'peak' then                                                   -- the clip squares
    local cc = function(on) return on and 0xFF2020FF or T.clip_off end
    if mono then ig.DrawList_AddRectFilled(dl, gx, by1, gx + bw, by1 + CLIP_H, cc(clip[1] or clip[2]), 2)
    else
      ig.DrawList_AddRectFilled(dl, gx, by1, gx + bw, by1 + CLIP_H, cc(clip[1]), 2)
      ig.DrawList_AddRectFilled(dl, x2, by1, x2 + bw, by1 + CLIP_H, cc(clip[2]), 2)
    end
    by1 = by1 + CLIP_H + 2
  end
  local by2 = bot
  if by2 - by1 > 8 then
    local xs = mono and { gx } or { gx, x2 }
    local function marks(zero)                                           -- (the 0 mark apart: over the bars)
      for _, db in ipairs(PERF_METER_TICKS) do
        if db >= METER_MIN and db <= METER_MAX and (db == 0) == zero then
          local ty = math.floor(by2 - meter_frac(db) * (by2 - by1)) + 0.5
          for _, bx in ipairs(xs) do ig.DrawList_AddLine(dl, bx - EXT, ty, bx + bw + EXT, ty, txt, 1) end
        end
      end
    end
    if show_scale then marks(false) end
    if mono then
      draw_bar(dl, gx, by1, by2, bw, math.max(lv[1], lv[2]), math.max(hold[1], hold[2]), clip[1] or clip[2])
    else
      draw_bar(dl, gx, by1, by2, bw, lv[1], hold[1], clip[1])
      draw_bar(dl, x2, by1, by2, bw, lv[2], hold[2], clip[2])
    end
    if show_scale then marks(true) end
  end
  if show_lvl then                                               -- the levels (a smaller text, read again 4 times a second)
    local cm = PERF_METER_LV[c.id]
    if not cm then cm = { t = -1 }; PERF_METER_LV[c.id] = cm end
    local now = reaper.time_precise()
    if now - cm.t >= 0.25 or cm.mono ~= mono then
      local function num(db) return db <= -100 and '-inf' or ('%.1f'):format(db) end
      cm.t, cm.mono = now, mono
      cm.a, cm.b = num(mono and math.max(lv[1], lv[2]) or lv[1]), num(lv[2])
    end
    local ps = push_bold(reg_font, PERF_METER_LVL_FONT)
    if mono then label(cm.a, gx + bw / 2, lvl_y, w - 2 * MG)
    else
      label(cm.a, gx + bw / 2, lvl_y, 2 * bw)
      label(cm.b, x2 + bw / 2, lvl_y, 2 * bw)
    end
    if ps then ig.PopFont(ctx) end
  end
  ig.DrawList_PopClipRect(dl)
  if pushed then ig.PopFont(ctx) end
  if not design then                                            -- a click resets the peak hold and the clip squares
    ig.SetCursorScreenPos(ctx, x, y)
    ig.InvisibleButton(ctx, '##mt' .. c.id, w, h)
    if ig.IsItemClicked(ctx, 0) then reset_markers() end
    if ig.IsItemHovered(ctx) then
      ig.SetTooltip(ctx, perf_meter_find(PERF_METER_RDS, rd)[2] .. '. Click to reset peak hold and clip markers (all racks)')
    end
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
  for _, o in ipairs({ { 'srack', 'Show the rack\'s name (top)', true }, { 'spoint', 'Show the point (bottom)', true },
                       { 'sscale', 'Show the scale', true }, { 'slevel', 'Show the level (numbers)', false } }) do
    local cur = pm[o[1]]; if cur == nil then cur = o[3] end
    local rv, v = ig.Checkbox(ctx, o[2], cur)
    if rv then pm[o[1]] = v; perf_save('Change a control') end
  end
  local rc, cap = ig.InputTextWithHint(ctx, '##mcap', 'Rack label (the rack\'s name when empty)', pm.caption or '')
  if rc then pm.caption = (cap ~= '') and cap or nil end
  if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('Change a control') end
  ig.TextDisabled(ctx, 'Click a meter on the panel to reset its peak hold.')
end
