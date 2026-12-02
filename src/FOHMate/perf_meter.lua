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
                   { 'bal', 'Balance', 'Left against right (slow RMS), in dB: the bar goes toward the louder side.' },
                   { 'lufsm', 'LUFS momentary', 'The loudness of the last 400 ms (K-weighted, ITU-R BS.1770), both channels together. Measured only while a meter asks for it.' },
                   { 'lufss', 'LUFS short-term', 'The loudness of the last 3 seconds. Measured only while a meter asks for it.' },
                   { 'lufsi', 'LUFS integrated', 'The loudness since the last reset (a click on a meter), gated as the standard says: blocks under -70 LUFS and under the average minus 10 LU are left out. Measured only while a meter asks for it.' } }
PERF_METER_LUFS_TICKS = { 0, -14, -23, -40, -60 }                      -- the scale of a loudness meter: -60 .. 0
PERF_METER_DRWS = { { '3', '3 seconds' }, { '10', '10 seconds' }, { '30', '30 seconds' }, { '0', 'Since the last reset' } }
-- how each reading is drawn: db bars (left / right), a single bar from 0 up (crest), a bar around the middle (corr), a
-- sideways bar (bal); and the extra measurement it asks the JSFX for (1 true peak, 2 correlation sums)
PERF_METER_SHAPE = { peak = 'db', tp = 'db', rmsf = 'db', rmss = 'db', crest = 'up', corr = 'mid', bal = 'side', lufsm = 'db', lufss = 'db', lufsi = 'db' }
-- the extra measurement a reading asks the JSFX for (bits: 1 true peak, 2 L x R sums, 4 mid / side peak, 8 mid / side true peak)
function perf_meter_bit(rd, ms)
  if rd:sub(1, 4) == 'lufs' then return 16 end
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
PERF_METER_LFS = { s = { 9, 7 }, m = { 11, 9 }, l = { 13, 11 } }       -- the label sizes to choose from (Small is the original)
PERF_METER_LFSL = { { 's', 'Small' }, { 'm', 'Medium' }, { 'l', 'Large' } }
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

-- The FX meter (the Point 'FX meter'): the signal just before and just after one FX, measured by two extra meter JSFX that sit
-- around it in the rack's chain (hidden like the rack's own two). They exist only while a meter asks for them (the scan removes
-- them a few seconds after the last meter stops asking), because they cost CPU. Block of a tap in gmem: after the racks' blocks.
FXTAP_BASE = 256 * STRIDE                                              -- (the racks' blocks come first)
FXTAP_ST = {}                                                          -- per metered FX: the readings
FXTAP_SEEN = {}                                                        -- per metered FX: when a meter last asked
function fxtap_base(slot, stage) return FXTAP_BASE + (slot * 8 + stage - 2) * 16 end

-- the taps of a rack: { [fx index] = stage } (stage 2 + 2k before an FX, 3 + 2k after it)
function fxtap_scan(tr)
  local t = {}
  for fx = 0, reaper.TrackFX_GetCount(tr) - 1 do
    local _, name = reaper.TrackFX_GetFXName(tr, fx, '')
    if name:find(METER_NAME, 1, true) then
      local stage = math.floor(reaper.TrackFX_GetParam(tr, fx, 1) + 0.5)
      if stage >= 2 then t[fx] = stage end
    end
  end
  return t
end

-- the stage of the tap before the FX at index fxi when both its taps are in place (right before and right after it)
function fxtap_pre(taps, fxi)
  local a, b = taps[fxi - 1], taps[fxi + 1]
  if a and b and a % 2 == 0 and b == a + 1 then return a end
end

function fxtap_add(tr, slot, fxi, taps)
  local used = {}
  for _, st in pairs(taps) do used[st] = true end
  local stage
  for k = 0, 3 do if not used[2 + 2 * k] and not used[3 + 2 * k] then stage = 2 + 2 * k; break end end
  if not stage then return end
  local i1 = add_meter(tr, stage, slot)
  if i1 then move_fx(tr, i1, fxi) end                                  -- before the FX (which moves one place down)
  local i2 = add_meter(tr, stage + 1, slot)
  if i2 then move_fx(tr, i2, fxi + 2) end                              -- after it
end

-- the scan: taps nobody asks for, or that lost their FX (deleted, moved), go away; a rack's slot is kept up to date
function fxtap_sweep(tr, slot)
  local taps = fxtap_scan(tr)
  if next(taps) == nil then return end
  local now = reaper.time_precise()
  local keep = {}
  if not S.no_meters then
    for fx, st in pairs(taps) do
      if st % 2 == 0 and fxtap_pre(taps, fx + 1) then
        local g = reaper.TrackFX_GetFXGUID(tr, fx + 1)
        if now - (FXTAP_SEEN[g] or -100) < 3 then keep[fx], keep[fx + 2] = true, true end
      end
    end
  end
  local gone = {}
  for fx in pairs(taps) do
    if keep[fx] then
      if math.floor(reaper.TrackFX_GetParam(tr, fx, 0) + 0.5) ~= slot then reaper.TrackFX_SetParam(tr, fx, 0, slot) end
    else gone[#gone + 1] = fx end
  end
  table.sort(gone, function(a, b) return a > b end)
  for _, fx in ipairs(gone) do reaper.TrackFX_Delete(tr, fx) end
end

-- what a meter on one FX reads: { name, b = before, a = after } each with lv, hold, clip (peak) and rf, rs (RMS), or nil
-- while the taps are not there yet (they are added here, at most once a second)
function perf_meter_fx(c, tr, slot)
  local pm = c.params
  local fxi = pm.pfx and fx_guid_map(tr)[pm.pfx]
  if not fxi then return nil end
  local now = reaper.time_precise()
  FXTAP_SEEN[pm.pfx] = now
  local k = FXTAP_ST[pm.pfx]
  if not k then
    local function side() return { lv = { -150, -150 }, hold = { -150, -150 }, clip = { false, false }, rf = { -150, -150 }, rs = { -150, -150 } } end
    k = { b = side(), a = side(), t = -10, f = 0 }
    FXTAP_ST[pm.pfx] = k
  end
  k.name = (select(2, reaper.TrackFX_GetFXName(tr, fxi, '')):gsub('^%w+: ', ''))
  if S.no_meters then return k end
  if k.f == FRAME then return k.pre and k or nil end
  k.f = FRAME
  if now - k.t >= 0.5 then                                               -- are the taps in place? (twice a second)
    k.t = now
    local taps = fxtap_scan(tr)
    k.pre = fxtap_pre(taps, fxi)
    if not k.pre and now - (k.add or -10) >= 1 then
      k.add = now
      fxtap_add(tr, slot, fxi, taps)
      k.pre = fxtap_pre(fxtap_scan(tr), (fx_guid_map(tr)[pm.pfx]))
    end
  end
  if not k.pre then return nil end
  local dt = clamp(now - (k.tp or now), 0, 0.25)
  k.tp = now
  local fall = METER_FALL * dt
  for sd, stage in pairs({ b = k.pre, a = k.pre + 1 }) do
    local pl, pr, _, sl, sr, n = read_stage(fxtap_base(slot, stage))
    local s = k[sd]
    local d1, d2 = amp_to_db(pl), amp_to_db(pr)
    s.lv[1], s.lv[2] = math.max(d1, s.lv[1] - fall), math.max(d2, s.lv[2] - fall)
    mark(s.hold, s.clip, 1, d1); mark(s.hold, s.clip, 2, d2)
    rms_smooth(s.rf, s.rs, { sl, sr }, n, dt)
  end
  return k
end
-- The dynamic range along a meter: the highest peak (top) and the lowest level (bottom: the fast RMS, above -70 so silence does not
-- count) of each channel over a window, kept in buckets of 0.1 s. win: seconds, 0 = since the last reset.
PERF_METER_DR = {}
function perf_meter_dr(c, m, sfx, win)
  local d = PERF_METER_DR[c.id]
  if not d then d = { buf = {}, b0 = 1, tb = 0, top = {}, bot = {}, sp = { -150, -150 }, sr = { 1e9, 1e9 } }; PERF_METER_DR[c.id] = d end
  if d.f == FRAME then return d end
  d.f = FRAME
  local now = reaper.time_precise()
  local lv, rf = m['lv' .. sfx], m['rf' .. sfx]
  local cur = d.cur
  if not cur then cur = { pk = { -150, -150 }, rm = { 1e9, 1e9 } }; d.cur = cur end
  for i = 1, 2 do
    if lv[i] > cur.pk[i] then cur.pk[i] = lv[i] end
    if rf[i] > -70 and rf[i] < cur.rm[i] then cur.rm[i] = rf[i] end
  end
  if now - d.tb >= 0.1 then
    d.tb = now
    d.buf[#d.buf + 1] = { now, cur.pk[1], cur.pk[2], cur.rm[1], cur.rm[2] }
    for i = 1, 2 do
      d.sp[i] = math.max(d.sp[i], cur.pk[i])
      d.sr[i] = math.min(d.sr[i], cur.rm[i])
    end
    d.cur = nil
    local buf = d.buf
    while buf[d.b0] and now - buf[d.b0][1] > 30 do d.b0 = d.b0 + 1 end
    if d.b0 > 400 then local nb = {}; for i = d.b0, #buf do nb[#nb + 1] = buf[i] end; d.buf, d.b0 = nb, 1; buf = nb end
    local top, bot = { -150, -150 }, { 1e9, 1e9 }
    if win == 0 then top, bot = { d.sp[1], d.sp[2] }, { d.sr[1], d.sr[2] }
    else
      for i = #buf, d.b0, -1 do
        local e = buf[i]
        if now - e[1] > win then break end
        top[1], top[2] = math.max(top[1], e[2]), math.max(top[2], e[3])
        bot[1], bot[2] = math.min(bot[1], e[4]), math.min(bot[2], e[5])
      end
    end
    for i = 1, 2 do
      if top[i] > -149 and bot[i] < 1e8 then d.top[i], d.bot[i] = top[i], math.min(bot[i], top[i]) else d.top[i], d.bot[i] = nil, nil end
    end
  end
  return d
end

-- a rack's meter readings of this frame (read once a frame whoever asks first)
function perf_meter_state(tr, slot)
  local m0 = meters[reaper.GetTrackGUID(tr)]
  if m0 and m0.f == FRAME then return m0 end
  local info = chain_info(tr)
  return meter_update(tr, slot, info.in_fx, info.out_fx)
end

-- Meter readings a display value box can show (Parameter link window > FOH-Mate > Controls > page > meter): { key, name, unit, bit }.
-- bit: the extra measurement it asks the meter JSFX for.
PERF_METER_KEYS = { { 'peakl', 'Peak left', 'dB' }, { 'peakr', 'Peak right', 'dB' }, { 'tp', 'True peak', 'dB', 1 },
                    { 'rmsf', 'RMS fast', 'dB' }, { 'rmss', 'RMS slow', 'dB' }, { 'crest', 'Crest factor', 'dB' },
                    { 'corr', 'Correlation', '', 2 }, { 'bal', 'Balance', 'dB' },
                    { 'lufsm', 'LUFS momentary', 'LUFS', 16 }, { 'lufss', 'LUFS short-term', 'LUFS', 16 }, { 'lufsi', 'LUFS integrated', 'LUFS', 16 },
                    { 'drspan', 'Dynamic range', 'dB' }, { 'drtop', 'Range top (highest peak)', 'dB' }, { 'drbot', 'Range bottom (lowest level)', 'dB' } }

-- the text of a reading of a meter control for a value box (pm.msrc: the meter's id, pm.mkey: the reading): { text, name, base } or nil
-- when the meter is gone or its point is not one of the rack's (Sidechain and FX meter points: not yet). Asks for the measurement.
function perf_meter_value(c)
  local pm = c.params
  local mc = pm.msrc and perf_find(pm.msrc)
  if not mc or mc.type ~= 'meter' or S.no_meters then return nil end
  local mp = mc.params
  local tr = mp.mrack and perf_track(mp.mrack)
  local slot = tr and perf_meter_slot(tr)
  local pt = mp.mpt or 'out'
  if not slot or (pt ~= 'in' and pt ~= 'out') then return nil end
  local info = perf_meter_find(PERF_METER_KEYS, pm.mkey)
  local m = perf_meter_state(tr, slot)
  local st = pt == 'in' and 0 or 1
  local sfx = pt == 'in' and '_in' or '_out'
  if info[4] then meter_want(m, st, info[4]) end
  local k = pm.mkey
  local v                                                                  -- the number (nil: nothing to show yet)
  local function mx(a) return math.max(a[1], a[2]) end
  if k == 'peakl' then v = m['lv' .. sfx][1]
  elseif k == 'peakr' then v = m['lv' .. sfx][2]
  elseif k == 'tp' then v = mx(m['tp' .. sfx])
  elseif k == 'rmsf' then v = mx(m['rf' .. sfx])
  elseif k == 'rmss' then v = mx(m['rs' .. sfx])
  elseif k == 'crest' then
    local pk, rm = mx(m['lv' .. sfx]), mx(m['rs' .. sfx])
    v = (pk > -100 and rm > -100) and clamp(pk - rm, 0, 60) or 0
  elseif k == 'corr' then
    local cs = m['cs' .. sfx]
    local den = math.sqrt(cs[1] * cs[2])
    v = den > 1e-12 and clamp(cs[3] / den, -1, 1) or 0
  elseif k == 'bal' then
    local rs = m['rs' .. sfx]
    v = (rs[1] > -100 or rs[2] > -100) and (math.max(rs[2], -100) - math.max(rs[1], -100)) or 0
  elseif k == 'lufsm' then v = m['lk' .. sfx].mom
  elseif k == 'lufss' then v = m['lk' .. sfx].short
  elseif k == 'lufsi' then v = m['lk' .. sfx].int
  else                                                                     -- the dynamic range of the meter (its window)
    local d = perf_meter_dr(mc, m, sfx, tonumber(mp.drw or '3') or 3)
    local t, b
    for i = 1, 2 do if d.top[i] then t, b = math.max(t or -150, d.top[i]), math.min(b or 1e9, d.bot[i]) end end
    if t then v = (k == 'drtop' and t) or (k == 'drbot' and b) or (t - b) end
  end
  local text
  if v == nil then text = '-'
  elseif k == 'corr' then text = ('%.2f'):format(v)
  elseif k == 'bal' then text = ('%+.1f dB'):format(v)
  elseif v <= -100 then text = '-inf ' .. info[3]
  else text = ('%.1f %s'):format(v, info[3]) end
  return { text = text:gsub('%s+$', ''), name = info[2] .. ' (' .. perf_meter_rack_name(tr) .. ')', base = track_color(tr) }
end

-- "FOH-Mate > Meter c12 (Rack, Input) > LUFS integrated" for the Inspector
function perf_meter_link_text(pm)
  local mc = pm.msrc and perf_find(pm.msrc)
  if not mc or mc.type ~= 'meter' then return nil end
  local tr = mc.params.mrack and perf_track(mc.params.mrack)
  local pt = perf_meter_find(PERF_METER_PTS, mc.params.mpt or 'out')[2]
  return ('FOH-Mate  >  Meter %s (%s, %s)  >  %s'):format(mc.id, tr and perf_meter_rack_name(tr) or '?', pt, perf_meter_find(PERF_METER_KEYS, pm.mkey)[2])
end

-- The parameter link window (the tree, under the racks): FOH-Mate > Controls > page > meter > its readings, for a display value box.
-- X: what draw_tree gives (its row drawing and the places of its lines).
function perf_meter_tree_rows(X)
  local c = perf_find(CPICK.for_id)
  if not c or (c.type ~= 'valuebox' and c.type ~= 'encoder' and c.type ~= 'slider') then return end
  local show_meters = c.type == 'valuebox'                              -- (a meter's readings are for display only)
  local P = X.P
  local function branch(key, depth, name, children)
    local opened = P.open[key] == true
    X.draw_row({ id = key, depth = depth, h = X.h_grp, font = sect_font, size = SECT_FONT_SIZE, col = X.TXT, arrow = true, open = opened,
                 check = true, nobox = true, name = name, on_toggle = function() P.open[key] = not opened end })
    if opened then
      local y1 = X.lastbot()
      X.rowmid[depth + 1] = nil
      children()
      if X.rowmid[depth + 1] then X.guide(X.cxof(depth) - X.aw / 2 - 4, y1, X.rowmid[depth + 1]) end
    end
  end
  local opened = P.open['FM'] == true
  X.draw_row({ id = 'FM', h = X.h_rack, font = head_font, size = HEAD_FONT_SIZE, arrow = true, open = opened, name = 'FOH-Mate', col = X.TXT,
               on_toggle = function() P.open['FM'] = not opened end })
  if not opened then return end
  local y0 = X.lastbot()
  X.rowmid[0] = nil
  branch('FM:ctl', 0, 'Controls', function()
    local any = false
    for _, pg in ipairs(PERF_PAGES) do
      local list = {}
      for _, k in ipairs(PERF_CTLS) do
        if k.page == pg.id and ((k.type == 'meter' and show_meters) or k.type == 'xy') then list[#list + 1] = k end
      end
      if #list > 0 then
        any = true
        branch('FM:pg:' .. pg.id, 1, pg.name, function()
          for _, k in ipairs(list) do
            if k.type == 'xy' then
              local bh = ({ basic = 'Basics', inertia = 'Inertia', spring = 'Spring' })[k.params.behav or 'basic']
              branch('FM:x:' .. k.id, 2, ('XY pad %s  (%s)'):format(k.id, bh), function()
                local props = perf_props_of(k)
                for _, p in ipairs(props) do
                  local key = 'X:' .. k.id .. ':' .. p[1]
                  X.draw_row({ id = key, sel = key, depth = 3, h = X.h_par, check = true, nobox = true, name = p[2], col = X.TXT })
                end
                if #props == 0 then
                  X.draw_row({ id = 'FM:np:' .. k.id, depth = 3, h = X.h_par, check = true, nobox = true,
                               name = 'No physics: set Inertia or Spring in its Inspector', col = T.dim })
                end
              end)
            else
              local tr = k.params.mrack and perf_track(k.params.mrack)
              local pt = perf_meter_find(PERF_METER_PTS, k.params.mpt or 'out')[2]
              local ok = tr ~= nil and (k.params.mpt == 'in' or k.params.mpt == 'out' or k.params.mpt == nil)
              branch('FM:m:' .. k.id, 2, ('Meter %s  (%s, %s)'):format(k.id, tr and perf_meter_rack_name(tr) or 'no rack', pt), function()
                for _, it in ipairs(PERF_METER_KEYS) do
                  local key = 'M:' .. k.id .. ':' .. it[1]
                  X.draw_row({ id = key, sel = ok and key or nil, depth = 3, h = X.h_par, check = true, nobox = true,
                               name = it[2] .. (ok and '' or '  (only a meter on Input or Output)'), col = ok and X.TXT or T.dim })
                end
              end)
            end
          end
        end)
      end
    end
    if not any then X.draw_row({ id = 'FM:none', depth = 1, h = X.h_par, check = true, nobox = true, name = 'Nothing to link on the panel yet.', col = T.dim }) end
  end)
  if X.rowmid[0] then X.guide(X.L + X.aw / 2, y0, X.rowmid[0]) end
end

-- the row picked in the link window ('M:<meter id>:<reading>'): the value box shows that reading. Returns true when it was one.
function perf_meter_pick_key(key)
  local kind, id, what = key:match('^([MX]):([^:]+):(.+)$')
  if not kind then return false end
  local c = perf_find(CPICK.for_id)
  if c then
    local pm = c.params
    pm.tr, pm.fx, pm.idx, pm.pname, pm.row = nil, nil, nil, nil, nil
    pm.msrc, pm.mkey, pm.psrc, pm.pkey, pm.macro = nil, nil, nil, nil, nil
    if kind == 'M' then pm.msrc, pm.mkey = id, what else pm.psrc, pm.pkey = id, what end
    if c.type == 'valuebox' then pm.editable = false end
    perf_save('Link a control')
  end
  CPICK.win = false
  return true
end

function perf_meter(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  local tr = pm.mrack and perf_track(pm.mrack)
  local slot = tr and perf_meter_slot(tr)
  if pm.mrd == 'ms' then pm.mrd, pm.ms = 'rmss', true end              -- (Mid / Side used to be a reading of its own)
  local pt, rd = (pm.mpt or 'out'), (pm.mrd or 'peak')
  if pt == 'sc' then rd = 'peak' end                                      -- (the key can only be read as a peak)
  if pt == 'fx' and not (rd == 'peak' or rd == 'rmsf' or rd == 'rmss') then rd = 'peak' end   -- (the FX meter: peak or RMS)
  local grey = (ink & 0xFFFFFF00)
  local live = slot ~= nil
  local rc = live and rack_colors(track_color(tr), false)
  if not live then
    ig.DrawList_AddRectFilled(dl, x, y, x + w, y + h, grey | 0x10, 4)
    ig.DrawList_AddRect(dl, x, y, x + w, y + h, grey | 0x30, 4, 0, 1)
  end
  if selected then ig.DrawList_AddRect(dl, x - PERF_SEL_PAD, y - PERF_SEL_PAD, x + w + PERF_SEL_PAD, y + h + PERF_SEL_PAD, sel_col, 6, 0, 2) end
  local FS = PERF_METER_LFS[pm.lfs or 's'] or PERF_METER_LFS.s            -- the size of the labels: the rack's name and the point (1), the reading (2)
  local pushed = push_bold(reg_font, FS[1])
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
    m = perf_meter_state(tr, slot)
  else
    m = meters[reaper.GetTrackGUID(tr)] or new_meter_state()
  end
  local io_in, io_out = rack_io(tr)
  local st = (pt == 'in') and 0 or 1
  local sfx = (pt == 'in') and '_in' or '_out'
  local shape = PERF_METER_SHAPE[rd] or 'db'
  local fx = pt == 'fx' and perf_meter_fx(c, tr, slot)                   -- the FX meter: before / after one FX
  local fxs = pm.fxs or 'after'
  if pt == 'fx' and fxs == 'change' then shape = 'side' end
  local vchange = pt == 'fx' and fxs == 'change' and pm.fxv == true       -- the change standing up: a bar around the middle, up = gain, down = reduction
  local lufs = rd:sub(1, 4) == 'lufs' and pt ~= 'sc' and pt ~= 'fx'                  -- a loudness meter
  local mono_pt = (pt == 'in' and io_in or io_out) == W_MONO                -- (a mono point has no sides)
  local ms = pm.ms == true and shape == 'db' and pt ~= 'sc' and pt ~= 'fx' and not lufs and not mono_pt                            -- Mid / Side instead of Left / Right
  local bit = perf_meter_bit(rd, ms)
  if bit and not S.no_meters then meter_want(m, st, bit) end
  local mono = mono_pt and not ms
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
  elseif lufs then
    local lk = m['lk' .. sfx]
    local v = rd == 'lufsm' and lk.mom or (rd == 'lufss' and lk.short or lk.int)
    lv, hold, clip, mono = { v, v }, off, nohold, true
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
  if pt == 'fx' then
    mono = false
    local function pick(sd)
      local s = fx and fx[sd]
      if not s then return off, off, nohold end
      if rd == 'peak' then return s.lv, s.hold, s.clip elseif rd == 'rmsf' then return s.rf, off, nohold end
      return s.rs, off, nohold
    end
    if fxs == 'change' then
      local a, b = pick('a'), pick('b')
      local da, db = math.max(a[1], a[2]), math.max(b[1], b[2])
      val = (da > -100 or db > -100) and clamp(math.max(da, -100) - math.max(db, -100), -24, 24) or 0
    else lv, hold, clip = pick(fxs == 'before' and 'b' or 'a') end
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
    local ps = push_bold(reg_font, FS[2])
    lhs = ig.GetTextLineHeight(ctx)
    if ps then ig.PopFont(ctx) end
  end
  local show_rd = pm.srd ~= false
  local rdname = perf_meter_find(PERF_METER_RDS, rd)[2]
  local ptname = perf_meter_find(PERF_METER_PTS, pt)[2]
  if pt == 'fx' then                                                      -- the FX's name, under it what is shown of it
    ptname = (fx and fx.name) or (pm.pfx and 'FX missing' or 'No FX')
    rdname = perf_meter_find(PERF_METER_FXS, fxs)[2] .. ', ' .. rdname:lower()
  end
  local dim = (ink & 0xFFFFFF00) | 0x80                                  -- the reading's discreet color
  local function small(t, cx, ty, maxw)                                  -- a small, discreet text
    local ps = push_bold(reg_font, FS[2])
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
  local horiz = (shape == 'side' or shape == 'mid') and not vchange                        -- (correlation, balance: lying down, one row high)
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
    local ps = push_bold(reg_font, FS[2])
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
  -- the dynamic range: a thin bracket beside each meter bar (not on the Sidechain or FX meter points)
  local dr_on = pm.dr == true and (pt == 'in' or pt == 'out') and shape == 'db' and not S.no_meters
  local dr = dr_on and perf_meter_dr(c, m, sfx, tonumber(pm.drw or '3') or 3)
  local DRM = 10                                                         -- with the range brackets: the margin from the frame to the bars (the brackets sit in it)
  local DW, DG = 5, 6                                                    -- a bracket's width, its gap to the meter
  local lvl_y, dr_y
  if show_lvl and dr_on then bot = bot - lhs; dr_y = bot; bot = bot - 1 end
  if show_lvl then bot = bot - lhs; lvl_y = bot; bot = bot - 1 end
  -- the bars as one group in the middle, with a comfortable margin to the edges: a stereo meter's two bars are apart by
  -- half a bar's width at least. The scale is marks only: a short line across each bar's edges (the 0 over the bar)
  local MG, EXT = 8, 3                                                   -- the margin to the control's edge, the marks' reach
  local bw, gx, x2
  if mono or shape ~= 'db' then
    bw = math.min(w - 2 * (dr_on and DRM or (MG + EXT)), METER_W * 1.6)
    gx = x + (w - bw) / 2
  else
    bw = math.min((w - 2 * (dr_on and DRM or MG)) / 2.5, METER_W * 0.8)
    gx = x + (w - 2.5 * bw) / 2
    x2 = gx + 1.5 * bw
  end
  bw = math.max(bw, 3)
  local by1 = top
  local two = shape == 'db' and not mono                                 -- two bars (left, right)
  if shape == 'db' and (rd == 'peak' or rd == 'tp') then                  -- the clip squares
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
    local rlo, rhi, ticks = METER_MIN, METER_MAX, PERF_METER_TICKS
    if lufs then rlo, rhi, ticks = -60, 0, PERF_METER_LUFS_TICKS end
    local function dbf(v) return (v >= rlo and v <= rhi) and (v - rlo) / (rhi - rlo) or nil end
    local function lufs_bar(bx, v)
      ig.DrawList_AddRectFilled(dl, bx, by1, bx + bw, by2, T.meter_bg, 2)
      local f = clamp((v - rlo) / (rhi - rlo), 0, 1)
      if v > -100 and f > 0 then ig.DrawList_AddRectFilled(dl, bx, by2 - f * (by2 - by1), bx + bw, by2, 0x40C0B0FF, 2) end
    end
    if shape == 'db' then
      if show_scale then marks(ticks, dbf, false, 0) end
      if lufs then lufs_bar(gx, lv[1])
      elseif mono then
        draw_bar(dl, gx, by1, by2, bw, math.max(lv[1], lv[2]), math.max(hold[1], hold[2]), clip[1] or clip[2])
      else
        draw_bar(dl, gx, by1, by2, bw, lv[1], hold[1], clip[1])
        draw_bar(dl, x2, by1, by2, bw, lv[2], hold[2], clip[2])
      end
      if show_scale then marks(ticks, dbf, true, 0) end
      if dr then                                                         -- the range bars: the left one touches the meter's left side, the right one its right side
        local rx = (mono and gx or x2) + bw + DG
        -- one span for both sides (the widest of the two channels), so the brackets mirror each other
        local t, b = nil, nil
        for i = 1, 2 do
          if dr.top[i] then t, b = math.max(t or -150, dr.top[i]), math.min(b or 1e9, dr.bot[i]) end
        end
        if t then
          local function fr(v) return clamp((v - rlo) / (rhi - rlo), 0, 1) end
          local ya, yb = math.floor(by2 - fr(t) * (by2 - by1)) + 0.5, math.floor(by2 - fr(b) * (by2 - by1)) + 0.5
          yb = math.max(yb, ya + 2)
          local bc = (ink & 0xFFFFFF00) | 0xB0
          for i, lx in ipairs({ math.floor(gx - DG) + 0.5, math.floor(rx) + 0.5 }) do      -- (a fixed distance from the bars, the same on both sides)
            -- a bracket (a line with a short tick at each end, pointing at the meter)
            local dx = (i == 1) and 4 or -4
            ig.DrawList_AddLine(dl, lx, ya, lx, yb, bc, 1.5)
            ig.DrawList_AddLine(dl, lx - dx / 8, ya, lx + dx, ya, bc, 1.5)
            ig.DrawList_AddLine(dl, lx - dx / 8, yb, lx + dx, yb, bc, 1.5)
          end
        end
      end
    elseif shape == 'up' then                                            -- crest (0 .. 30)
      local lo, hi = 0, 30
      local ticks = { 0, 6, 12, 18, 24, 30 }
      local function f(v) return (v - lo) / (hi - lo) end
      if show_scale then marks(ticks, f, false, 0) end
      ig.DrawList_AddRectFilled(dl, gx, by1, gx + bw, by2, T.meter_bg, 2)
      ig.DrawList_AddRectFilled(dl, gx, by2 - f(val) * (by2 - by1), gx + bw, by2, 0x40C060FF)
      if show_scale then marks(ticks, f, true, 0) end
    elseif vchange then                                                  -- the change of an FX (-24 .. +24 dB), standing up
      local lo, hi = -24, 24
      local cticks = { -24, -12, -6, 6, 12, 24 }
      local function f(v) return (v - lo) / (hi - lo) end
      if show_scale then marks(cticks, f, false, 0) end
      ig.DrawList_AddRectFilled(dl, gx, by1, gx + bw, by2, T.meter_bg, 2)
      local y0, yv = by2 - f(0) * (by2 - by1), by2 - f(val) * (by2 - by1)
      ig.DrawList_AddRectFilled(dl, gx, math.min(y0, yv), gx + bw, math.max(y0, yv), val < 0 and 0xE0A040FF or 0x40C060FF)
      if show_scale then marks(cticks, f, true, 0) end
    else                                                                 -- correlation (-1 .. +1) or balance (-12 .. +12 dB): lying down
      local lo, hi = -12, 12
      local ticks = { -12, -6, 6, 12 }
      if pt == 'fx' then lo, hi, ticks = -24, 24, { -24, -12, 12, 24 } end
      if shape == 'mid' then lo, hi, ticks = -1, 1, { -1, -0.5, 0.5, 1 } end
      local bh = math.min(12, by2 - by1)
      local cy = (by1 + by2) / 2
      local sx1, sx2 = x + MG, x + w - MG
      local function f(v) return math.floor(sx1 + (v - lo) / (hi - lo) * (sx2 - sx1)) + 0.5 end
      local function tick(v) ig.DrawList_AddLine(dl, f(v), cy - bh / 2 - EXT, f(v), cy + bh / 2 + EXT, txt, 1) end
      if show_scale then for _, v in ipairs(ticks) do tick(v) end end
      ig.DrawList_AddRectFilled(dl, sx1, cy - bh / 2, sx2, cy + bh / 2, T.meter_bg, 2)
      ig.DrawList_AddRectFilled(dl, math.min(f(0), f(val)), cy - bh / 2, math.max(f(0), f(val)), cy + bh / 2,
                                (shape == 'mid' and val < 0) and 0xE04040FF or ((pt == 'fx' and val < 0) and 0xE0A040FF or 0x40C060FF))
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
      cm.dr = nil
      if dr and dr.top[1] then
        local sp = 0
        for i = 1, 2 do if dr.top[i] then sp = math.max(sp, dr.top[i] - dr.bot[i]) end end
        cm.dr = ('DR %.1f'):format(sp)
      end
      if shape == 'db' then cm.a, cm.b = num(two and lv[1] or math.max(lv[1], lv[2])), num(lv[2])
      elseif shape == 'up' then cm.a = ('%.1f'):format(val)
      elseif shape == 'mid' then cm.a = ('%.2f'):format(val)
      else cm.a = ('%+.1f'):format(val) end
    end
    local ps = push_bold(reg_font, PERF_METER_LVL_FONT)
    if two then
      label(cm.a, gx + bw / 2, lvl_y, 2 * bw)
      label(cm.b, x2 + bw / 2, lvl_y, 2 * bw)
    else label(cm.a, x + w / 2, lvl_y, w - 2 * MG) end
    if dr_y and cm.dr then label(cm.dr, x + w / 2, dr_y, w - 2 * MG) end
    if ps then ig.PopFont(ctx) end
  end
  if lufs and reaper.gmem_read(1000000) < 2 then                         -- the loudness needs the new meter JSFX, which loads when REAPER starts
    small('Restart REAPER', x + w / 2, y + h / 2 - lhs / 2, w - 8)
  end
  ig.DrawList_PopClipRect(dl)
  if pushed then ig.PopFont(ctx) end
  if not design then                                            -- a click resets the peak hold and the clip squares
    ig.SetCursorScreenPos(ctx, x, y)
    ig.InvisibleButton(ctx, '##mt' .. c.id, w, h)
    if ig.IsItemClicked(ctx, 0) then
      reset_markers()
      for _, k in pairs(PERF_METER_SCS) do k.hold, k.clip = { -150, -150 }, { false, false } end
      for _, d in pairs(PERF_METER_DR) do d.buf, d.b0, d.cur, d.sp, d.sr = {}, 1, nil, { -150, -150 }, { 1e9, 1e9 }; d.top, d.bot = {}, {} end
      for _, k in pairs(FXTAP_ST) do for _, sd in ipairs({ 'a', 'b' }) do k[sd].hold, k[sd].clip = { -150, -150 }, { false, false } end end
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

-- the FX meter's FX and what to show of it
PERF_METER_FXS = { { 'after', 'After the FX', 'The signal leaving the FX.' }, { 'before', 'Before the FX', 'The signal entering the FX.' },
                   { 'change', 'Change', 'After minus before, in dB: the gain reduction of a compressor (to the left), the gain of an EQ (to the right). The meter lies down.' } }
PERF_METER_FXRDS = { { 'peak', 'Peak' }, { 'rmsf', 'RMS fast' }, { 'rmss', 'RMS slow' } }
function perf_meter_fx_options(c, COL)
  local pm = c.params
  local tr = pm.mrack and perf_track(pm.mrack)
  if not tr then return end
  field_caption('FX', COL)
  local fxm = fx_guid_map(tr)
  local cur = pm.pfx and fxm[pm.pfx] and (select(2, reaper.TrackFX_GetFXName(tr, fxm[pm.pfx], '')):gsub('^%w+: ', '')) or nil
  ig.SetNextItemWidth(ctx, field_right())
  if ig.BeginCombo(ctx, '##pfx', cur or 'Choose an FX...') then
    for _, it in ipairs(chain_info(tr).list) do
      local g = reaper.TrackFX_GetFXGUID(tr, it.fx)
      local nm = (it.name:gsub('^%w+: ', ''))
      if ig.Selectable(ctx, nm .. '##pf' .. g, g == pm.pfx) then pm.pfx = g; perf_save('Change a control') end
    end
    ig.EndCombo(ctx)
  end
  field_caption('Show', COL)
  local k = perf_meter_combo('mfxs', PERF_METER_FXS, pm.fxs or 'after')
  if k then pm.fxs = k; perf_meter_turn(c, k == 'change' and pm.fxv ~= true); perf_save('Change a control') end
  if (pm.fxs or 'after') == 'change' then
    local rv, v = ig.Checkbox(ctx, 'Vertical (up = gain, down = reduction)', pm.fxv == true)
    if rv then pm.fxv = v; perf_meter_turn(c, not v); perf_save('Change a control') end
  end
  field_caption('Reading', COL)
  k = perf_meter_combo('mrd', PERF_METER_FXRDS, (pm.mrd == 'rmsf' or pm.mrd == 'rmss') and pm.mrd or 'peak')
  if k then pm.mrd = k; perf_save('Change a control') end
  ig.PushTextWrapPos(ctx, 0)
  ig.TextColored(ctx, 0xFFB040FF, 'More CPU than the other points: two extra meters are placed around this FX in the rack (hidden), only while a meter on the panel shows it.')
  ig.TextDisabled(ctx, 'They are removed a few seconds after the meter is no longer shown.')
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
    perf_meter_fx_options(c, COL)
  else
  field_caption('Reading', COL)
  k = perf_meter_combo('mrd', PERF_METER_RDS, pm.mrd or 'peak')
  if k then
    pm.mrd = k
    perf_meter_turn(c, PERF_METER_SHAPE[k] == 'side' or PERF_METER_SHAPE[k] == 'mid')
    perf_save('Change a control')
  end
  end
  local mono_here = false                                          -- the rack is mono at this point: no Mid / Side to choose
  do
    local mtr = pm.mrack and perf_track(pm.mrack)
    if mtr then
      local ii, oo = rack_io(mtr)
      mono_here = ((pm.mpt == 'in') and ii or oo) == W_MONO
    end
  end
  if pm.mpt ~= 'sc' and pm.mpt ~= 'fx' and not mono_here and PERF_METER_SHAPE[pm.mrd or 'peak'] == 'db' and (pm.mrd or ''):sub(1, 4) ~= 'lufs' then              -- Mid / Side instead of Left / Right, for any of these readings
    local rv, v = ig.Checkbox(ctx, 'Mid / Side instead of Left / Right', pm.ms == true)
    if rv then pm.ms = v; perf_save('Change a control') end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'The bars show the sum of the channels (Mid) and their difference (Side). Measured only while a meter asks for it.') end
  end
  if pm.mpt ~= 'sc' and pm.mpt ~= 'fx' and PERF_METER_SHAPE[pm.mrd or 'peak'] == 'db' then   -- the dynamic range beside the bars
    local rv, v = ig.Checkbox(ctx, 'Show the dynamic range (a bracket beside each meter bar)', pm.dr == true)
    if rv then pm.dr = v; perf_save('Change a control') end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'The top follows the highest peak, the bottom the lowest level (fast RMS above -70 dB), over the window below. The number under the meter (with the Level numbers) is the span in dB.') end
    if pm.dr == true then
      field_caption('Range over', 70)
      local k = perf_meter_combo('mdrw', PERF_METER_DRWS, pm.drw or '3')
      if k then pm.drw = k; perf_save('Change a control') end
    end
  end
  local bit = pm.mpt ~= 'sc' and pm.mpt ~= 'fx' and perf_meter_bit(pm.mrd or 'peak', pm.ms == true and not mono_here and PERF_METER_SHAPE[pm.mrd or 'peak'] == 'db')
  if bit and pm.mrack then                                       -- an extra measurement: how many meters ask for it
    local tr = perf_track(pm.mrack)
    local mm = tr and meters[reaper.GetTrackGUID(tr)]
    if mm then
      if bit == 16 and reaper.gmem_read(1000000) < 2 then
        ig.PushTextWrapPos(ctx, 0)
        ig.TextColored(ctx, 0xFFB040FF, 'The loudness needs the new meter JSFX: restart REAPER (or reload the project) once.')
        ig.PopTextWrapPos(ctx)
      end
      local n = meter_asked(mm, (pm.mpt or 'out') == 'in' and 0 or 1, bit)
      ig.PushTextWrapPos(ctx, 0)
      ig.TextDisabled(ctx, ('Measured for %d meter%s on this rack and point. Nothing is measured when no meter asks.'):format(n, n == 1 and '' or 's'))
      ig.PopTextWrapPos(ctx)
    end
  end
  field_caption('Label size', 70)
  local kf = perf_meter_combo('mlfs', PERF_METER_LFSL, pm.lfs or 's')
  if kf then pm.lfs = kf; perf_save('Change a control') end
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
