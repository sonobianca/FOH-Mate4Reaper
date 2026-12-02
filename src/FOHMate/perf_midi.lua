-- FOHMate/perf_midi.lua: MIDI mapping of the Performance panel's controls.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT
--
-- A control (encoder, slider, button) can be assigned one MIDI message: a CC or a note, on a channel (or any). It is kept in the
-- control's settings: pm.mk ('cc' / 'note'), pm.mn (the number), pm.mc (the channel 0..15, -1 = any), pm.mm (the mode: 'abs'
-- absolute, 'rel1' / 'rel2' / 'rel3' relative), pm.mpu (takeover: pick up). The messages come from every MIDI input that is
-- enabled in REAPER's preferences (MIDI_GetRecentInputEvent), read once a frame. In MIDI learn mode (the DIN button) the selected
-- controls listen: the first message gets assigned to all of them.

PERF_MIDI = { seq = nil, in_t = -10, out_t = -10, listen = false, rt = {}, selkey = '' }
PERF_MIDI_TYPES = { encoder = true, slider = true, button = true }               -- what a message can drive
PERF_MIDI_KINDS = { { 'cc', 'CC' }, { 'note', 'Note' } }
PERF_MIDI_MODES = { { 'abs', 'Absolute' }, { 'rel1', 'Relative: two\'s complement' }, { 'rel2', 'Relative: sign bit' },
                    { 'rel3', 'Relative: offset (64 = no move)' } }
PERF_MIDI_NOTES = { 'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B' }

-- the assignment of a control: { kind, num, ch, mode, pu } or nil
function perf_midi_of(c)
  local pm = c.params
  if not PERF_MIDI_TYPES[c.type] or not pm.mk then return nil end
  return { kind = pm.mk, num = pm.mn or 0, ch = pm.mc or -1, mode = pm.mm or 'abs', pu = pm.mpu == true }
end

-- "CC 74, channel 1" / "Note C3, any channel"
function perf_midi_text(a)
  if not a then return 'No MIDI assigned' end
  local what
  if a.kind == 'note' then what = ('Note %s%d'):format(PERF_MIDI_NOTES[a.num % 12 + 1], math.floor(a.num / 12) - 2)
  else what = 'CC ' .. a.num end
  return what .. ', ' .. (a.ch >= 0 and ('channel ' .. (a.ch + 1)) or 'any channel')
end

function perf_midi_assign(c, msg)
  local pm = c.params
  pm.mk, pm.mn, pm.mc = msg.kind, msg.num, msg.ch
  pm.mm = pm.mm or 'abs'
  PERF_MIDI.rt[c.id] = nil
end

function perf_midi_clear(c)
  local pm = c.params
  pm.mk, pm.mn, pm.mc, pm.mm, pm.mpu = nil, nil, nil, nil, nil
  PERF_MIDI.rt[c.id] = nil
end

-- what a message moves: get() the position 0..1, set(n) puts it there. The linked FX parameter, or an XY pad's property.
local function target(c)
  local pm = c.params
  if pm.psrc then
    local pr = perf_prop(c)
    if pr then return function() return pr.norm end, pr.apply end
  end
  local tr = pm.tr and perf_track(pm.tr)
  local fxi = tr and fx_guid_map(tr)[pm.fx]
  if fxi and c.type ~= 'button' then
    -- an encoder / slider: the message turns the control like the mouse does, so the value follows its limits, its curve and its
    -- direction: 0 .. 127 is the whole dial (the limits hold it)
    local A = perf_xy_axis(c, 'x')
    if A.live then
      -- the handle remembers where the controller put it (the control's own memo), the pink dot shows the value that results
      local cm = PERF_MM[c.id]
      if not cm then cm = {}; PERF_MM[c.id] = cm end
      cm.M = A.M
      cm.jump_fn = cm.jump_fn or function(cc, prev)
        local m = cm.M
        local dir = (cc >= prev) and 1 or -1
        if m.inv then dir = -dir end
        local x = param_map_skip(m, param_map_flip(m, cc), dir)
        return x and param_map_flip(m, x) or prev
      end
      A.mm = cm
      A.cpos = param_ctl_pos(A.M, A.norm, cm, nil)
      -- 0 .. 127 is the whole travel of the dial, as dragging from one end to the other; the limits then hold it where they stop it
      -- (a range without 'use the full range of motion' occupies only a part of the dial: the CC at 0 sits at its lowest limit)
      -- the handle shows where the controller is (even past a limit), the pink dot the value that results inside the limits
      return function() return clamp(A.cpos, 0, 1) end,
             function(n)
               n = clamp(n, 0, 1)
               perf_xy_apply(A, n)
               cm.cpos = n
               cm.hand_raw = true
             end
    elseif A.bad and A.kind and A.kind.kind == 'steps' and A.kind.steps and A.kind.steps > 1 then   -- a stepped encoder: it sits on a step
      return function() return reaper.TrackFX_GetParamNormalized(tr, fxi, pm.idx) end,
             function(n) reaper.TrackFX_SetParamNormalized(tr, fxi, pm.idx, param_on_step(n, A.kind.steps)) end
    end
  end
  if fxi then
    return function() return reaper.TrackFX_GetParamNormalized(tr, fxi, pm.idx) end,
           function(n) reaper.TrackFX_SetParamNormalized(tr, fxi, pm.idx, n) end
  end
end

-- a relative message as a step (in ticks, + up, - down)
local function rel_step(mode, v)
  if mode == 'rel1' then return v < 64 and v or v - 128 end
  if mode == 'rel2' then return (v & 64) ~= 0 and -(v & 63) or (v & 63) end
  return v - 64
end

-- one message drives the controls assigned to it
local function drive(msg)
  for _, c in ipairs(PERF_CTLS) do
    local a = perf_midi_of(c)
    if a and a.kind == msg.kind and a.num == msg.num and (a.ch < 0 or a.ch == msg.ch) then
      local get, set = target(c)
      if get then
        local pm = c.params
        if c.type == 'button' then
          local lo, hi = pm.off_val or 0, pm.on_val or 1
          local pressed = msg.val >= 64 and not msg.off
          if pm.mode == 'momentary' then
            set(pressed and hi or lo)
          elseif pressed then                                           -- toggle: each press switches
            local cur = get()
            set((math.abs(cur - hi) < math.abs(cur - lo)) and lo or hi)
          end
        elseif a.mode == 'abs' then
          local v = (msg.off and 0 or msg.val) / 127
          local rt = PERF_MIDI.rt[c.id]
          if not rt then rt = {}; PERF_MIDI.rt[c.id] = rt end
          local cur = get()
          if rt.last and math.abs(cur - rt.last) > 0.03 then rt.eng = false end     -- (changed from somewhere else: pick up again)
          if a.pu and not rt.eng then
            -- takeover: wait until the controller reaches (or crosses) where the control is
            if math.abs(v - cur) <= 0.02 or (rt.prev and (rt.prev - cur) * (v - cur) <= 0) then rt.eng = true else rt.prev = v end
            if not rt.eng then v = nil end
          end
          if v then set(v); rt.last = v; rt.eng = true end
        else
          local d = rel_step(a.mode, msg.val)
          if d ~= 0 then set(clamp(get() + d / 100, 0, 1)) end
        end
      end
    end
  end
end

-- the selected controls that a message can be assigned to
local function learners()
  local out = {}
  for _, c in ipairs(perf_selection()) do if PERF_MIDI_TYPES[c.type] then out[#out + 1] = c end end
  return out
end

local function handle(msg)
  if S.midi_learn and PERF_MIDI.listen and not msg.off then
    local sel = learners()
    if #sel > 0 then
      for _, c in ipairs(sel) do perf_midi_assign(c, msg) end
      PERF_MIDI.listen = false                                           -- (done: the next message does not assign again)
      perf_save('MIDI assignment')
      return
    end
  end
  drive(msg)
end

-- Reads the new MIDI messages and handles them. Called every frame.
function perf_midi_poll()
  if not reaper.MIDI_GetRecentInputEvent then return end
  perf_load_if_needed()
  local first = PERF_MIDI.seq == nil
  local last = PERF_MIDI.seq or 0
  local newest
  local msgs = {}
  for i = 0, 127 do
    local seq, buf = reaper.MIDI_GetRecentInputEvent(i)
    if not seq or seq == 0 or not buf or #buf == 0 then break end
    if i == 0 then newest = seq end
    if first or seq == last or (seq < last and last - seq < 1000000) then break end
    table.insert(msgs, 1, buf)
  end
  if newest then PERF_MIDI.seq = newest elseif first then PERF_MIDI.seq = 0 end
  if first then return end                                                   -- (what came before the script started is not ours)
  for _, buf in ipairs(msgs) do
    local b1, b2, b3 = buf:byte(1, 3)
    if b1 and b1 < 0xF0 then
      local st, ch = b1 & 0xF0, b1 & 0x0F
      local msg
      if st == 0x90 and (b3 or 0) > 0 then msg = { kind = 'note', num = b2, ch = ch, val = b3 }
      elseif st == 0x80 or st == 0x90 then msg = { kind = 'note', num = b2, ch = ch, val = 0, off = true }
      elseif st == 0xB0 then msg = { kind = 'cc', num = b2, ch = ch, val = b3 or 0 } end
      if msg then
        PERF_MIDI.in_t = reaper.time_precise()
        handle(msg)
      end
    end
  end
end

-- the little DIN connector icon (5 pins on an arc, a notch): lit while MIDI learn is on
function draw_din_icon(dl, x, y, s, on, hov)
  local ink = perf_ink()
  local col = (ink & 0xFFFFFF00) | ((on or hov) and 0xFF or 0xC0)
  if on or hov then ig.DrawList_AddRectFilled(dl, x, y, x + s, y + s, (ink & 0xFFFFFF00) | (on and 0x40 or 0x28), ROUNDING) end
  ig.DrawList_AddRect(dl, x, y, x + s, y + s, (hov or on) and col or ((ink & 0xFFFFFF00) | 0x80), ROUNDING, 0, hov and 2 or 1)
  local cx, cy, r = x + s / 2, y + s / 2 + s * 0.04, s * 0.32
  ig.DrawList_AddCircle(dl, cx, cy, r, col, 0, 1.5)
  ig.DrawList_AddRectFilled(dl, cx - r * 0.22, cy + r - 2, cx + r * 0.22, cy + r + 2.5, col, 0)          -- the notch
  for i = 0, 4 do                                                            -- the five pins on the upper half
    local a = math.pi * (1 + i / 4)
    local px, py = cx + math.cos(a) * r * 0.62, cy + math.sin(a) * r * 0.62
    ig.DrawList_AddCircleFilled(dl, px, py, math.max(1.2, s * 0.045), col, 0)
  end
end

-- the two LEDs (incoming, outgoing) stacked, drawn in the area (x, y, w, h)
function draw_midi_leds(dl, x, y, w, h)
  local now = reaper.time_precise()
  local r = math.min(w / 2, h / 4) - 1
  for i, key in ipairs({ 'in_t', 'out_t' }) do
    local cx, cy = x + w / 2, y + h * (i == 1 and 0.27 or 0.73)
    local lit = clamp(1 - (now - PERF_MIDI[key]) / 0.18, 0, 1)
    local base = i == 1 and 0x30E060 or 0xFFA030
    ig.DrawList_AddCircleFilled(dl, cx, cy, r, (base << 8) | (0x30 + math.floor(0xB0 * lit)), 0)
    ig.DrawList_AddCircle(dl, cx, cy, r, (base << 8) | 0x90, 0, 1)
  end
end

-- MIDI learn: every control that takes a message is outlined: grey with no assignment, green with one, amber (with a glow) when
-- selected (pulsing while it listens). g: the panel's grid.
function perf_midi_overlay(dl, g)
  local sel = perf_selection()
  local key = ''
  for _, c in ipairs(sel) do key = key .. c.id .. ',' end
  if key ~= PERF_MIDI.selkey then PERF_MIDI.selkey = key; PERF_MIDI.listen = key ~= '' end     -- (picking controls makes them listen)
  local pulse = 0.5 + 0.5 * math.sin(reaper.time_precise() * 5)
  for _, c in ipairs(PERF_CTLS) do
    if PERF_MIDI_TYPES[c.type] and perf_visible(c, g) then
      local x1, y1, x2, y2 = perf_bounds(c, g)
      x1, y1, x2, y2 = x1 + 1, y1 + 1, x2 - 1, y2 - 1
      local on, a = PERF_SELSET[c.id], perf_midi_of(c)
      if on then
        local k = (PERF_MIDI.listen and pulse or 1)
        for i = 3, 1, -1 do
          ig.DrawList_AddRect(dl, x1 - i * 2, y1 - i * 2, x2 + i * 2, y2 + i * 2, 0xFFC04000 | math.floor((0x50 - i * 0x14) * (0.4 + 0.6 * k)), 8, 0, 2)
        end
        ig.DrawList_AddRect(dl, x1, y1, x2, y2, 0xFFC048FF, 6, 0, 2)
      elseif a then ig.DrawList_AddRect(dl, x1, y1, x2, y2, 0x38D8A0FF, 6, 0, 2)
      else ig.DrawList_AddRect(dl, x1, y1, x2, y2, 0xA8B0C0B0, 6, 0, 1) end
    end
  end
end

-- the Inspector's MIDI section of a control that takes a message (one control selected)
function perf_midi_options(c)
  local pm = c.params
  local a = perf_midi_of(c)
  ig.Spacing(ctx)
  ig.Separator(ctx)
  ig.Text(ctx, 'MIDI')
  ig.AlignTextToFramePadding(ctx)
  if a then ig.TextColored(ctx, 0x38D8A0FF, perf_midi_text(a)) else ig.TextDisabled(ctx, 'No MIDI assigned') end
  if ig.Button(ctx, S.midi_learn and PERF_MIDI.listen and 'Listening...' or 'Listen for a message') then
    S.midi_learn, PERF_MIDI.listen = true, true
    PERF_SEL, PERF_MULTI = c.id, { [c.id] = true }
    PERF_MIDI.selkey = c.id .. ','
  end
  if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Turns MIDI learn on and waits: the next CC or note you send is assigned to this control.') end
  if a then
    ig.SameLine(ctx)
    if ig.Button(ctx, 'Clear') then perf_midi_clear(c); perf_save('Clear a MIDI assignment'); a = nil end
  end
  if not a then return end
  local COL = 70
  field_caption('Message', COL)
  local k = perf_meter_combo('midik', PERF_MIDI_KINDS, a.kind)
  if k then pm.mk = k; perf_save('MIDI assignment') end
  field_caption('Number', COL)
  ig.SetNextItemWidth(ctx, 80)
  local rv, n = ig.InputInt(ctx, '##midin', a.num, 1, 10)
  if rv then pm.mn = clamp(n, 0, 127); PERF_MIDI.rt[c.id] = nil end
  if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('MIDI assignment') end
  field_caption('Channel', COL)
  ig.SetNextItemWidth(ctx, field_right())
  local chs = { { '-1', 'Any channel' } }
  for i = 1, 16 do chs[#chs + 1] = { tostring(i - 1), 'Channel ' .. i } end
  local kc = perf_meter_combo('midic', chs, tostring(a.ch))
  if kc then pm.mc = tonumber(kc); perf_save('MIDI assignment') end
  if c.type ~= 'button' then
    field_caption('Mode', COL)
    local km = perf_meter_combo('midim', PERF_MIDI_MODES, a.mode)
    if km then pm.mm = km; perf_save('MIDI assignment') end
    local rp, vp = ig.Checkbox(ctx, 'Pick up (wait until the controller reaches the value)', a.pu)
    if rp then pm.mpu = vp; PERF_MIDI.rt[c.id] = nil; perf_save('MIDI assignment') end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Off: the control jumps to where the controller is. On: it stays where it is until the controller crosses its value, so a fader that is far away does not make it jump.') end
  else
    ig.PushTextWrapPos(ctx, 0)
    ig.TextDisabled(ctx, 'A toggle button switches at each note on (or CC of 64 and up); a momentary one is on while it is held.')
    ig.PopTextWrapPos(ctx)
  end
end

-- the connections icon: three nodes joined together (the button that opens the list of every assignment)
function draw_midi_conn_icon(dl, x, y, s, on, hov)
  local ink = perf_ink()
  local col = (ink & 0xFFFFFF00) | ((on or hov) and 0xFF or 0xC0)
  if on or hov then ig.DrawList_AddRectFilled(dl, x, y, x + s, y + s, (ink & 0xFFFFFF00) | (on and 0x40 or 0x28), ROUNDING) end
  ig.DrawList_AddRect(dl, x, y, x + s, y + s, (hov or on) and col or ((ink & 0xFFFFFF00) | 0x80), ROUNDING, 0, hov and 2 or 1)
  local r = math.max(1.8, s * 0.075)
  local a, b, c = { x + s * 0.3, y + s * 0.32 }, { x + s * 0.7, y + s * 0.32 }, { x + s * 0.5, y + s * 0.72 }
  ig.DrawList_AddLine(dl, a[1], a[2], b[1], b[2], col, 1.5)
  ig.DrawList_AddLine(dl, a[1], a[2], c[1], c[2], col, 1.5)
  ig.DrawList_AddLine(dl, b[1], b[2], c[1], c[2], col, 1.5)
  for _, p in ipairs({ a, b, c }) do ig.DrawList_AddCircleFilled(dl, p[1], p[2], r, col, 0) end
end

---------------------------------------------------------------- the list of assignments

PERF_MIDI_LIST = { find = '', page = '', typ = '', kind = '', ch = '', show = 'assigned', sort = 'page', desc = false }
PERF_MIDI_TYPE_NAMES = { encoder = 'Encoder', slider = 'Slider', button = 'Button' }

local function list_combo(id, width, cur_label, items, cur_key)
  local picked
  ig.SetNextItemWidth(ctx, width)
  if ig.BeginCombo(ctx, '##' .. id, cur_label) then
    for _, it in ipairs(items) do
      if ig.Selectable(ctx, it[2] .. '##' .. id .. it[1], it[1] == cur_key) then picked = it[1] end
    end
    ig.EndCombo(ctx)
  end
  return picked
end

local function label_of(items, key) for _, it in ipairs(items) do if it[1] == key then return it[2] end end return items[1][2] end

-- the window: a search box and filters at the top, then one row per control that takes a message, each editable
function draw_perf_midi_list()
  if not S.midi_list then return end
  if is_locked() then S.midi_list = false; return end                            -- (Show mode does not change assignments)
  perf_load_if_needed()
  ig.SetNextWindowSizeConstraints(ctx, 800, 300, 100000, 100000)               -- (never so small that the list is cropped)
  local vis, open = begin_window('perf_midi_list', 'MIDI assignments', 860, 460, true)
  if vis then
    local L = PERF_MIDI_LIST
    -- the search box, then the filters: they flow onto the next line when the window is narrow
    local avail = ig.GetContentRegionAvail(ctx)
    local sp = select(1, ig.GetStyleVar(ctx, ig.StyleVar_ItemSpacing()))
    local used = 0
    local function place(wd)
      if used > 0 and used + sp + wd <= avail then ig.SameLine(ctx); used = used + sp + wd else used = wd end
    end
    place(220)
    ig.SetNextItemWidth(ctx, 220)
    local rv, t = ig.InputTextWithHint(ctx, '##mlfind', 'Search: a control, a page, CC 74...', L.find)
    if rv then L.find = t end
    local pages = { { '', 'All pages' } }
    for _, pg in ipairs(PERF_PAGES) do pages[#pages + 1] = { pg.id, pg.name } end
    place(120)
    local k = list_combo('mlpage', 120, label_of(pages, L.page), pages, L.page)
    if k then L.page = k end
    local types = { { '', 'All controls' }, { 'encoder', 'Encoders' }, { 'slider', 'Sliders' }, { 'button', 'Buttons' } }
    place(110)
    k = list_combo('mltype', 110, label_of(types, L.typ), types, L.typ)
    if k then L.typ = k end
    local kinds = { { '', 'CC and notes' }, { 'cc', 'CC only' }, { 'note', 'Notes only' } }
    place(110)
    k = list_combo('mlkind', 110, label_of(kinds, L.kind), kinds, L.kind)
    if k then L.kind = k end
    local chans = { { '', 'All channels' }, { '-1', 'Any channel' } }
    for i = 1, 16 do chans[#chans + 1] = { tostring(i - 1), 'Channel ' .. i } end
    place(110)
    k = list_combo('mlch', 110, label_of(chans, L.ch), chans, L.ch)
    if k then L.ch = k end
    local shows = { { 'assigned', 'Assigned' }, { 'free', 'Not assigned' }, { 'all', 'Both' } }
    place(110)
    k = list_combo('mlshow', 110, label_of(shows, L.show), shows, L.show)
    if k then L.show = k end

    -- the rows that pass the filters
    local rows, total = {}, 0
    local low = L.find:lower()
    local pidx = {}
    for i, pg in ipairs(PERF_PAGES) do pidx[pg.id] = { i, pg.name } end
    for _, c in ipairs(PERF_CTLS) do
      if PERF_MIDI_TYPES[c.type] then
        total = total + 1
        local a = perf_midi_of(c)
        local pm = c.params
        local name = (pm.caption and pm.caption ~= '' and pm.caption) or pm.pname or (PERF_MIDI_TYPE_NAMES[c.type] .. ' ' .. c.id)
        local pg = pidx[c.page] or { 99, '?' }
        local ok = (L.page == '' or c.page == L.page) and (L.typ == '' or c.type == L.typ)
          and (L.show == 'all' or (L.show == 'assigned') == (a ~= nil))
          and (L.kind == '' or (a and a.kind == L.kind))
          and (L.ch == '' or (a and tostring(a.ch) == L.ch))
        if ok and low ~= '' then
          local hay = (name .. ' ' .. c.id .. ' ' .. pg[2] .. ' ' .. PERF_MIDI_TYPE_NAMES[c.type] .. ' ' .. perf_midi_text(a)):lower()
          for w in low:gmatch('%S+') do if not hay:find(w, 1, true) then ok = false; break end end
        end
        if ok then rows[#rows + 1] = { c = c, a = a, name = name, pg = pg } end
      end
    end
    local function key(r)
      if L.sort == 'control' then return r.name:lower() end
      if L.sort == 'type' then return r.c.type end
      if L.sort == 'message' then return r.a and ((r.a.kind == 'cc' and 0 or 1000) + r.a.num) or 99999 end
      return r.pg[1] * 1e6 + r.c.row * 1000 + r.c.col
    end
    table.sort(rows, function(x, y)
      local kx, ky = key(x), key(y)
      if kx == ky then return x.c.id < y.c.id end
      if L.desc then return kx > ky end
      return kx < ky
    end)
    ig.TextDisabled(ctx, ('%d of %d controls that take a message'):format(#rows, total))

    local flags = ig.TableFlags_RowBg() | ig.TableFlags_BordersInnerV() | ig.TableFlags_ScrollY() | ig.TableFlags_Resizable()
    if ig.BeginTable(ctx, 'midi_tbl', 9, flags, 0, -1) then
      local fixed = ig.TableColumnFlags_WidthFixed()
      ig.TableSetupScrollFreeze(ctx, 0, 1)
      local cols = { { 'Control', 'control', ig.TableColumnFlags_WidthStretch(), 0 }, { 'Page', 'page', fixed, 80 }, { 'Type', 'type', fixed, 64 },
                     { 'Message', 'message', fixed, 80 }, { 'Number', nil, fixed, 76 }, { 'Channel', nil, fixed, 104 },
                     { 'Mode', nil, fixed, 180 }, { 'P. Up', nil, fixed | ig.TableColumnFlags_NoResize(), 44 }, { '', nil, fixed | ig.TableColumnFlags_NoResize(), 28 } }
      for _, col in ipairs(cols) do ig.TableSetupColumn(ctx, col[1] == '' and '##del' or col[1], col[3], col[4]) end
      ig.TableNextRow(ctx, ig.TableRowFlags_Headers())
      for ci, col in ipairs(cols) do
        ig.TableSetColumnIndex(ctx, ci - 1)
        ig.TableHeader(ctx, col[1])
        if col[2] and ig.IsItemClicked(ctx, 0) then
          if L.sort == col[2] then L.desc = not L.desc else L.sort, L.desc = col[2], false end
        end
        if col[2] and ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Click to sort by this column, again to reverse')
        elseif col[1] == 'P. Up' and ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Pick up: the control waits until the controller reaches its value') end
      end
      local del
      for _, r in ipairs(rows) do
        local c, a, pm = r.c, r.a, r.c.params
        ig.TableNextRow(ctx)
        ig.TableSetColumnIndex(ctx, 0)
        if ig.Selectable(ctx, r.name .. '  (' .. c.id .. ')##ml' .. c.id, PERF_SELSET[c.id] == true) then      -- a click goes to the control
          PERF_PAGE_ID, PERF_SEL, PERF_MULTI = c.page, c.id, { [c.id] = true }
        end
        if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Click: go to this control (its page, selected)') end
        ig.TableSetColumnIndex(ctx, 1); ig.AlignTextToFramePadding(ctx); ig.Text(ctx, r.pg[2])
        ig.TableSetColumnIndex(ctx, 2); ig.Text(ctx, PERF_MIDI_TYPE_NAMES[c.type])
        ig.TableSetColumnIndex(ctx, 3)
        local kinds2 = { { 'none', '-' }, { 'cc', 'CC' }, { 'note', 'Note' } }
        local kp = list_combo('k' .. c.id, -1, label_of(kinds2, a and a.kind or 'none'), kinds2, a and a.kind or 'none')
        if kp == 'none' then perf_midi_clear(c); perf_save('Clear a MIDI assignment')
        elseif kp then
          pm.mk = kp
          if not a then pm.mn, pm.mc, pm.mm = 0, -1, 'abs' end
          perf_save('MIDI assignment')
        end
        if a then
          ig.TableSetColumnIndex(ctx, 4)
          ig.SetNextItemWidth(ctx, -1)
          local rn, n = ig.InputInt(ctx, '##n' .. c.id, a.num, 0, 0)
          if rn then pm.mn = clamp(n, 0, 127); PERF_MIDI.rt[c.id] = nil end
          if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('MIDI assignment') end
          ig.TableSetColumnIndex(ctx, 5)
          local chs = { { '-1', 'Any' } }
          for i = 1, 16 do chs[#chs + 1] = { tostring(i - 1), 'Channel ' .. i } end
          local kc = list_combo('c' .. c.id, -1, a.ch >= 0 and ('Channel ' .. (a.ch + 1)) or 'Any', chs, tostring(a.ch))
          if kc then pm.mc = tonumber(kc); perf_save('MIDI assignment') end
          ig.TableSetColumnIndex(ctx, 6)
          if c.type ~= 'button' then
            local km = list_combo('m' .. c.id, -1, label_of(PERF_MIDI_MODES, a.mode), PERF_MIDI_MODES, a.mode)
            if km then pm.mm = km; perf_save('MIDI assignment') end
            ig.TableSetColumnIndex(ctx, 7)
            local aw = ig.GetContentRegionAvail(ctx)
            ig.SetCursorPosX(ctx, ig.GetCursorPosX(ctx) + math.max(0, (aw - ig.GetFrameHeight(ctx)) / 2))      -- (centered)
            local rp, vp = ig.Checkbox(ctx, '##p' .. c.id, a.pu)
            if rp then pm.mpu = vp; PERF_MIDI.rt[c.id] = nil; perf_save('MIDI assignment') end
          end
          ig.TableSetColumnIndex(ctx, 8)
          if ig.SmallButton(ctx, 'x##d' .. c.id) then del = c end
          if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Remove this assignment') end
        end
      end
      if del then perf_midi_clear(del); perf_save('Clear a MIDI assignment') end
      ig.EndTable(ctx)
    end
    ig.End(ctx)
  end
  if not open then S.midi_list = false end
end
