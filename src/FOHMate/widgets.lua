-- FOHMate/widgets.lua: system stats, text boxes, meters, audio device notes.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT

---------------------------------------------------------------- system stats (status bar)

-- REAPER has no script function for its Performance Meter, so CPU and memory
-- come from the operating system (macOS and Linux). Latency is reported by REAPER.
-- On macOS the numbers are fetched in the background and read back from a
-- small file, so the panel never waits for them.
STATS = {
  kind = nil, pid = nil, ncpu = 1, memtotal = nil,
  cpu = nil, ram_pct = nil, ram_mb = nil,
  seq = -1, launch_n = 0, launch_t = -math.huge, sample_t = {},
  prev_cpu = nil, prev_t = nil,
  latency = nil, latency_tip = nil, lat_t = -math.huge,
}

function init_stats()
  local osn = reaper.GetOS() or ''
  if osn:find('OSX') or osn:find('mac') then
    local ok, out = pcall(reaper.ExecProcess,
      '/bin/sh -c "echo $PPID; sysctl -n hw.memsize; sysctl -n hw.ncpu"', 3000)
    if ok and out then
      local nums = {}
      for n in out:gmatch('%d+') do nums[#nums + 1] = tonumber(n) end
      if #nums >= 4 then
        STATS.kind, STATS.pid, STATS.memtotal, STATS.ncpu = 'mac', nums[2], nums[3], math.max(1, nums[4])
      end
    end
  elseif osn:find('Linux') then
    local f = io.open('/proc/meminfo', 'r')
    if f then
      local kb = f:read('*a'):match('MemTotal:%s+(%d+)')
      f:close()
      STATS.memtotal = kb and tonumber(kb) * 1024 or nil
    end
    local n = 0
    f = io.open('/proc/cpuinfo', 'r')
    if f then
      for line in f:lines() do if line:match('^processor') then n = n + 1 end end
      f:close()
    end
    STATS.ncpu = math.max(1, n)
    STATS.kind = 'linux'
  end
end

function update_stats(cpu_secs, rss_kb, t)
  if STATS.prev_t and t - STATS.prev_t > 0.2 then
    local pct = (cpu_secs - STATS.prev_cpu) / (t - STATS.prev_t) / STATS.ncpu * 100
    STATS.cpu = clamp(pct, 0, 100)
  end
  STATS.prev_cpu, STATS.prev_t = cpu_secs, t
  STATS.ram_mb = rss_kb / 1024
  if STATS.memtotal then
    STATS.ram_pct = clamp(rss_kb * 1024 / STATS.memtotal * 100, 0, 100)
  end
end

function poll_latency(now)
  if now - STATS.lat_t < STATS_EVERY then return end
  STATS.lat_t = now
  local ok, inl, outl = pcall(reaper.GetInputOutputLatency)
  local ok2, _, sr = pcall(reaper.GetAudioDeviceInfo, 'SRATE', '')
  local ok3, _, bs = pcall(reaper.GetAudioDeviceInfo, 'BSIZE', '')
  sr = ok2 and tonumber(sr) or nil
  bs = ok3 and tonumber(bs) or nil
  if ok and inl and outl and sr and sr > 0 then
    STATS.lat_in  = math.floor(inl / sr * 1000 + 0.5)
    STATS.lat_out = math.floor(outl / sr * 1000 + 0.5)
    STATS.latency_tip = ('Input / output latency reported by REAPER%s'):format(
      (bs and sr) and ('\n%d samples at %d Hz'):format(bs, sr) or '')
  else
    STATS.lat_in, STATS.lat_out, STATS.latency_tip = nil, nil, nil
  end
end

function poll_stats(now)
  poll_latency(now)
  if STATS.kind == 'mac' then
    local f = io.open(STATS_FILE, 'r')
    if f then
      local line = f:read('*l')
      f:close()
      local seq, t, rss = (line or ''):match('^(%d+)%s+(%S+)%s+(%d+)')
      seq = tonumber(seq)
      if seq and seq ~= STATS.seq then
        STATS.seq = seq
        local secs = 0
        for p in t:gmatch('[^:]+') do secs = secs * 60 + (tonumber(p) or 0) end
        update_stats(secs, tonumber(rss), STATS.sample_t[seq] or now)
        STATS.sample_t[seq] = nil
      end
    end
    if now - STATS.launch_t >= STATS_EVERY then
      STATS.launch_t = now
      STATS.launch_n = STATS.launch_n + 1
      STATS.sample_t[STATS.launch_n] = now
      STATS.sample_t[STATS.launch_n - 20] = nil
      reaper.ExecProcess(('/bin/sh -c "echo %d $(ps -o time=,rss= -p %d) > %s.tmp; mv %s.tmp %s"')
        :format(STATS.launch_n, STATS.pid, STATS_FILE, STATS_FILE, STATS_FILE), -1)
    end
  elseif STATS.kind == 'linux' then
    if now - STATS.launch_t >= STATS_EVERY then
      STATS.launch_t = now
      local f = io.open('/proc/self/stat', 'r')
      local g = io.open('/proc/self/statm', 'r')
      if f and g then
        local s = f:read('*l') or ''
        local rest = s:match('%) (.*)$') or ''
        local tk = {}
        for w in rest:gmatch('%S+') do tk[#tk + 1] = w end
        local secs = ((tonumber(tk[12]) or 0) + (tonumber(tk[13]) or 0)) / 100
        local pages = tonumber((g:read('*l') or ''):match('^%d+%s+(%d+)')) or 0
        update_stats(secs, pages * 4, now)
      end
      if f then f:close() end
      if g then g:close() end
    end
  end
end

---------------------------------------------------------------- text boxes

-- Returns the new text only when the user commits (Enter or click away).
function text_edit(key, current, width)
  local st = edit_state[key]
  if not st then st = { text = current, active = false }; edit_state[key] = st end

  -- one blank frame makes ImGui drop the active text box (used after a reset)
  if st.skip then
    st.skip = false
    st.active = false
    ig.Dummy(ctx, width, ig.GetFrameHeight(ctx))
    return nil
  end

  local shown = st.active and st.text or current
  ig.SetNextItemWidth(ctx, width)
  local rv, new = ig.InputText(ctx, '##' .. key, shown, ig.InputTextFlags_AutoSelectAll())
  if rv then st.text = new end
  local active = ig.IsItemActive(ctx)
  if active and not st.active then st.text = shown end
  local committed = nil
  if ig.IsItemDeactivatedAfterEdit(ctx) then committed = new end
  st.active = active
  return committed
end

function parse_db(s)
  s = s:lower():gsub(',', '.')
  if s:find('inf') then return -math.huge end
  local t = s:match('[-+]?%d*%.?%d+')
  local v = tonumber(t)
  if v and v > 0 and CFG.db_neg == 1 and not t:find('+', 1, true) then v = -v end   -- (setting: a level typed in dB is negative)
  return v
end

function apply_level(tr, text)
  local v = parse_db(text)
  if not v then return end
  if v <= LEVEL_MIN then
    reaper.SetMediaTrackInfo_Value(tr, 'D_VOL', 0.0)
  else
    reaper.SetMediaTrackInfo_Value(tr, 'D_VOL', 10.0 ^ (clamp(v, LEVEL_MIN, LEVEL_MAX) / 20.0))
  end
end

function rename_rack(tr, text)
  text = text:match('^%s*(.-)%s*$')
  if text == raw_name(tr) then return end
  reaper.GetSetMediaTrackInfo_String(tr, 'P_NAME', (text == '') and PREFIX or (PREFIX .. ' ' .. text), true)
end

---------------------------------------------------------------- meters

-- The loudness (LUFS, ITU-R BS.1770) of a stage: the meter JSFX sends the sums of the K-weighted squares, only while a meter asks.
-- momentary: the last 400 ms, short-term: the last 3 s, integrated: the average of every 400 ms block since the last reset that
-- is above -70 LUFS and above the average of those minus 10 LU (blocks every 0.1 s, kept in a histogram of 0.1 LU steps).
function new_lufs() return { h = {}, h0 = 1, bins = {}, mom = -150, short = -150, int = -150, tb = 0, ti = 0 } end

function lufs_db(s, n) return (n > 0 and s > 1e-15) and (-0.691 + 10.0 * math.log(s / n, 10)) or -150 end

function lufs_feed(lk, now, s, n, asked)
  if not asked then lk.on, lk.h, lk.h0 = nil, {}, 1; lk.mom, lk.short = -150, -150; return end
  lk.on = lk.on or now
  if now - lk.on < 0.6 then return end                      -- (the JSFX has just been asked: its first numbers are not whole)
  local h = lk.h
  h[#h + 1] = { now, s, n }
  while h[lk.h0] and now - h[lk.h0][1] > 3 do lk.h0 = lk.h0 + 1 end
  if lk.h0 > 300 then local nh = {}; for i = lk.h0, #h do nh[#nh + 1] = h[i] end; lk.h, lk.h0 = nh, 1; h = nh end
  local sm, nm, ss, ns = 0, 0, 0, 0
  for i = #h, lk.h0, -1 do
    local e = h[i]
    ss, ns = ss + e[2], ns + e[3]
    if now - e[1] <= 0.4 then sm, nm = sm + e[2], nm + e[3] end
  end
  lk.mom, lk.short = lufs_db(sm, nm), lufs_db(ss, ns)
  if now - lk.tb >= 0.1 then                                -- a block for the integrated loudness
    lk.tb = now
    if lk.mom > -70 and lk.mom < 10 then
      local i = math.floor((lk.mom + 70) * 10)
      lk.bins[i] = (lk.bins[i] or 0) + 1
    end
  end
  if now - lk.ti >= 0.25 then                               -- and the integrated value, four times a second
    lk.ti = now
    local cnt, e = 0, 0
    for i, c in pairs(lk.bins) do cnt, e = cnt + c, e + c * 10.0 ^ ((-70 + (i + 0.5) / 10 + 0.691) / 10) end
    if cnt == 0 then lk.int = -150
    else
      local gate = -0.691 + 10.0 * math.log(e / cnt, 10) - 10
      local cnt2, e2 = 0, 0
      for i, c in pairs(lk.bins) do
        local l = -70 + (i + 0.5) / 10
        if l >= gate then cnt2, e2 = cnt2 + c, e2 + c * 10.0 ^ ((l + 0.691) / 10) end
      end
      lk.int = cnt2 > 0 and (-0.691 + 10.0 * math.log(e2 / cnt2, 10)) or -150
    end
  end
end

function new_meter_state()
  return {
    lv_in    = { -150, -150 }, lv_out   = { -150, -150 },
    hold_in  = { -150, -150 }, hold_out = { -150, -150 },
    clip_in  = { false, false }, clip_out = { false, false },
    tp_in = { -150, -150 }, tp_out = { -150, -150 }, tphold_in = { -150, -150 }, tphold_out = { -150, -150 },
    tpclip_in = { false, false }, tpclip_out = { false, false },
    cs_in = { 0, 0, 0 }, cs_out = { 0, 0, 0 }, cf_in = { 0, 0, 0 }, cf_out = { 0, 0, 0 },
    msp_in = { -150, -150 }, msp_out = { -150, -150 }, msph_in = { -150, -150 }, msph_out = { -150, -150 },
    mspc_in = { false, false }, mspc_out = { false, false },
    mst_in = { -150, -150 }, mst_out = { -150, -150 }, msth_in = { -150, -150 }, msth_out = { -150, -150 },
    mstc_in = { false, false }, mstc_out = { false, false }, want = {}, asked = {}, hb = 0,
    rf_in = { -150, -150 }, rs_in = { -150, -150 }, rf_out = { -150, -150 }, rs_out = { -150, -150 },
    cnt = -1, stale = 0, lk_in = new_lufs(), lk_out = new_lufs(),
  }
end

-- one click on any meter resets every peak hold line and clip marker
function reset_markers()
  for _, m in pairs(meters) do
    m.lk_in, m.lk_out = new_lufs(), new_lufs()                              -- (the integrated loudness starts again)
    m.hold_in  = { -150, -150 }; m.hold_out = { -150, -150 }
    m.clip_in  = { false, false }; m.clip_out = { false, false }
    m.tphold_in, m.tphold_out = { -150, -150 }, { -150, -150 }
    m.tpclip_in, m.tpclip_out = { false, false }, { false, false }
    for _, k in ipairs({ 'msph_in', 'msph_out', 'msth_in', 'msth_out' }) do m[k] = { -150, -150 } end
    for _, k in ipairs({ 'mspc_in', 'mspc_out', 'mstc_in', 'mstc_out' }) do m[k] = { false, false } end
  end
end

function mark(hold, clip, i, db)
  if db > hold[i] then hold[i] = db end
  if db >= CLIP_DB then clip[i] = true end
end

-- reads (and clears) one stage of one rack from gmem. The last value is a list of what is measured only when asked for:
-- true peak L R, the L x R sum, peak mid side, true peak mid side (0 when nobody asks)
function read_stage(base)
  local pl  = reaper.gmem_read(base)
  local pr  = reaper.gmem_read(base + 1)
  local cnt = reaper.gmem_read(base + 2)
  local sl  = reaper.gmem_read(base + 3)
  local sr  = reaper.gmem_read(base + 4)
  local n   = reaper.gmem_read(base + 5)
  local x = {}
  for i = 8, 15 do x[i - 7] = reaper.gmem_read(base + i) end
  for _, o in ipairs({ 0, 1, 3, 4, 5, 8, 9, 10, 11, 12, 13, 14, 15 }) do reaper.gmem_write(base + o, 0) end
  return pl, pr, cnt, sl, sr, n, x
end

-- The averaged level (RMS) of a stage in dB, two speeds: fast and slow (the power is smoothed, then turned into dB).
-- sums: the sum of squares since the last read, n: the samples (0: nothing came: the power falls to nothing)
RMS_FAST, RMS_SLOW = 0.05, 0.3                           -- the time constants, in seconds
function rms_smooth(fast, slow, sums, n, dt)
  for i = 1, 2 do
    local p = n > 0 and sums[i] / n or 0
    local pf, ps = 10.0 ^ (fast[i] / 10.0), 10.0 ^ (slow[i] / 10.0)
    pf = pf + (1 - math.exp(-dt / RMS_FAST)) * (p - pf)
    ps = ps + (1 - math.exp(-dt / RMS_SLOW)) * (p - ps)
    fast[i] = pf > 1e-15 and 10.0 * math.log(pf, 10) or -150
    slow[i] = ps > 1e-15 and 10.0 * math.log(ps, 10) or -150
  end
end

-- the L x R correlation sums, smoothed like the slow RMS: cs = { L power, R power, L x R }
function corr_smooth(cs, sl, sr, slr, n, dt, tau)
  local al = 1 - math.exp(-dt / tau)
  local v = { n > 0 and sl / n or 0, n > 0 and sr / n or 0, n > 0 and slr / n or 0 }
  for i = 1, 3 do cs[i] = cs[i] + al * (v[i] - cs[i]) end
end

-- A meter asks for an extra measurement (bit 1: true peak, 2: correlation and mid / side RMS, 4: mid / side peak, 8: mid / side true peak, 16: loudness) of a stage (0 input,
-- 1 output). The asking is counted per frame; the next frame it is published to the meter JSFX, which measures only while
-- somebody asks. meter_asked: how many meters ask for it.
function meter_want(m, st, bit)
  local k = (st == 0 and 'i' or 'o') .. bit
  m.want[k] = (m.want[k] or 0) + 1
end
function meter_asked(m, st, bit) return m.asked[(st == 0 and 'i' or 'o') .. bit] or 0 end

function meter_publish(m, slot)
  m.asked, m.want = m.want, {}
  for st = 0, 1 do
    local k = st == 0 and 'i' or 'o'
    local mask = 0
    for _, bit in ipairs({ 1, 2, 4, 8, 16 }) do if (m.asked[k .. bit] or 0) > 0 then mask = mask + bit end end
    if mask ~= 0 then
      local base = slot * STRIDE + st * STAGE_OFF
      m.hb = ((m.hb or 0) + 1) % 100000
      reaper.gmem_write(base + 6, mask)
      reaper.gmem_write(base + 7, m.hb)
    end
  end
end

-- Reads a rack's meters ONCE a frame (the read clears what the meter JSFX published): the levels, the peak hold, the
-- averaged levels. Whoever asks first in the frame reads; the others get the same numbers. Returns the rack's meter state,
-- then the sums of squares and sample counts of the input and output stages (for the level match).
function meter_update(tr, slot, in_fx, out_fx)
  local guid = reaper.GetTrackGUID(tr)
  local m = meters[guid]
  if not m then m = new_meter_state(); meters[guid] = m end
  if m.f == FRAME and m.res then return m, table.unpack(m.res) end
  m.f = FRAME
  local now = reaper.time_precise()
  local dt = clamp(now - (m.t or now), 0, 0.25)
  m.t = now
  meter_publish(m, slot)
  local pl, pr = 0, 0
  local sl_i, sr_i, n_i = 0, 0, 0
  local sl_o, sr_o, n_o = 0, 0, 0
  local x_i, x_o = { 0, 0, 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0, 0, 0 }
  if in_fx then
    local cnt
    pl, pr, cnt, sl_i, sr_i, n_i, x_i = read_stage(slot * STRIDE)
    if cnt ~= m.cnt then m.cnt = cnt; m.stale = 0 else m.stale = m.stale + 1 end
    if m.stale > 8 then pl, pr = 0, 0 end
  end
  if out_fx then
    local _, _, _, a, b, n, x = read_stage(slot * STRIDE + STAGE_OFF)
    sl_o, sr_o, n_o, x_o = a, b, n, x
  end
  local ol = reaper.Track_GetPeakInfo(tr, 0)
  local o_r = reaper.Track_GetPeakInfo(tr, 1)
  local fall = METER_FALL * dt
  local din_l, din_r = amp_to_db(pl), amp_to_db(pr)
  local dout_l, dout_r = amp_to_db(ol), amp_to_db(o_r)
  m.lv_in[1]  = math.max(din_l,  m.lv_in[1]  - fall)
  m.lv_in[2]  = math.max(din_r,  m.lv_in[2]  - fall)
  m.lv_out[1] = math.max(dout_l, m.lv_out[1] - fall)
  m.lv_out[2] = math.max(dout_r, m.lv_out[2] - fall)
  mark(m.hold_in,  m.clip_in,  1, din_l);  mark(m.hold_in,  m.clip_in,  2, din_r)
  mark(m.hold_out, m.clip_out, 1, dout_l); mark(m.hold_out, m.clip_out, 2, dout_r)
  rms_smooth(m.rf_in,  m.rs_in,  { sl_i, sr_i }, n_i, dt)
  rms_smooth(m.rf_out, m.rs_out, { sl_o, sr_o }, n_o, dt)
  corr_smooth(m.cs_in, sl_i, sr_i, x_i[3], n_i, dt, RMS_SLOW)
  corr_smooth(m.cs_out, sl_o, sr_o, x_o[3], n_o, dt, RMS_SLOW)
  corr_smooth(m.cf_in, sl_i, sr_i, x_i[3], n_i, dt, RMS_FAST)
  corr_smooth(m.cf_out, sl_o, sr_o, x_o[3], n_o, dt, RMS_FAST)
  -- the levels that come from the extra measurements: true peak, mid / side peak, mid / side true peak (with hold and clip)
  local function lvl(key, hk, ck, sfx, a1, a2)
    local d1, d2 = amp_to_db(a1), amp_to_db(a2)
    local l, hd, cl = m[key .. sfx], m[hk .. sfx], m[ck .. sfx]
    l[1], l[2] = math.max(d1, l[1] - fall), math.max(d2, l[2] - fall)
    mark(hd, cl, 1, d1); mark(hd, cl, 2, d2)
  end
  lvl('tp', 'tphold', 'tpclip', '_in', x_i[1], x_i[2]);   lvl('tp', 'tphold', 'tpclip', '_out', x_o[1], x_o[2])
  lvl('msp', 'msph', 'mspc', '_in', x_i[4], x_i[5]);      lvl('msp', 'msph', 'mspc', '_out', x_o[4], x_o[5])
  lvl('mst', 'msth', 'mstc', '_in', x_i[6], x_i[7]);      lvl('mst', 'msth', 'mstc', '_out', x_o[6], x_o[7])
  lufs_feed(m.lk_in, now, x_i[8] or 0, n_i, (m.asked['i16'] or 0) > 0)
  lufs_feed(m.lk_out, now, x_o[8] or 0, n_o, (m.asked['o16'] or 0) > 0)
  m.res = { sl_i, sr_i, n_i, sl_o, sr_o, n_o }
  return m, sl_i, sr_i, n_i, sl_o, sr_o, n_o
end

function draw_bar(dl, x, y1, y2, w, level, hold, clipped)
  ig.DrawList_AddRectFilled(dl, x, y1, x + w, y2, T.meter_bg, 2)
  for _, z in ipairs(ZONES) do
    if level > z[1] then
      local top = math.min(level, z[2])
      local ya = y2 - meter_frac(top) * (y2 - y1)
      local yb = y2 - meter_frac(z[1]) * (y2 - y1)
      ig.DrawList_AddRectFilled(dl, x, ya, x + w, yb, z[3])
    end
  end
  if hold > METER_MIN then
    local yh = y2 - meter_frac(hold) * (y2 - y1)
    ig.DrawList_AddLine(dl, x, yh, x + w, yh, clipped and 0xFF4040FF or T.hold, 2)
  end
end

-- a thin horizontal meter (Quick access mode, Show mode): one bar for a mono rack, two for a
-- stereo one, with the clip marker at one end. Normal: fills left to right, marker at the right
-- end. flip: mirrored (fills right to left, marker at the left end). a = 0..1 fades it out.
function draw_hbar(dl, x1, x2, yc, lv, hold, clip, mono, a, flip)
  local function fade(col) return (col & 0xFFFFFF00) | math.floor((col & 0xFF) * a) end
  local cw = 4
  local b1, b2, c1, c2                         -- the bar's two ends, the clip marker's two ends
  if flip then b1, b2, c1, c2 = x2, x1 + cw + 2, x1, x1 + cw
  else b1, b2, c1, c2 = x1, x2 - cw - 2, x2 - cw, x2 end
  local w = b2 - b1                            -- negative when flipped: fractions run from b1 toward b2
  local function rect(xa, xb, y, bh, col, r)
    ig.DrawList_AddRectFilled(dl, math.min(xa, xb), y, math.max(xa, xb), y + bh, col, r)
  end
  local bars
  if mono then
    bars = { { math.max(lv[1], lv[2]), math.max(hold[1], hold[2]), clip[1] or clip[2] } }
  else
    bars = { { lv[1], hold[1], clip[1] }, { lv[2], hold[2], clip[2] } }
  end
  local bh = mono and 5 or 3
  local y = math.floor(yc - (#bars * bh + (#bars - 1)) / 2)
  for _, b in ipairs(bars) do
    rect(b1, b2, y, bh, fade(T.meter_bg), 1)
    for _, z in ipairs(ZONES) do
      if b[1] > z[1] then
        rect(b1 + meter_frac(z[1]) * w, b1 + meter_frac(math.min(b[1], z[2])) * w, y, bh, fade(z[3]))
      end
    end
    if b[2] > METER_MIN then
      local xh = b1 + meter_frac(b[2]) * w
      ig.DrawList_AddLine(dl, xh, y, xh, y + bh, fade(b[3] and 0xFF4040FF or T.hold), 2)
    end
    rect(c1, c2, y, bh, fade(b[3] and 0xFF2020FF or T.clip_off), 1)
    y = y + bh + 1
  end
end

function draw_meter(dl, x, y1, y2, lv, hold, clip, id, mono)
  local by1 = y1 + CLIP_H + 2
  if mono then
    -- mono rack: one bar (both channels carry the same signal)
    ig.DrawList_AddRectFilled(dl, x, y1, x + METER_W, y1 + CLIP_H,
                              (clip[1] or clip[2]) and 0xFF2020FF or T.clip_off, 2)
    draw_bar(dl, x, by1, y2, METER_W, math.max(lv[1], lv[2]), math.max(hold[1], hold[2]), clip[1] or clip[2])
  else
    local bw = (METER_W - 2) / 2
    ig.DrawList_AddRectFilled(dl, x, y1, x + bw, y1 + CLIP_H,
                              clip[1] and 0xFF2020FF or T.clip_off, 2)
    ig.DrawList_AddRectFilled(dl, x + bw + 2, y1, x + METER_W, y1 + CLIP_H,
                              clip[2] and 0xFF2020FF or T.clip_off, 2)
    draw_bar(dl, x, by1, y2, bw, lv[1], hold[1], clip[1])
    draw_bar(dl, x + bw + 2, by1, y2, bw, lv[2], hold[2], clip[2])
  end

  ig.SetCursorScreenPos(ctx, x, y1)
  if ig.InvisibleButton(ctx, id, METER_W, y2 - y1) then reset_markers() end
  if ig.IsItemHovered(ctx) then
    ig.SetTooltip(ctx, 'Click to reset peak hold and clip markers (all racks)')
  end
end

---------------------------------------------------------------- audio device notes

-- Top of the input/output menus: which device REAPER uses and how many channels
-- it offers. Returns the channel count; when it is 0 the menu says why instead
-- of showing empty lists (device not running, closed, or channels disabled).
function audio_device_header(is_out)
  local n = is_out and reaper.GetNumAudioOutputs() or reaper.GetNumAudioInputs()
  local running = (not reaper.Audio_IsRunning) or reaper.Audio_IsRunning() ~= 0
  local ok, dev = reaper.GetAudioDeviceInfo(is_out and 'IDENT_OUT' or 'IDENT_IN')
  if not ok or not dev or dev == '' then dev = 'unknown device' end
  if running and n > 0 then
    ig.TextDisabled(ctx, ('%s  -  %d %s'):format(dev, n, is_out and 'outputs' or 'inputs'))
  else
    ig.PushStyleColor(ctx, ig.Col_Text(), ALERT_RED)
    if not running then
      ig.Text(ctx, 'The audio device is not running.')
    else
      ig.Text(ctx, ('%s reports no %s.'):format(dev, is_out and 'outputs' or 'inputs'))
    end
    ig.PopStyleColor(ctx)
    ig.TextDisabled(ctx, 'Check REAPER Preferences > Audio > Device: the device,\n'
                      .. 'its ' .. (is_out and 'output' or 'input') .. ' channel range, and that it is not in use elsewhere.')
    if ig.MenuItem(ctx, 'Open REAPER Preferences...') then reaper.Main_OnCommand(40016, 0) end
  end
  ig.Separator(ctx)
  return (running and n) or 0
end


---------------------------------------------------------------- vertical text

-- ReaImGui can't rotate text, so the values of Quick access mode rows are drawn with a small
-- stroke font (cell 5 x 8 units, y down): only the characters a value needs.
VFONT = {
  -- digits
  ['0'] = { { 1,0, 4,0, 5,1, 5,7, 4,8, 1,8, 0,7, 0,1, 1,0 } },
  ['1'] = { { 1,1.5, 3,0, 3,8 }, { 1,8, 5,8 } },
  ['2'] = { { 0,1, 1,0, 4,0, 5,1, 5,3, 0,8, 5,8 } },
  ['3'] = { { 0,0, 5,0, 2.5,3.5, 4,3.5, 5,4.5, 5,7, 4,8, 1,8, 0,7 } },
  ['4'] = { { 4,8, 4,0, 0,5.5, 5.5,5.5 } },
  ['5'] = { { 5,0, 0,0, 0,3.5, 4,3.5, 5,4.5, 5,7, 4,8, 1,8, 0,7 } },
  ['6'] = { { 5,1, 4,0, 1,0, 0,1, 0,7, 1,8, 4,8, 5,7, 5,4.5, 4,3.5, 0,3.5 } },
  ['7'] = { { 0,0, 5,0, 2,8 } },
  ['8'] = { { 1,0, 4,0, 5,1, 5,3, 4,4, 1,4, 0,3, 0,1, 1,0 }, { 1,4, 4,4, 5,5, 5,7, 4,8, 1,8, 0,7, 0,5, 1,4 } },
  ['9'] = { { 0,7, 1,8, 4,8, 5,7, 5,1, 4,0, 1,0, 0,1, 0,3.5, 1,4.5, 5,4.5 } },
  -- capitals
  ['A'] = { { 0,8, 2.5,0, 5,8 }, { 1,5.5, 4,5.5 } },
  ['B'] = { { 0,8, 0,0, 3.5,0, 5,1, 5,3, 3.5,4, 0,4 }, { 3.5,4, 5,5, 5,7, 3.5,8, 0,8 } },
  ['C'] = { { 5,1.5, 4,0, 1,0, 0,1, 0,7, 1,8, 4,8, 5,6.5 } },
  ['D'] = { { 0,0, 0,8, 3,8, 5,6, 5,2, 3,0, 0,0 } },
  ['E'] = { { 5,0, 0,0, 0,8, 5,8 }, { 0,4, 3.5,4 } },
  ['F'] = { { 5,0, 0,0, 0,8 }, { 0,4, 3.5,4 } },
  ['G'] = { { 5,1.5, 4,0, 1,0, 0,1, 0,7, 1,8, 4,8, 5,7, 5,4, 3,4 } },
  ['H'] = { { 0,0, 0,8 }, { 5,0, 5,8 }, { 0,4, 5,4 } },
  ['I'] = { { 0,0, 3,0 }, { 1.5,0, 1.5,8 }, { 0,8, 3,8 } },
  ['J'] = { { 5,0, 5,7, 4,8, 1,8, 0,7 } },
  ['K'] = { { 0,0, 0,8 }, { 5,0, 0,4.5 }, { 1.8,3.2, 5,8 } },
  ['L'] = { { 0,0, 0,8, 5,8 } },
  ['M'] = { { 0,8, 0,0, 3.5,5, 7,0, 7,8 } },
  ['N'] = { { 0,8, 0,0, 5,8, 5,0 } },
  ['O'] = { { 1,0, 4,0, 5,1, 5,7, 4,8, 1,8, 0,7, 0,1, 1,0 } },
  ['P'] = { { 0,8, 0,0, 4,0, 5,1, 5,3, 4,4, 0,4 } },
  ['Q'] = { { 1,0, 4,0, 5,1, 5,7, 4,8, 1,8, 0,7, 0,1, 1,0 }, { 3.2,5.8, 5.2,8.6 } },
  ['R'] = { { 0,8, 0,0, 4,0, 5,1, 5,3, 4,4, 0,4 }, { 2.5,4, 5,8 } },
  ['S'] = { { 5,1, 4,0, 1,0, 0,1, 0,3, 1,4, 4,4, 5,5, 5,7, 4,8, 1,8, 0,7 } },
  ['T'] = { { 0,0, 5,0 }, { 2.5,0, 2.5,8 } },
  ['U'] = { { 0,0, 0,7, 1,8, 4,8, 5,7, 5,0 } },
  ['V'] = { { 0,0, 2.5,8, 5,0 } },
  ['W'] = { { 0,0, 1.8,8, 3.5,2.5, 5.2,8, 7,0 } },
  ['X'] = { { 0,0, 5,8 }, { 5,0, 0,8 } },
  ['Y'] = { { 0,0, 2.5,4 }, { 5,0, 2.5,4, 2.5,8 } },
  ['Z'] = { { 0,0, 5,0, 0,8, 5,8 } },
  -- small letters (x-height 5, from y = 3 to the baseline at 8; ascenders reach 0, descenders 10)
  ['a'] = { { 5,3, 5,8 }, { 5,4, 4,3, 1,3, 0,4, 0,7, 1,8, 4,8, 5,7 } },
  ['b'] = { { 0,0, 0,8 }, { 0,4, 1,3, 4,3, 5,4, 5,7, 4,8, 1,8, 0,7 } },
  ['c'] = { { 5,4, 4,3, 1,3, 0,4, 0,7, 1,8, 4,8, 5,7 } },
  ['d'] = { { 5,0, 5,8 }, { 5,4, 4,3, 1,3, 0,4, 0,7, 1,8, 4,8, 5,7 } },
  ['e'] = { { 0,5.5, 5,5.5, 5,4, 4,3, 1,3, 0,4, 0,7, 1,8, 4,8, 5,7 } },
  ['f'] = { { 4,0.5, 3.5,0, 2,0, 1,1, 1,8 }, { 0,3.5, 3.5,3.5 } },
  ['g'] = { { 5,3, 5,9, 4,10, 1,10, 0,9 }, { 5,4, 4,3, 1,3, 0,4, 0,7, 1,8, 4,8, 5,7 } },
  ['h'] = { { 0,0, 0,8 }, { 0,4, 1,3, 4,3, 5,4, 5,8 } },
  ['i'] = { { 1,0.2, 1,1 }, { 1,3, 1,8 } },
  ['j'] = { { 2,0.2, 2,1 }, { 2,3, 2,9, 1,10, 0,9.5 } },
  ['k'] = { { 0,0, 0,8 }, { 4.5,3, 0,6 }, { 1.8,5, 4.5,8 } },
  ['l'] = { { 1,0, 1,8 } },
  ['m'] = { { 0,3, 0,8 }, { 0,4, 1,3, 3,3, 3.5,4, 3.5,8 }, { 3.5,4, 4.5,3, 6,3, 7,4, 7,8 } },
  ['n'] = { { 0,3, 0,8 }, { 0,4, 1,3, 4,3, 5,4, 5,8 } },
  ['o'] = { { 1,3, 4,3, 5,4, 5,7, 4,8, 1,8, 0,7, 0,4, 1,3 } },
  ['p'] = { { 0,3, 0,10 }, { 0,4, 1,3, 4,3, 5,4, 5,7, 4,8, 1,8, 0,7 } },
  ['q'] = { { 5,3, 5,10 }, { 5,4, 4,3, 1,3, 0,4, 0,7, 1,8, 4,8, 5,7 } },
  ['r'] = { { 0,3, 0,8 }, { 0,5, 1,3.5, 2.5,3, 4,3 } },
  ['s'] = { { 5,3.8, 4,3, 1,3, 0,4, 1,5.2, 4,5.8, 5,7, 4,8, 1,8, 0,7.2 } },
  ['t'] = { { 1.5,1, 1.5,7, 2.5,8, 4,8 }, { 0,3, 4,3 } },
  ['u'] = { { 0,3, 0,7, 1,8, 4,8, 5,7 }, { 5,3, 5,8 } },
  ['v'] = { { 0,3, 2.5,8, 5,3 } },
  ['w'] = { { 0,3, 1.8,8, 3.5,4, 5.2,8, 7,3 } },
  ['x'] = { { 0,3, 5,8 }, { 5,3, 0,8 } },
  ['y'] = { { 0,3, 2.5,8 }, { 5,3, 2.5,8, 1.5,10, 0.5,10 } },
  ['z'] = { { 0,3, 5,3, 0,8, 5,8 } },
  -- punctuation and signs
  ['.'] = { { 1,7, 1,8 } },
  [','] = { { 1,7, 1,8, 0.2,9.5 } },
  [':'] = { { 1,3, 1,4 }, { 1,7, 1,8 } },
  [';'] = { { 1,3, 1,4 }, { 1,7, 1,8, 0.2,9.5 } },
  ['!'] = { { 1,0, 1,5.5 }, { 1,7.3, 1,8 } },
  ['?'] = { { 0,1.5, 1,0, 4,0, 5,1, 5,3, 2.5,4.5, 2.5,5.5 }, { 2.5,7.2, 2.5,8 } },
  ['('] = { { 3,0, 1,2, 1,6, 3,8 } },
  [')'] = { { 0,0, 2,2, 2,6, 0,8 } },
  ['['] = { { 3,0, 0,0, 0,8, 3,8 } },
  [']'] = { { 0,0, 3,0, 3,8, 0,8 } },
  ['-'] = { { 0.5,4, 4.5,4 } },
  ['+'] = { { 0.5,4, 4.5,4 }, { 2.5,2, 2.5,6 } },
  ['='] = { { 0,3, 5,3 }, { 0,5.5, 5,5.5 } },
  ['*'] = { { 2.5,1, 2.5,5 }, { 0.6,2, 4.4,4 }, { 4.4,2, 0.6,4 } },
  ['/'] = { { 0,8, 4,0 } },
  ['\\'] = { { 0,0, 4,8 } },
  ['_'] = { { 0,9, 5,9 } },
  ["'"] = { { 1,0, 1,2.5 } },
  ['"'] = { { 0.5,0, 0.5,2.5 }, { 3,0, 3,2.5 } },
  ['<'] = { { 4.5,1, 0.5,4.5, 4.5,8 } },
  ['>'] = { { 0.5,1, 4.5,4.5, 0.5,8 } },
  ['#'] = { { 1.5,0, 1,8 }, { 4,0, 3.5,8 }, { 0,2.5, 5,2.5 }, { 0,5.5, 5,5.5 } },
  ['%'] = { { 0,0, 1.5,0, 1.5,1.5, 0,1.5, 0,0 }, { 3.5,6.5, 5,6.5, 5,8, 3.5,8, 3.5,6.5 }, { 0.3,8, 4.7,0 } },
  ['&'] = { { 5,8, 1.5,3.5, 1.5,1, 2.5,0, 3.5,1, 3.5,2.5, 0,5.5, 0,7, 1,8, 3,8, 5,5.5 } },
  ['$'] = { { 5,1, 4,0, 1,0, 0,1, 0,3, 1,4, 4,4, 5,5, 5,7, 4,8, 1,8, 0,7 }, { 2.5,-1, 2.5,9 } },
  ['@'] = { { 3.5,5.5, 2,5.5, 2,3.5, 3.5,3.5, 3.5,6, 4.5,6, 4.5,2, 3.7,1, 1.2,1, 0,2.5, 0,6.5, 1,8, 4,8 } },
  ['~'] = { { 0,5, 1.2,3.8, 2.5,5, 3.8,6.2, 5,5 } },
  ['^'] = { { 0,3, 2.5,0, 5,3 } },
  ['|'] = { { 1,0, 1,9 } },
}

-- the width of a character's cell where it is not 5 (the next character starts 2 units after it)
VWIDTH = { ['I'] = 3, ['M'] = 7, ['W'] = 7, ['m'] = 7, ['w'] = 7, ['f'] = 4, ['r'] = 4, ['t'] = 4, ['i'] = 2, ['j'] = 2,
           ['l'] = 2, ['.'] = 2, [','] = 2, [':'] = 2, [';'] = 2, ['!'] = 2, ['('] = 3, [')'] = 3, ['['] = 3, [']'] = 3,
           ['/'] = 4, ['\\'] = 4, ["'"] = 2, ['"'] = 4, ['|'] = 2 }

function vfont_advance(ch)
  if ch == ' ' then return 3 end
  return (VWIDTH[ch] or 5) + 2
end

-- A character's strokes as runs that can each be drawn in one call (a polyline): a stroke is cut
-- where it turns sharply (more than 100 degrees, the tips of V, W, M...), where a joined line would
-- grow a spike, so those corners look as before. Found once per character.
VRUNS = {}
function vfont_runs(ch)
  local runs = VRUNS[ch]
  if runs then return runs end
  runs = {}
  for _, st in ipairs(VFONT[ch] or {}) do
    local run = { st[1], st[2] }
    for j = 3, #st, 2 do
      run[#run + 1], run[#run + 2] = st[j], st[j + 1]
      if j + 3 <= #st then
        local ax, ay = st[j] - st[j - 2], st[j + 1] - st[j - 1]
        local bx, by = st[j + 2] - st[j], st[j + 3] - st[j + 1]
        local cos = (ax * bx + ay * by) / math.sqrt((ax * ax + ay * ay) * (bx * bx + by * by))
        if cos < math.cos(math.rad(100)) then
          runs[#runs + 1] = run
          run = { st[j], st[j + 1] }
        end
      end
    end
    runs[#runs + 1] = run
  end
  VRUNS[ch] = runs
  return runs
end

-- the runs of `text` placed in the box, as point arrays for DrawList_AddPolyline
function vtext_paths(text, bx, by, bw, bh, ccw, zoom)
  local paths = {}
  local units = 0
  for i = 1, #text do units = units + vfont_advance(text:sub(i, i)) end
  units = units - 2
  local s = math.min(1.15 * zoom, (bh - 12) / units, (bw - 6) / 8)      -- a bit smaller than the box allows
  if s <= 0 then return paths end
  local len, thick = units * s, 8 * s
  local cx, cy = bx + bw / 2, by + bh / 2
  local ox, oy, dux, duy, dvx, dvy
  if ccw then
    ox, oy, dux, duy, dvx, dvy = cx - thick / 2, cy + len / 2, 0, -1, 1, 0
  else
    ox, oy, dux, duy, dvx, dvy = cx + thick / 2, cy - len / 2, 0, 1, -1, 0
  end
  local u = 0
  for i = 1, #text do
    local ch = text:sub(i, i)
    if VFONT[ch] then
      for _, run in ipairs(vfont_runs(ch)) do
        local arr = reaper.new_array(#run)
        for j = 1, #run, 2 do
          local gu, gv = u + run[j] * s, run[j + 1] * s
          arr[j], arr[j + 1] = ox + dux * gu + dvx * gv, oy + duy * gu + dvy * gv
        end
        paths[#paths + 1] = arr
      end
    end
    u = u + vfont_advance(ch) * s
  end
  return paths
end

-- Draws `text` rotated a quarter turn inside the box (bx, by, bw, bh), centered, as big as fits.
-- ccw: reads from bottom to top (a control on the left); otherwise top to bottom (control on the right).
-- memo (a table kept by the caller, optional): the placed strokes are kept there and drawn again as
-- they are while the text and the box don't change.
function draw_vtext(dl, text, bx, by, bw, bh, col, ccw, zoom, memo)
  zoom = zoom or 1
  local paths
  if memo then
    local key = text .. '|' .. bx .. '|' .. by .. '|' .. bw .. '|' .. bh .. '|' .. (ccw and 1 or 0) .. '|' .. zoom
    if memo.vkey ~= key then memo.vkey, memo.vpaths = key, vtext_paths(text, bx, by, bw, bh, ccw, zoom) end
    paths = memo.vpaths
  else
    paths = vtext_paths(text, bx, by, bw, bh, ccw, zoom)
  end
  for i = 1, #paths do ig.DrawList_AddPolyline(dl, paths[i], col, 0, 1.5 * zoom) end
end

---------------------------------------------------------------- small drawings

-- a small padlock, h tall, centered on cx, cy: a body and its shackle
function draw_lock(dl, cx, cy, h, col)
  local bw, bh = h * 0.72, h * 0.5
  local by = cy + h / 2 - bh                       -- the top of the body
  ig.DrawList_AddRectFilled(dl, cx - bw / 2, by, cx + bw / 2, cy + h / 2, col, h * 0.1)
  -- the shackle: up the left side, over the top, down the right side
  local sr, top = bw * 0.32, cy - h / 2 + bw * 0.32
  ig.DrawList_PathLineTo(dl, cx - sr, by + 0.5)
  ig.DrawList_PathArcTo(dl, cx, top, sr, math.pi, 2 * math.pi)
  ig.DrawList_PathLineTo(dl, cx + sr, by + 0.5)
  ig.DrawList_PathStroke(dl, col, 0, math.max(1.2, h * 0.12))
end

-- a push pin (a thumb tack seen from the side, 15 px tall) centered on cx, cy
function draw_pin(dl, cx, cy, col)
  ig.DrawList_AddRectFilled(dl, cx - 4.5, cy - 7.5, cx + 4.5, cy - 5, col, 1.5)                                   -- the head
  ig.DrawList_AddQuadFilled(dl, cx - 3, cy - 5, cx + 3, cy - 5, cx + 2, cy + 1, cx - 2, cy + 1, col)             -- the body
  ig.DrawList_AddRectFilled(dl, cx - 6, cy + 1, cx + 6, cy + 3, col, 1)                                          -- the plate
  ig.DrawList_AddLine(dl, cx, cy + 3, cx, cy + 8, col, 1.8)                                                      -- the needle
end

-- A link button drawn as a chain: two round links hooked together (each passing over the other once, shaded in greys to look
-- like metal) when the parameter is linked (a click unlinks it), apart when it is not (a click chooses one). Placed at the
-- cursor, sz pixels square; id must be unique in the window. tip: the tooltip. Returns true when clicked.
function chain_button(id, linked, sz, tip, glow)
  local x, y = ig.GetCursorScreenPos(ctx)
  ig.InvisibleButton(ctx, id, sz, sz)
  local hov = ig.IsItemHovered(ctx)
  local dl = ig.GetWindowDrawList(ctx)
  if glow and linked then            -- (glow: the color of the rack it is linked to: a soft halo behind the chain)
    local gx, gy = x + sz / 2, y + sz / 2
    for i, a in ipairs({ 0x14, 0x20, 0x34 }) do ig.DrawList_AddCircleFilled(dl, gx, gy, sz * (0.66 - 0.1 * i), (glow & 0xFFFFFF00) | a, 0) end
  end
  local ink = ig.GetStyleColor(ctx, ig.Col_Text())
  local light = (((ink >> 24) & 255) * 0.3 + ((ink >> 16) & 255) * 0.59 + ((ink >> 8) & 255) * 0.11) > 128     -- (a light ink: a dark panel)
  -- the greys: g1 the highlight, g2 the body, g3 the shadow (lighter overall on a dark panel, darker on a light one)
  local a = (linked or hov) and 0xFF or 0xA0
  local g1, g2, g3
  if light then g1, g2, g3 = 0xE0E0E000, 0x90909000, 0x38383800 else g1, g2, g3 = 0xF4F4F400, 0xA8A8A800, 0x50505000 end
  if hov then if light then g1, g2, g3 = 0xFFFFFF00, 0xB8B8B800, 0x48484800 else g1, g2, g3 = 0xFFFFFF00, 0xC8C8C800, 0x60606000 end end
  g1, g2, g3 = g1 | a, g2 | a, g3 | a
  local cx, cy = x + sz / 2, y + sz / 2
  local dx, dy = 0.7071, -0.7071                       -- the chain runs from the bottom left to the top right
  local r, L = 0.19 * sz, 0.07 * sz                    -- a link: round (the radius of its ends, half its straight part)
  local d = (linked and 0.30 or 0.72) * sz             -- how far apart the two links' centers are
  local t = math.max(2, 0.13 * sz)                     -- the thickness of the metal
  local phi = math.atan(dy, dx)
  -- the points of a link's outline (its two ends joined); from, to: only part of it (the half turn of one end, 0..6)
  local function path(mx, my, end_i, k0, k1, ox, oy)
    for k = k0, k1 do
      local sgn = end_i == 1 and 1 or -1
      local ex, ey = mx + dx * L * sgn + (ox or 0), my + dy * L * sgn + (oy or 0)
      local ang = phi + (end_i == 1 and math.pi / 2 or -math.pi / 2) - math.pi * k / 6
      ig.DrawList_PathLineTo(dl, ex + math.cos(ang) * r, ey + math.sin(ang) * r)
    end
  end
  local function stroke(closed_or_not, mx, my, end_i, k0, k1)
    -- shadow side (wide, dark), the body, then the thin highlight on its upper left: a tube
    for pass = 1, 3 do
      local ox, oy = 0, 0
      if pass == 3 then ox, oy = -0.07 * sz, -0.07 * sz end
      if end_i == 0 then
        path(mx, my, 1, 0, 6, ox, oy); path(mx, my, 2, 0, 6, ox, oy)
      else
        path(mx, my, end_i, k0, k1, ox, oy)
      end
      ig.DrawList_PathStroke(dl, pass == 1 and g3 or (pass == 2 and g2 or g1), closed_or_not and 1 or 0, pass == 1 and t or (pass == 2 and t * 0.6 or t * 0.22))
    end
  end
  local ax, ay = cx - dx * d / 2, cy - dy * d / 2        -- the first link (bottom left), then the second (top right)
  local bx, by = cx + dx * d / 2, cy + dy * d / 2
  stroke(true, ax, ay, 0)
  stroke(true, bx, by, 0)
  if linked then stroke(false, ax, ay, 1, 0, 3) end       -- (the first link's top end passes back over the second one on one side)
  if tip and hov then ig.SetTooltip(ctx, tip) end
  return ig.IsItemClicked(ctx, 0)
end

-- A small toggle drawn as a return arrow (a U-turn): on, it is lit and framed. For "go back to the default when released".
-- Placed at the cursor, sz pixels square. Returns true when clicked.
-- the return arrow itself (return_button, and buttons that are painted apart from where they are clicked)
function paint_return_arrow(dl, x, y, sz, on, hov, disabled)
  local ink = ig.GetStyleColor(ctx, ig.Col_Text())
  local col = (ink & 0xFFFFFF00) | (disabled and 0x35 or (on and 0xFF or (hov and 0xC0 or 0x70)))
  local cx, cy = x + sz / 2, y + sz / 2
  if on and not disabled then
    ig.DrawList_AddRectFilled(dl, x + 1, y + 1, x + sz - 1, y + sz - 1, (ink & 0xFFFFFF00) | 0x22, 5, 0)
    ig.DrawList_AddRect(dl, x + 1.5, y + 1.5, x + sz - 1.5, y + sz - 1.5, (ink & 0xFFFFFF00) | 0x90, 5, 0, 1)
  end
  local r = sz * 0.26
  -- an arc almost all the way round, counter-clockwise (the mirror of a clockwise one), ending in an arrowhead
  local a0, a1 = 0.85 * math.pi, -0.8 * math.pi
  ig.DrawList_PathArcTo(dl, cx, cy, r, a0, a1, 20)
  ig.DrawList_PathStroke(dl, col, 0, math.max(1.5, sz * 0.08))
  local ex, ey = cx + math.cos(a1) * r, cy + math.sin(a1) * r
  local tx, ty = math.sin(a1), -math.cos(a1)              -- (the way it is going there)
  local nx, ny = math.cos(a1), math.sin(a1)
  local h = sz * 0.17
  ig.DrawList_AddTriangleFilled(dl, ex + tx * h, ey + ty * h, ex - tx * h * 0.2 + nx * h * 0.8, ey - ty * h * 0.2 + ny * h * 0.8,
                                ex - tx * h * 0.2 - nx * h * 0.8, ey - ty * h * 0.2 - ny * h * 0.8, col)
end

function return_button(id, on, sz, tip, disabled)
  local x, y = ig.GetCursorScreenPos(ctx)
  ig.InvisibleButton(ctx, id, sz, sz)
  local hov = ig.IsItemHovered(ctx)
  paint_return_arrow(ig.GetWindowDrawList(ctx), x, y, sz, on, hov, disabled)
  if tip and hov then ig.SetTooltip(ctx, tip) end
  return (not disabled) and ig.IsItemClicked(ctx, 0)
end
