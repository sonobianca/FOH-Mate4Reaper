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
                   { 'out', 'Output', 'The signal leaving the rack (the level of its track).' },
                   { 'sc', 'Sidechain', 'The key signal one of the rack\'s FX listens to (a compressor, a gate...). Peak only.' },
                   { 'fx', 'FX meter', 'A meter of an FX itself (its level or gain reduction parameter), read as the FX prints it. Choose the FX and the parameter.' } }
PERF_METER_RDS = { { 'peak', 'Peak', 'The highest sample: a line holds the peak for a while, the square lights above 0 dB.' },
                   { 'tp', 'True peak', 'The highest level of the signal between the samples too (4 times oversampled). Measured only while a meter asks for it.' },
                   { 'rmsf', 'RMS fast', 'The averaged level over about 50 ms: follows the signal closely.' },
                   { 'rmss', 'RMS slow', 'The averaged level over about 300 ms: closer to what the ear hears.' },
                   { 'crest', 'Crest factor', 'Peak minus RMS, in dB: how much the peaks stand out of the average. Low = squashed.' },
                   { 'corr', 'Correlation', 'Between -1 and +1: +1 the two channels are the same (mono), 0 unrelated (wide), toward -1 they cancel (phase problem). Measured only while a meter asks for it.' },
                   { 'bal', 'Balance', 'Left against right (slow RMS), in dB: the bar goes toward the louder side.' } }
-- how each reading is drawn: db bars (left / right), a single bar from 0 up (crest), a bar around the middle (corr), a
-- sideways bar (bal); and the extra measurement it asks the JSFX for (1 true peak, 2 correlation sums)
PERF_METER_SHAPE = { peak = 'db', tp = 'db', rmsf = 'db', rmss = 'db', crest = 'up', corr = 'mid', bal = 'side', plug = 'db' }
-- the extra measurement a reading asks the JSFX for (bits: 1 true peak, 2 L x R sums, 4 mid / side peak, 8 mid / side true peak)
function perf_meter_bit(rd, ms)
  if ms then return (rd == 'peak' and 4) or (rd == 'tp' and 8) or ((rd == 'rmsf' or rd == 'rmss') and 2) or nil end
  return (rd == 'tp' and 1) or (rd == 'corr' and 2) or nil
end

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

-- The key of an FX (the Sidechain point): the FX listens to a pair of the rack's track channels (sc_read), whose peak is read
-- like a track's. A state per meter (levels with fall, hold, clip): { chan, mono, lv, hold, clip }
PERF_METER_SCS = {}
function perf_meter_sc(c, tr)
  local pm = c.params
  local k = PERF_METER_SCS[c.id]
  if not k then k = { lv = { -150, -150 }, hold = { -150, -150 }, clip = { false, false }, t = -1, f = 0 }; PERF_METER_SCS[c.id] = k end
  local now = reaper.time_precise()
  if now - k.t >= 0.5 or k.guid ~= pm.mfx then                           -- which channels, twice a second
    k.t, k.guid = now, pm.mfx
    k.chan = pm.mfx and sc_read(tr)[pm.mfx] or nil
    local fxi = pm.mfx and fx_guid_map(tr)[pm.mfx]
    if not fxi then k.chan = nil end
    k.mono = fxi and sc_kind(tr, fxi) ~= 2 or false
    k.src, k.gain = nil, 1                                               -- the track that feeds this key (its send level counts)
    if k.chan then
      for _, r in ipairs(sc_receives(tr)) do
        if r.chan == k.chan then k.src, k.sidx = r.src, r.idx; break end
      end
    end
  end
  if k.f == FRAME then return k end
  local dt = clamp(now - (k.tp or now), 0, 0.25)
  k.tp, k.f = now, FRAME
  if not k.chan then return k end
  local fall = METER_FALL * dt
  for i = 1, k.mono and 1 or 2 do
    local db
    if k.src and valid(k.src) then                                       -- read at the source: the rack's own key channels may not be metered
      local a = reaper.Track_GetPeakInfo(k.src, i - 1)
      if k.mono then a = math.max(a, reaper.Track_GetPeakInfo(k.src, 1)) end
      local g = reaper.GetTrackSendInfo_Value(tr, -1, k.sidx, 'D_VOL')          -- what the send does to it: level, mute,
      if reaper.GetTrackSendInfo_Value(tr, -1, k.sidx, 'B_MUTE') ~= 0 then g = 0 end
      if reaper.GetTrackSendInfo_Value(tr, -1, k.sidx, 'I_SENDMODE') ~= 0 then   -- and a pre-fader send ignores the source's fader
        local fv = reaper.GetMediaTrackInfo_Value(k.src, 'D_VOL')
        if fv > 0.0001 then a = a / fv end
      end
      db = amp_to_db(a * g)
    else
      db = amp_to_db(reaper.Track_GetPeakInfo(tr, k.chan + i - 1))
    end
    k.lv[i] = math.max(db, k.lv[i] - fall)
    mark(k.hold, k.clip, i, db)
  end
  if k.mono then k.lv[2], k.hold[2], k.clip[2] = k.lv[1], k.hold[1], k.clip[1] end
  return k
end

-- An FX's own meter (the FX meter reading): a parameter of an FX of the rack that the FX moves by itself. REAPER does not
-- say which parameters are meters, so they are told by their name (the 'Show all' switch lists every parameter).
function perf_meter_is_meter(name)
  local n = (name or ''):lower()
  for _, w in ipairs({ 'meter', 'level', 'reduction', 'peak', 'rms', 'lufs', 'loudness', 'dbfs', 'vu' }) do
    if n:find(w, 1, true) then return true end
  end
  return n:find('%f[%a]gr%f[%A]') ~= nil or n:find('%f[%a]gain red') ~= nil
end

-- the state of an FX meter (levels with fall, hold, clip) and its reading: { kind = 'db' | 'up', lv, hold, clip, val, text, ... }
PERF_METER_PL = {}
function perf_meter_plug(c, tr)
  local pm = c.params
  local k = PERF_METER_PL[c.id]
  if not k then k = { lv = { -150, -150 }, hold = { -150, -150 }, clip = { false, false }, t = -1, f = 0 }; PERF_METER_PL[c.id] = k end
  local now = reaper.time_precise()
  if now - k.t >= 0.5 or k.guid ~= pm.pfx then                           -- which FX and its names, twice a second
    k.t, k.guid = now, pm.pfx
    k.fxi = pm.pfx and fx_guid_map(tr)[pm.pfx] or nil
    k.fxname, k.pname = nil, nil
    if k.fxi then
      k.fxname = (select(2, reaper.TrackFX_GetFXName(tr, k.fxi, '')):gsub('^%w+: ', ''))
      if pm.pidx then k.pname = select(2, reaper.TrackFX_GetParamName(tr, k.fxi, pm.pidx, '')) end
    end
  end
  if not (k.fxi and pm.pidx and k.pname) then return k end
  if k.f == FRAME then return k end
  local dt = clamp(now - (k.tp or now), 0, 0.25)
  k.tp, k.f = now, FRAME
  local _, text = reaper.TrackFX_GetFormattedParamValue(tr, k.fxi, pm.pidx, '')
  text = text or ''
  local num, unit, isnum = param_text_split((text:gsub(',', '.')))
  local gr = (k.pname:lower():find('reduction', 1, true) or k.pname:lower():find('%f[%a]gr%f[%A]')) ~= nil
  k.text = text
  if (isnum or text:lower():find('inf', 1, true)) and unit:lower():find('db', 1, true) and not gr then
    k.kind = 'db'
    local db = isnum and tonumber(num) or -150
    k.lv[1] = math.max(db, k.lv[1] - METER_FALL * dt)
    mark(k.hold, k.clip, 1, db)
    k.lv[2], k.hold[2], k.clip[2] = k.lv[1], k.hold[1], k.clip[1]
  elseif isnum and gr then                                               -- gain reduction: a bar from 0 up, in dB
    k.kind, k.lo, k.hi, k.ticks = 'up', 0, 30, { 0, 6, 12, 18, 24, 30 }
    k.val = clamp(math.abs(tonumber(num)), 0, 30)
  else                                                                   -- anything else: its position, 0 to 1
    k.kind, k.lo, k.hi, k.ticks = 'up', 0, 1, { 0, 0.25, 0.5, 0.75, 1 }
    k.val = clamp(reaper.TrackFX_GetParamNormalized(tr, k.fxi, pm.pidx), 0, 1)
  end
  return k
end

function perf_meter(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  local tr = pm.mrack and perf_track(pm.mrack)
  local slot = tr and perf_meter_slot(tr)
  if pm.mrd == 'plug' then pm.mrd, pm.mpt = 'peak', 'fx' end             -- (the FX meter used to be a reading)
  if pm.mrd == 'ms' then pm.mrd, pm.ms = 'rmss', true end              -- (Mid / Side used to be a reading of its own)
  local pt, rd = (pm.mpt or 'out'), (pm.mrd or 'peak')
  if pt == 'sc' then rd = 'peak' end                                      -- (the key can only be read as a peak)
  if pt == 'fx' then rd = 'plug' end                                      -- (an FX meter reads the FX's own parameter)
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
  local st = (pt == 'in') and 0 or 1
  local sfx = (pt == 'in') and '_in' or '_out'
  local shape = PERF_METER_SHAPE[rd] or 'db'
  local pl = rd == 'plug' and perf_meter_plug(c, tr)                     -- an FX's own meter
  if pl and pl.kind == 'up' then shape = 'up' end
  local ms = pm.ms == true and shape == 'db' and pt ~= 'sc' and rd ~= 'plug'                            -- Mid / Side instead of Left / Right
  local bit = perf_meter_bit(rd, ms)
  if bit and not S.no_meters then meter_want(m, st, bit) end
  local mono = (pt == 'in' and io_in or io_out) == W_MONO and not ms
  local lv, hold, clip                                                   -- (db bars)
  local off, nohold = { -150, -150 }, { false, false }
  local val                                                              -- (the other shapes: one number)
  local sc = pt == 'sc' and perf_meter_sc(c, tr)                         -- the key's own readings (read from the rack's track channels)
  local rf, rs, cs, cf = m['rf' .. sfx], m['rs' .. sfx], m['cs' .. sfx], m['cf' .. sfx]
  local function pdb(p) return p > 1e-15 and 10.0 * math.log(p, 10) or -150 end
  local function midside(c) return { pdb((c[1] + c[2] + 2 * c[3]) / 4), pdb(math.max(0, c[1] + c[2] - 2 * c[3]) / 4) } end
  if ms then
    if rd == 'peak' then lv, hold, clip = m['msp' .. sfx], m['msph' .. sfx], m['mspc' .. sfx]
    elseif rd == 'tp' then lv, hold, clip = m['mst' .. sfx], m['msth' .. sfx], m['mstc' .. sfx]
    elseif rd == 'rmsf' then lv, hold, clip = midside(cf), off, nohold
    else lv, hold, clip = midside(cs), off, nohold end
  elseif rd == 'peak' then lv, hold, clip = m['lv' .. sfx], m['hold' .. sfx], m['clip' .. sfx]
  elseif rd == 'tp' then lv, hold, clip = m['tp' .. sfx], m['tphold' .. sfx], m['tpclip' .. sfx]
  elseif rd == 'rmsf' then lv, hold, clip = rf, off, nohold
  elseif rd == 'rmss' then lv, hold, clip = rs, off, nohold
  elseif rd == 'crest' then
    local pk, rm = math.max(m['lv' .. sfx][1], m['lv' .. sfx][2]), math.max(rs[1], rs[2])
    val = (pk > -100 and rm > -100) and clamp(pk - rm, 0, 30) or 0
  elseif rd == 'corr' then
    local den = math.sqrt(cs[1] * cs[2])
    val = den > 1e-12 and clamp(cs[3] / den, -1, 1) or 0
  elseif rd == 'bal' then
    val = (rs[1] > -100 or rs[2] > -100) and clamp(math.max(rs[2], -100) - math.max(rs[1], -100), -12, 12) or 0
  end
  if pt == 'sc' then
    if sc and sc.chan then lv, hold, clip, mono = sc.lv, sc.hold, sc.clip, sc.mono
    else lv, hold, clip, mono = off, off, nohold, false end
  end
  if rd == 'plug' then
    if pl and pl.kind == 'db' then lv, hold, clip, mono = pl.lv, pl.hold, pl.clip, true
    else lv, hold, clip, mono = off, off, nohold, true end
    if pl and pl.kind == 'up' then val = pl.val end
  end
  local txt = (ink & 0xFFFFFF00) | 0xC8
  local function label(t, cx, ty, maxw)
    t = fit_text(t, maxw)
    ig.DrawList_AddText(dl, math.floor(cx - ig.CalcTextSize(ctx, t) / 2), math.floor(ty), txt, t)
  end
  ig.DrawList_PushClipRect(dl, x - 1, y - 1, x + w + 1, y + h + 1, true)
  -- from the top: the rack's name, the clip squares, the bars (with the scale), the levels, the point
  -- the labels' frames are outside the meter's own frame, as wide as it: the rack's name above, the point below
  local lhs = lh                                                         -- the small text's line height (the reading, the level numbers)
  do
    local ps = push_bold(reg_font, PERF_METER_LVL_FONT)
    lhs = ig.GetTextLineHeight(ctx)
    if ps then ig.PopFont(ctx) end
  end
  local show_rd = pm.srd ~= false
  local rdname = perf_meter_find(PERF_METER_RDS, rd)[2]
  local ptname = perf_meter_find(PERF_METER_PTS, pt)[2]
  if rd == 'plug' then rdname, ptname = (pl and pl.pname) or 'No parameter', (pl and pl.fxname) or 'No FX' end   -- (the parameter, under the FX's name)
  local dim = (ink & 0xFFFFFF00) | 0x80                                  -- the reading's discreet color
  local function small(t, cx, ty, maxw)                                  -- a small, discreet text
    local ps = push_bold(reg_font, PERF_METER_LVL_FONT)
    t = fit_text(t, maxw)
    ig.DrawList_AddText(dl, math.floor(cx - ig.CalcTextSize(ctx, t) / 2), math.floor(ty), dim, t)
    if ps then ig.PopFont(ctx) end
  end
  local fh = lh + 4
  local function framed(t, ty)                                           -- the rack's name in a frame
    ig.DrawList_AddRectFilled(dl, x, ty, x + w, ty + fh, rc.name_bg, 3)
    ig.DrawList_AddRect(dl, x, ty, x + w, ty + fh, rc.border, 3, 0, 1)
    label(t, x + w / 2, ty + 2, w - 8)
  end
  local horiz = shape == 'side' or shape == 'mid'                        -- (correlation, balance: lying down, one row high)
  local fy1, fy2 = y, y + h
  if horiz then                                                          -- no room for frames of their own: the labels sit in the meter's frame
  elseif show_rack then
    framed((pm.caption and pm.caption ~= '') and pm.caption or perf_meter_rack_name(tr), fy1)
    fy1 = fy1 + fh + 2
  end
  if horiz then
  elseif show_pt or show_rd then                                         -- the point, and under it the reading (smaller, discreet)
    local fb = 4 + (show_pt and lh or 0) + (show_rd and (lhs + (show_pt and 1 or 0)) or 0)
    fy2 = fy2 - fb
    ig.DrawList_AddRectFilled(dl, x, fy2, x + w, fy2 + fb, rc.name_bg, 3)
    ig.DrawList_AddRect(dl, x, fy2, x + w, fy2 + fb, rc.border, 3, 0, 1)
    local ly = fy2 + 2
    if show_pt then label(ptname, x + w / 2, ly, w - 8); ly = ly + lh + 1 end
    if show_rd then small(rdname, x + w / 2, ly, w - 8) end
    fy2 = fy2 - 2
  end
  ig.DrawList_AddRectFilled(dl, x, fy1, x + w, fy2, rc.sec_bg, 4)                -- the meter's frame
  ig.DrawList_AddRect(dl, x, fy1, x + w, fy2, rc.border, 4, 0, 1)
  local top, bot = fy1 + 4, fy2 - 4
  if horiz and (show_rack or show_pt or show_rd) then                    -- the rack's name left, the reading in the middle, the point right
    local nm = (pm.caption and pm.caption ~= '') and pm.caption or perf_meter_rack_name(tr)
    local pn = ptname
    local ps = push_bold(reg_font, PERF_METER_LVL_FONT)
    local rdw = show_rd and ig.CalcTextSize(ctx, rdname) or 0
    if ps then ig.PopFont(ctx) end
    local side = (w - 12 - rdw - 8) / 2
    if show_rd and side < 24 then show_rd, side = false, (w - 12) / 2 end   -- (no room for it)
    if not show_rd then side = (w - 12) / 2 end
    if show_rack then
      ig.DrawList_AddText(dl, math.floor(x + 6), math.floor(top - 1), txt, fit_text(nm, show_pt and side or (w - 12)))
    end
    if show_pt then
      local t = fit_text(pn, show_rack and side or (w - 12))
      ig.DrawList_AddText(dl, math.floor(x + w - 6 - ig.CalcTextSize(ctx, t)), math.floor(top - 1), txt, t)
    end
    if show_rd then small(rdname, x + w / 2, top - 1 + (lh - lhs) / 2, w - 12) end
    top = top + lh + 2
  end
  local lvl_y
  if show_lvl then bot = bot - lhs; lvl_y = bot; bot = bot - 1 end
  -- the bars as one group in the middle, with a comfortable margin to the edges: a stereo meter's two bars are apart by
  -- half a bar's width at least. The scale is marks only: a short line across each bar's edges (the 0 over the bar)
  local MG, EXT = 8, 3                                                   -- the margin to the control's edge, the marks' reach
  local bw, gx, x2
  if mono or shape ~= 'db' then
    bw = math.min(w - 2 * (MG + EXT), METER_W * 1.6)
    gx = x + (w - bw) / 2
  else
    bw = math.min((w - 2 * MG) / 2.5, METER_W * 0.8)
    gx = x + (w - 2.5 * bw) / 2
    x2 = gx + 1.5 * bw
  end
  bw = math.max(bw, 3)
  local by1 = top
  local two = shape == 'db' and not mono                                 -- two bars (left, right)
  if shape == 'db' and (rd == 'peak' or rd == 'tp' or rd == 'plug') then                  -- the clip squares
    local cc = function(on) return on and 0xFF2020FF or T.clip_off end
    if mono then ig.DrawList_AddRectFilled(dl, gx, by1, gx + bw, by1 + CLIP_H, cc(clip[1] or clip[2]), 2)
    else
      ig.DrawList_AddRectFilled(dl, gx, by1, gx + bw, by1 + CLIP_H, cc(clip[1]), 2)
      ig.DrawList_AddRectFilled(dl, x2, by1, x2 + bw, by1 + CLIP_H, cc(clip[2]), 2)
    end
    by1 = by1 + CLIP_H + 2
  end
  if ms then                                                             -- the letters over the two bars
    label('M', gx + bw / 2, by1, bw + 2)
    label('S', x2 + bw / 2, by1, bw + 2)
    by1 = by1 + lh + 1
  end
  local by2 = bot
  if by2 - by1 > 8 then
    local xs = (shape ~= 'db' or mono) and { gx } or { gx, x2 }
    -- the marks across the bars: ticks = values, f = where a value is (0..1 from the bottom), the 0 one apart: over the bar
    local function marks(ticks, f, zero, zv)
      for _, v in ipairs(ticks) do
        if (v == zv) == zero and f(v) then
          local ty = math.floor(by2 - f(v) * (by2 - by1)) + 0.5
          for _, bx in ipairs(xs) do ig.DrawList_AddLine(dl, bx - EXT, ty, bx + bw + EXT, ty, txt, 1) end
        end
      end
    end
    local function dbf(v) return (v >= METER_MIN and v <= METER_MAX) and meter_frac(v) or nil end
    if shape == 'db' then
      if show_scale then marks(PERF_METER_TICKS, dbf, false, 0) end
      if mono then
        draw_bar(dl, gx, by1, by2, bw, math.max(lv[1], lv[2]), math.max(hold[1], hold[2]), clip[1] or clip[2])
      else
        draw_bar(dl, gx, by1, by2, bw, lv[1], hold[1], clip[1])
        draw_bar(dl, x2, by1, by2, bw, lv[2], hold[2], clip[2])
      end
      if show_scale then marks(PERF_METER_TICKS, dbf, true, 0) end
    elseif shape == 'up' then                                            -- crest (0 .. 30)
      local lo, hi = 0, 30
      local ticks = { 0, 6, 12, 18, 24, 30 }
      if pl and pl.lo then lo, hi, ticks = pl.lo, pl.hi, pl.ticks end
      local function f(v) return (v - lo) / (hi - lo) end
      if show_scale then marks(ticks, f, false, 0) end
      ig.DrawList_AddRectFilled(dl, gx, by1, gx + bw, by2, T.meter_bg, 2)
      ig.DrawList_AddRectFilled(dl, gx, by2 - f(val) * (by2 - by1), gx + bw, by2, 0x40C060FF)
      if show_scale then marks(ticks, f, true, 0) end
    else                                                                 -- correlation (-1 .. +1) or balance (-12 .. +12 dB): lying down
      local lo, hi = -12, 12
      local ticks = { -12, -6, 6, 12 }
      if shape == 'mid' then lo, hi, ticks = -1, 1, { -1, -0.5, 0.5, 1 } end
      local bh = math.min(12, by2 - by1)
      local cy = (by1 + by2) / 2
      local sx1, sx2 = x + MG, x + w - MG
      local function f(v) return math.floor(sx1 + (v - lo) / (hi - lo) * (sx2 - sx1)) + 0.5 end
      local function tick(v) ig.DrawList_AddLine(dl, f(v), cy - bh / 2 - EXT, f(v), cy + bh / 2 + EXT, txt, 1) end
      if show_scale then for _, v in ipairs(ticks) do tick(v) end end
      ig.DrawList_AddRectFilled(dl, sx1, cy - bh / 2, sx2, cy + bh / 2, T.meter_bg, 2)
      ig.DrawList_AddRectFilled(dl, math.min(f(0), f(val)), cy - bh / 2, math.max(f(0), f(val)), cy + bh / 2,
                                (shape == 'mid' and val < 0) and 0xE04040FF or 0x40C060FF)
      if show_scale then tick(0) end
    end
  end
  if show_lvl then                                               -- the levels (a smaller text, read again 4 times a second)
    local cm = PERF_METER_LV[c.id]
    if not cm then cm = { t = -1 } ; PERF_METER_LV[c.id] = cm end
    local now = reaper.time_precise()
    if now - cm.t >= 0.25 or cm.two ~= two then
      local function num(db) return db <= -100 and '-inf' or ('%.1f'):format(db) end
      cm.t, cm.two = now, two
      if shape == 'db' then cm.a, cm.b = num(two and lv[1] or math.max(lv[1], lv[2])), num(lv[2])
      elseif shape == 'up' then cm.a = pl and pl.text ~= '' and pl.text or ('%.1f'):format(val)
      elseif shape == 'mid' then cm.a = ('%.2f'):format(val)
      else cm.a = ('%+.1f'):format(val) end
    end
    local ps = push_bold(reg_font, PERF_METER_LVL_FONT)
    if two then
      label(cm.a, gx + bw / 2, lvl_y, 2 * bw)
      label(cm.b, x2 + bw / 2, lvl_y, 2 * bw)
    else label(cm.a, x + w / 2, lvl_y, w - 2 * MG) end
    if ps then ig.PopFont(ctx) end
  end
  ig.DrawList_PopClipRect(dl)
  if pushed then ig.PopFont(ctx) end
  if not design then                                            -- a click resets the peak hold and the clip squares
    ig.SetCursorScreenPos(ctx, x, y)
    ig.InvisibleButton(ctx, '##mt' .. c.id, w, h)
    if ig.IsItemClicked(ctx, 0) then
      reset_markers()
      for _, k in pairs(PERF_METER_SCS) do k.hold, k.clip = { -150, -150 }, { false, false } end
      for _, k in pairs(PERF_METER_PL) do k.hold, k.clip = { -150, -150 }, { false, false } end
    end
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
-- the control turns wide (flat: one cell high) or tall with its reading, kept inside the grid (outside it a control is not shown)
function perf_meter_turn(c, flat)
  if flat and c.ch > c.cw then c.cw, c.ch = c.ch, 1 elseif not flat and c.cw > c.ch then c.cw, c.ch = 1, c.cw end
  local g = PERF_GRID
  if g then
    c.cw, c.ch = math.min(c.cw, g.cols), math.min(c.ch, g.rows)
    c.col, c.row = clamp(c.col, 0, g.cols - c.cw), clamp(c.row, 0, g.rows - c.ch)
  end
end

-- the FX meter's FX and parameter (the parameters named like a meter, or all of them)
function perf_meter_plug_options(c, COL)
  local pm = c.params
  local tr = pm.mrack and perf_track(pm.mrack)
  if not tr then return end
  field_caption('FX', COL)
  local fxm = fx_guid_map(tr)
  local cur = pm.pfx and fxm[pm.pfx] and (select(2, reaper.TrackFX_GetFXName(tr, fxm[pm.pfx], '')):gsub('^%w+: ', '')) or nil
  ig.SetNextItemWidth(ctx, field_right())
  if ig.BeginCombo(ctx, '##pfx', cur or 'Choose an FX...') then
    for i = 0, reaper.TrackFX_GetCount(tr) - 1 do
      local g = reaper.TrackFX_GetFXGUID(tr, i)
      local nm = (select(2, reaper.TrackFX_GetFXName(tr, i, '')):gsub('^%w+: ', ''))
      if ig.Selectable(ctx, nm .. '##pf' .. g, g == pm.pfx) then pm.pfx, pm.pidx = g, nil; perf_save('Change a control') end
    end
    ig.EndCombo(ctx)
  end
  field_caption('Parameter', COL)
  local fxi = pm.pfx and fxm[pm.pfx]
  local pcur = fxi and pm.pidx and select(2, reaper.TrackFX_GetParamName(tr, fxi, pm.pidx, '')) or nil
  ig.SetNextItemWidth(ctx, field_right())
  if ig.BeginCombo(ctx, '##pidx', pcur or (fxi and 'Choose a parameter...' or 'Choose an FX first')) then
    if fxi then
      local n = 0
      for i = 0, reaper.TrackFX_GetNumParams(tr, fxi) - 1 do
        local nm = select(2, reaper.TrackFX_GetParamName(tr, fxi, i, ''))
        if pm.pall or i == pm.pidx or perf_meter_is_meter(nm) then
          n = n + 1
          if ig.Selectable(ctx, nm .. '##pp' .. i, i == pm.pidx) then pm.pidx = i; perf_save('Change a control') end
        end
      end
      if n == 0 then ig.TextDisabled(ctx, 'No meter-like parameter: use Show all.') end
    end
    ig.EndCombo(ctx)
  end
  local rv, v = ig.Checkbox(ctx, 'Show all parameters (not only meter-like names)', pm.pall == true)
  if rv then pm.pall = v; perf_save('Change a control') end
  ig.PushTextWrapPos(ctx, 0)
  ig.TextDisabled(ctx, 'REAPER does not say which parameters are meters, so they are listed by name (meter, level, reduction, GR, peak, RMS, VU...). A dB value is drawn as a level, gain reduction as a bar from 0 up, anything else as its position.')
  ig.PopTextWrapPos(ctx)
end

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
  if k then
    pm.mpt = k
    if (k == 'sc' or k == 'fx') and PERF_METER_SHAPE[pm.mrd or 'peak'] ~= 'db' then pm.mrd = 'peak'; perf_meter_turn(c, false) end
    perf_save('Change a control')
  end
  if pm.mpt == 'sc' then                                         -- the key of which FX; only the peak can be read there
    field_caption('Key of', COL)
    local tr = pm.mrack and perf_track(pm.mrack)
    local list, cur = {}, nil
    if tr then
      local map, fxm = sc_read(tr), fx_guid_map(tr)
      for g in pairs(map) do
        local fxi = fxm[g]
        if fxi then
          local _, nm = reaper.TrackFX_GetFXName(tr, fxi, '')
          list[#list + 1] = { g, (nm:gsub('^%w+: ', '')), fxi }
          if g == pm.mfx then cur = list[#list][2] end
        end
      end
      table.sort(list, function(a, b) return a[3] < b[3] end)
    end
    ig.SetNextItemWidth(ctx, field_right())
    if ig.BeginCombo(ctx, '##mfx', cur or (#list == 0 and 'No FX with a key' or 'Choose an FX...')) then
      for _, it in ipairs(list) do
        if ig.Selectable(ctx, it[2] .. '##mf' .. it[1], it[1] == pm.mfx) then pm.mfx = it[1]; perf_save('Change a control') end
      end
      ig.EndCombo(ctx)
    end
    ig.PushTextWrapPos(ctx, 0)
    ig.TextDisabled(ctx, 'The level of the key signal this FX listens to. Peak only.')
    ig.PopTextWrapPos(ctx)
  elseif pm.mpt == 'fx' then
    perf_meter_plug_options(c, COL)
  else
  field_caption('Reading', COL)
  k = perf_meter_combo('mrd', PERF_METER_RDS, pm.mrd or 'peak')
  if k then
    pm.mrd = k
    perf_meter_turn(c, PERF_METER_SHAPE[k] == 'side' or PERF_METER_SHAPE[k] == 'mid')
    perf_save('Change a control')
  end
  end
  if pm.mpt ~= 'sc' and pm.mpt ~= 'fx' and PERF_METER_SHAPE[pm.mrd or 'peak'] == 'db' then              -- Mid / Side instead of Left / Right, for any of these readings
    local rv, v = ig.Checkbox(ctx, 'Mid / Side instead of Left / Right', pm.ms == true)
    if rv then pm.ms = v; perf_save('Change a control') end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'The bars show the sum of the channels (Mid) and their difference (Side). Measured only while a meter asks for it.') end
  end
  local bit = pm.mpt ~= 'sc' and pm.mpt ~= 'fx' and perf_meter_bit(pm.mrd or 'peak', pm.ms == true and PERF_METER_SHAPE[pm.mrd or 'peak'] == 'db')
  if bit and pm.mrack then                                       -- an extra measurement: how many meters ask for it
    local tr = perf_track(pm.mrack)
    local mm = tr and meters[reaper.GetTrackGUID(tr)]
    if mm then
      local n = meter_asked(mm, (pm.mpt or 'out') == 'in' and 0 or 1, bit)
      ig.PushTextWrapPos(ctx, 0)
      ig.TextDisabled(ctx, ('Measured for %d meter%s on this rack and point. Nothing is measured when no meter asks.'):format(n, n == 1 and '' or 's'))
      ig.PopTextWrapPos(ctx)
    end
  end
  for _, o in ipairs({ { 'srack', 'Show the rack\'s name (top)', true }, { 'spoint', 'Show the point (bottom)', true }, { 'srd', 'Show the reading (under the point)', true },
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
