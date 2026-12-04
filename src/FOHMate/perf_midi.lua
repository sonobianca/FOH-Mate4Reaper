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

PERF_MIDI = { seq = nil, in_t = -10, out_t = -10, listen = false, rt = {}, selkey = '', rows = {}, fbs = {}, xy = {}, flash = {}, xyb = {}, xyh = {} }
-- feedback to the controller (LED rings, motorised faders): on or off, and which MIDI output (an index of REAPER's MIDI outputs)
PERF_MIDI.fb = reaper.GetExtState(EXT_SECTION, 'midi_fb') == '1'
PERF_MIDI.out = tonumber(reaper.GetExtState(EXT_SECTION, 'midi_out'))
-- the flash of something just assigned: a green fill that fades in 0.6 s (k: 1 .. 0, nil when over)
function perf_midi_flash_k(key)
  local t = PERF_MIDI.flash[key]
  if not t then return nil end
  local k = 1 - (reaper.time_precise() - t) / 0.6
  if k <= 0 then PERF_MIDI.flash[key] = nil; return nil end
  return k
end

PERF_MIDI_TYPES = { encoder = true, slider = true, button = true }               -- what a message can drive (and a value box you can type in)
PERF_MIDI_TYPE_NAMES = { encoder = 'Encoder', slider = 'Slider', button = 'Button', xy = 'XY pad', valuebox = 'Value box' }

-- does the control take a message? Encoders, sliders and buttons; a value box you can type in; an XY pad (one for each axis)
function perf_midi_can(c)
  if PERF_MIDI_TYPES[c.type] or c.type == 'xy' then return true end
  return c.type == 'valuebox' and c.params.tr ~= nil and c.params.editable == true and not c.params.msrc and not c.params.psrc
end

-- The things that take a message in a control, as units: the control itself, or for an XY pad each of its axes (kept in the axis'
-- own settings). A unit has id, type, params (where the assignment is kept), and for an axis: c (the pad) and axis.
local XY_AXIS_NAMES = { x = 'X (across)', y = 'Y (up)' }
function perf_midi_units(c)
  if c.type ~= 'xy' then return perf_midi_can(c) and { c } or {} end
  local out = {}
  -- A message belongs to the control, not to its parameters: an XY pad has two (across and up) whatever its kind; the control moves
  -- its parameters. (Their settings are kept in the settings of the pad's first two axes.)
  for _, a in ipairs({ 'x', 'y' }) do
    local ax = perf_axis(c, a)
    out[#out + 1] = { id = c.id .. ':' .. a, type = 'xy', params = ax.params, c = c, axis = a, axname = a == 'x' and 'Across (X)' or 'Up (Y)' }
  end
  return out
end
PERF_MIDI_KINDS = { { 'cc', 'CC' }, { 'note', 'Note' } }
PERF_MIDI_MODES = { { 'abs', 'Absolute' }, { 'rel1', 'Relative: two\'s complement' }, { 'rel2', 'Relative: sign bit' },
                    { 'rel3', 'Relative: offset (64 = no move)' } }
PERF_MIDI_NOTES = { 'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B' }

-- the assignment of a control: { kind, num, ch, mode, pu } or nil
function perf_midi_of(c)
  local pm = c.params
  if not pm.mk then return nil end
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
  PERF_MIDI.flash[c.id] = reaper.time_precise()                 -- (it flashes: assigned)
end

-- An XY pad in MIDI learn: the first message goes to its first axis (X), the next different one to the next (Y...). The same message
-- never goes to two axes. After an assignment the axis' track flashes, the pad waits a little (messages that come later are left
-- out: the controller is still moving) and then the next axis glows and listens. Two messages that arrive together go to the first
-- and the second axis in the order they came. Returns true while the pad still waits for more.
PERF_MIDI.xyflash = {}
local function pad_live(c)                                          -- (a pad with at least one parameter linked)
  for _, a in ipairs(PERF_XY_SLOTS) do if perf_xy_axis(c, a).live then return true end end
  return false
end

local function assign_xy(c, msg)
  local st = PERF_MIDI.xy[c.id]
  if not st then st = { i = 1, used = {} }; PERF_MIDI.xy[c.id] = st end
  local now = reaper.time_precise()
  local units = perf_midi_units(c)
  local u
  if st.i <= #units and pad_live(c) then u = units[st.i] end
  if not u then PERF_MIDI.xy[c.id] = nil; return false end
  if st.wait and now < st.wait and st.frame ~= FRAME then return true end        -- (the pause: what comes later is not taken)
  local mk = msg.kind .. ':' .. msg.num .. ':' .. msg.ch
  if st.used[mk] then return true end                                              -- (the same message is never given to two axes)
  perf_midi_assign(u, msg)
  st.used[mk] = true
  PERF_MIDI.xyflash[c.id] = { axis = u.axis, t = now }
  st.i = st.i + 1
  st.frame, st.wait = FRAME, now + 0.6
  if st.only then PERF_MIDI.xy[c.id] = nil; return false end                       -- (one axis asked for: done)
  if st.i <= #units then return true end
  PERF_MIDI.xy[c.id] = nil
  return false
end

-- what to show on an XY pad in MIDI learn: the axis that listens (glows once the pause is over) and the axis just assigned (flashes)
function perf_midi_xy_marks(dl, c, rects)
  local now = reaper.time_precise()
  local function glow(r, col, k)                                   -- the track's own background, no outline round it
    if not r then return end
    ig.DrawList_AddRectFilled(dl, r.x, r.y, r.x + r.w, r.y + r.h, (col & 0xFFFFFF00) | math.floor(0xC0 * k), 4)
  end
  local st = PERF_MIDI.xy[c.id]
  if st and PERF_MIDI.listen and PERF_SELSET[c.id] and now >= (st.wait or 0) then
    local u = perf_midi_units(c)[st.i]
    if u then glow(rects[u.axis] or rects.pad, 0xFFC048FF, 0.35 + 0.35 * math.sin(now * 6)) end
  end
  local fl = PERF_MIDI.xyflash[c.id]
  if fl then
    local k = 1 - (now - fl.t) / 0.6
    if k <= 0 then PERF_MIDI.xyflash[c.id] = nil
    else
      local r = rects[fl.axis] or rects.pad
      glow(r, 0x38D8A0FF, k)
    end
  end
end

function perf_midi_clear(c)
  local pm = c.params
  pm.mk, pm.mn, pm.mc, pm.mm, pm.mpu = nil, nil, nil, nil, nil
  PERF_MIDI.rt[c.id] = nil
end

-- what a message moves: get() the position 0..1, set(n) puts it there. The linked FX parameter, or an XY pad's property.
local function target(c)
  local pm = c.params
  if c.type == 'xy' then                                         -- one axis of an XY pad: the handle across or up
    local pad = c.c
    if (pad.params.pad or 'basic') == 'basic' then
      local A = perf_xy_axis(pad, c.axis)
      if A.live then
        return function() return clamp(A.cpos, 0, 1) end, function(n) perf_xy_apply(A, clamp(n, 0, 1)) end
      end
      return nil
    end
    -- a Pairs or Corners pad: the handle moves all its parameters (the pad gives how, drawn or not)
    local fn = PERF_MM[pad.id .. ':xyfn']
    if not fn or fn.f ~= FRAME then
      perf_xy(pad, nil, 0, 0, 200, 200, 0xFFFFFFFF, 'tick', 0, false)
      fn = PERF_MM[pad.id .. ':xyfn']
    end
    if not fn then return nil end
    local ax = c.axis
    -- the handle's place is remembered here: the other axis keeps the place the controller gave it (the parameters can not always
    -- give it back exactly), until the handle is moved from somewhere else
    local function curfn() return PERF_MM[pad.id .. ':xyfn'] end
    local function mem()
      local dx, dy = curfn().derived()
      local m = PERF_MIDI.xyh[pad.id]
      if not m or math.abs(dx - m.dx) > 0.02 or math.abs(dy - m.dy) > 0.02 then
        m = { ux = dx, uy = dy, dx = dx, dy = dy }
        PERF_MIDI.xyh[pad.id] = m
      end
      return m
    end
    return function() local m = mem(); return ax == 'x' and m.ux or m.uy end,
           function(n)
             local m = mem()
             if ax == 'x' then m.ux = clamp(n, 0, 1) else m.uy = clamp(n, 0, 1) end
             curfn().apply(m.ux, m.uy)
             perf_xy(pad, nil, 0, 0, 200, 200, 0xFFFFFFFF, 'tick', 0, false)          -- (read the pad again: where the parameters really are now)
             m.dx, m.dy = curfn().derived()
           end
  end
  if pm.psrc or pm.macro then
    local pr = pm.macro and perf_macro_ctl(c) or perf_prop(c)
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
  local units = {}
  for _, c0 in ipairs(PERF_CTLS) do for _, u in ipairs(perf_midi_units(c0)) do units[#units + 1] = u end end
  for _, c in ipairs(units) do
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
          if v then set(v); rt.last = v; rt.eng = true; PERF_MIDI.fbs['c:' .. c.id] = math.floor(v * 127 + 0.5) end      -- (what comes in is not sent back)
        else
          local d = rel_step(a.mode, msg.val)
          if d ~= 0 then set(clamp(get() + d / 100, 0, 1)) end
        end
      end
    end
  end
end

-- Quick access rows: a row (a parameter picked in a rack) takes a message too, kept in the row itself (params.lua: mk, mn, mc, mmd, mpu).
function perf_midi_of_row(r)
  if not r.mk then return nil end
  return { kind = r.mk, num = r.mn or 0, ch = r.mc or -1, mode = r.mmd or 'abs', pu = r.mpu == true }
end

local function row_key(tr, r) return reaper.GetTrackGUID(tr) .. ':' .. r.guid .. ':' .. r.idx end
PERF_MIDI.rowkey = row_key

-- a click on a row in MIDI learn: it is selected (Cmd / Shift: added to or taken out of the selection)
function perf_midi_pick_row(tr, r, add)
  local k = row_key(tr, r)
  if not add then PERF_MIDI.rows = {} end
  if add and PERF_MIDI.rows[k] then PERF_MIDI.rows[k] = nil
  else PERF_MIDI.rows[k] = { tr = tr, guid = r.guid, idx = r.idx } end
  PERF_MIDI.listen = next(PERF_MIDI.rows) ~= nil
end

-- the assigned rows of every rack (looked up again every 0.4 s)
local function assigned_rows()
  local now = reaper.time_precise()
  local c = PERF_MIDI.rowcache
  if c and now - c.t < 0.4 then return c.list end
  local list = {}
  for _, tr in ipairs(racks or {}) do
    if valid(tr) then
      for _, r in ipairs(params_read(tr)) do if r.mk then list[#list + 1] = { tr = tr, r = r } end end
    end
  end
  PERF_MIDI.rowcache = { t = now, list = list }
  return list
end

-- what a message moves for a row: get() the position 0..1 of the control, set(n) puts it there (through the row's limits, curve and
-- direction, like the mouse does); the control's memo keeps where the controller is, so the handle shows it
local function row_target(tr, r)
  local fxi = fx_guid_map(tr)[r.guid]
  if not fxi then return nil end
  local mm = param_row_memo(tr, r, fxi)
  if mm.missing then return nil end
  local kind = param_kind(tr, fxi, r)
  local ek = kind.kind
  if ek == 'knob' or ek == 'band' or ek == 'qband' or ek == 'pan' then
    local M = param_map(r, ek, param_curve_of(r, ek))
    local norm = reaper.TrackFX_GetParamNormalized(tr, fxi, r.idx)
    local ta, tb = param_map_flip(M, M.A), param_map_flip(M, M.B)
    if ta > tb then ta, tb = tb, ta end
    mm.M = M
    mm.jump_fn = mm.jump_fn or function(cc, prev)
      local m = mm.M
      local dir = (cc >= prev) and 1 or -1
      if m.inv then dir = -dir end
      local x = param_map_skip(m, param_map_flip(m, cc), dir)
      return x and param_map_flip(m, x) or prev
    end
    local A = { M = M, mm = mm, tr = tr, fxi = fxi, pm = { idx = r.idx }, norm = norm, ta = ta, tb = tb }
    A.cpos = param_ctl_pos(M, norm, mm, nil)
    return function() return clamp(A.cpos, 0, 1) end,
           function(n) n = clamp(n, 0, 1); perf_xy_apply(A, n); mm.cpos = n; mm.hand_raw = true end, kind
  end
  return function() return reaper.TrackFX_GetParamNormalized(tr, fxi, r.idx) end,
         function(n) reaper.TrackFX_SetParamNormalized(tr, fxi, r.idx, kind.steps and kind.steps > 1 and param_on_step(n, kind.steps) or n) end, kind
end

local function drive_rows(msg)
  for _, e in ipairs(assigned_rows()) do
    local a = perf_midi_of_row(e.r)
    if a and a.kind == msg.kind and a.num == msg.num and (a.ch < 0 or a.ch == msg.ch) then
      local get, set, kind = row_target(e.tr, e.r)
      if get then
        local key = 'r:' .. row_key(e.tr, e.r)
        if kind.kind == 'toggle' then                                 -- an on / off parameter: like a button
          local pressed = msg.val >= 64 and not msg.off
          if msg.kind == 'cc' then set(pressed and 1 or 0)
          elseif pressed then set(get() > 0.5 and 0 or 1) end
        elseif a.mode == 'abs' then
          local v = (msg.off and 0 or msg.val) / 127
          local rt = PERF_MIDI.rt[key]
          if not rt then rt = {}; PERF_MIDI.rt[key] = rt end
          local cur = get()
          if rt.last and math.abs(cur - rt.last) > 0.03 then rt.eng = false end
          if a.pu and not rt.eng then
            if math.abs(v - cur) <= 0.02 or (rt.prev and (rt.prev - cur) * (v - cur) <= 0) then rt.eng = true else rt.prev = v end
            if not rt.eng then v = nil end
          end
          if v then set(v); rt.last = v; rt.eng = true; PERF_MIDI.fbs['r:' .. row_key(e.tr, e.r)] = math.floor(v * 127 + 0.5) end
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
  for _, c in ipairs(perf_selection()) do if perf_midi_can(c) then out[#out + 1] = c end end
  return out
end

local function handle(msg)
  if S.midi_learn and PERF_MIDI.listen and not msg.off then
    local sel = S.view == 'perf' and learners() or {}
    local nrows = 0
    if S.view == 'quick' then for _ in pairs(PERF_MIDI.rows) do nrows = nrows + 1 end end
    if #sel > 0 or nrows > 0 then
      local waiting = false                                              -- (an XY pad with an axis still to learn keeps listening)
      for _, c in ipairs(sel) do
        if c.type == 'xy' then waiting = assign_xy(c, msg) or waiting else perf_midi_assign(c, msg) end
      end
      for _, e in pairs(nrows > 0 and PERF_MIDI.rows or {}) do
        if valid(e.tr) then params_update(e.tr, e.guid, e.idx, { mk = msg.kind, mn = msg.num, mc = msg.ch }) end
        PERF_MIDI.rt['r:' .. e.guid .. ':' .. e.idx] = nil
        if valid(e.tr) then PERF_MIDI.flash['r:' .. PERF_MIDI.rowkey(e.tr, { guid = e.guid, idx = e.idx })] = reaper.time_precise() end
      end
      PERF_MIDI.rowcache = nil
      PERF_MIDI.listen = waiting                                         -- (done: the next message does not assign again)
      if not waiting and PERF_MIDI.one_shot then                         -- learning started by a Listen button: it is over as soon as the message is learned
        S.midi_learn, PERF_MIDI.one_shot, PERF_MIDI.rows = false, nil, {}
      end
      if #sel > 0 then perf_save('MIDI assignment') end
      return
    end
  end
  -- the two views do not overlap: the Performance view answers to its controls only, the Quick access view to its rows only
  if S.view == 'perf' then drive(msg) elseif S.view == 'quick' then drive_rows(msg) end
end

-- Reads the new MIDI messages and handles them. Called every frame.
function perf_midi_poll()
  if not S.midi_learn then PERF_MIDI.one_shot = nil end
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
function draw_din_icon(dl, x, y, s, on, hov, ink)
  ink = ink or perf_ink()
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
function draw_midi_leds(dl, x, y, w, h)          -- (in the status bar, left of the CPU gauge)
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
    if perf_midi_can(c) and perf_visible(c, g) then
      local x1, y1, x2, y2 = perf_bounds(c, g)
      x1, y1, x2, y2 = x1 + 1, y1 + 1, x2 - 1, y2 - 1
      local fk = perf_midi_flash_k(c.id)
      if fk then ig.DrawList_AddRectFilled(dl, x1, y1, x2, y2, 0x38D8A000 | math.floor(0xB0 * fk), 6) end
      local on, a = PERF_SELSET[c.id], nil
      for _, u in ipairs(perf_midi_units(c)) do if perf_midi_of(u) then a = true; break end end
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

-- the outline of a quick access row in MIDI learn (the same colors as the Performance panel's controls)
function perf_midi_row_outline(dl, x1, y1, x2, y2, tr, r)
  local sel = PERF_MIDI.rows[PERF_MIDI.rowkey(tr, r)]
  x1, y1, x2, y2 = x1 + 1, y1 + 1, x2 - 1, y2 - 1
  local fk = perf_midi_flash_k('r:' .. PERF_MIDI.rowkey(tr, r))
  if fk then ig.DrawList_AddRectFilled(dl, x1, y1, x2, y2, 0x38D8A000 | math.floor(0xB0 * fk), 6) end
  if sel then
    local k = PERF_MIDI.listen and (0.5 + 0.5 * math.sin(reaper.time_precise() * 5)) or 1
    for i = 3, 1, -1 do
      ig.DrawList_AddRect(dl, x1 - i * 2, y1 - i * 2, x2 + i * 2, y2 + i * 2, 0xFFC04000 | math.floor((0x50 - i * 0x14) * (0.4 + 0.6 * k)), 8, 0, 2)
    end
    ig.DrawList_AddRect(dl, x1, y1, x2, y2, 0xFFC048FF, 6, 0, 2)
  elseif r.mk then ig.DrawList_AddRect(dl, x1, y1, x2, y2, 0x38D8A0FF, 6, 0, 2)
  else ig.DrawList_AddRect(dl, x1, y1, x2, y2, 0xA8B0C0B0, 6, 0, 1) end
end

-- the small MIDI badge on a corner of an assigned row or control (out of MIDI learn): a DIN connector with no frame. Returns true
-- when the pointer is on it. (x, y): its top left corner, s: its size.
function perf_midi_badge(dl, x, y, s, text, id)
  local hov, clicked
  if id then                                                   -- a button of its own (a row): it takes the click
    ig.SetCursorScreenPos(ctx, x, y)
    ig.InvisibleButton(ctx, id, s, s)
    hov, clicked = ig.IsItemHovered(ctx), ig.IsItemClicked(ctx, 0)
  else
    hov = mouse_in(x, y, x + s, y + s) and ig.IsWindowHovered(ctx, ig.HoveredFlags_ChildWindows())
  end
  -- a solid green badge with a dark DIN connector on it: it can not be missed on any background
  ig.DrawList_AddRectFilled(dl, x - 1, y - 1, x + s + 1, y + s + 1, 0x101010C0, 4)
  ig.DrawList_AddRectFilled(dl, x, y, x + s, y + s, hov and 0xFFFFFFFF or 0x38D8A0FF, 3)
  local col = 0x102018FF
  local cx, cy, r = x + s / 2, y + s / 2 + s * 0.06, s * 0.30
  ig.DrawList_AddCircle(dl, cx, cy, r, col, 0, 1.2)
  for i = 0, 4 do
    local a = math.pi * (1 + i / 4)
    ig.DrawList_AddCircleFilled(dl, cx + math.cos(a) * r * 0.6, cy + math.sin(a) * r * 0.6, math.max(0.9, s * 0.055), col, 0)
  end
  if hov and text then ig.SetTooltip(ctx, text .. '\nClick: show it in the MIDI assignments window') end
  return hov, clicked
end

-- the MIDI assignments window opens with an assignment in sight (key: 'c:<control id>' or 'r:<rack>:<fx>:<index>')
function perf_midi_show(key)
  local L = PERF_MIDI_LIST
  L.find, L.page, L.typ, L.kind, L.ch, L.show = '', '', '', '', '', 'assigned'
  L.focus = key
  L.sel, L.anchor = { [key] = true }, key
  S.midi_list = true
  raise_window('perf_midi_list')
end

-- The MIDI fields of an assignment, in an Inspector: the message as text, Listen and Clear, then the kind, number, channel, mode and
-- pick up. a: the assignment (nil: none); put(changes) writes changes (a field set to false is cleared); clear(); listen(); id: makes
-- the widgets' names unique; is_button: no mode and pick up.
function perf_midi_fields(a, put, clear, listen, is_button, id)
  ig.AlignTextToFramePadding(ctx)
  if a then ig.TextColored(ctx, 0x38D8A0FF, perf_midi_text(a)) else ig.TextDisabled(ctx, 'No MIDI assigned') end
  if ig.Button(ctx, (S.midi_learn and PERF_MIDI.listen) and 'Listening...##ml' .. id or 'Listen for a message##ml' .. id) then listen() end
  if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Turns MIDI learn on and waits: the next CC or note you send is assigned here.') end
  if a then
    ig.SameLine(ctx)
    if ig.Button(ctx, 'Clear##mc' .. id) then clear(); a = nil end
  end
  if not a then return end
  local COL = 70
  field_caption('Message', COL)
  local k = perf_meter_combo('midik' .. id, PERF_MIDI_KINDS, a.kind)
  if k then put({ mk = k }) end
  field_caption('Number', COL)
  ig.SetNextItemWidth(ctx, 80)
  local rv, n = ig.InputInt(ctx, '##midin' .. id, a.num, 1, 10)
  PERF_MIDI.pend = PERF_MIDI.pend or {}
  if rv then PERF_MIDI.pend[id] = clamp(n, 0, 127) end
  if ig.IsItemDeactivatedAfterEdit(ctx) and PERF_MIDI.pend[id] then put({ mn = PERF_MIDI.pend[id] }); PERF_MIDI.pend[id] = nil end
  field_caption('Channel', COL)
  ig.SetNextItemWidth(ctx, field_right())
  local chs = { { '-1', 'Any channel' } }
  for i = 1, 16 do chs[#chs + 1] = { tostring(i - 1), 'Channel ' .. i } end
  local kc = perf_meter_combo('midic' .. id, chs, tostring(a.ch))
  if kc then put({ mc = tonumber(kc) }) end
  if not is_button then
    field_caption('Mode', COL)
    local km = perf_meter_combo('midim' .. id, PERF_MIDI_MODES, a.mode)
    if km then put({ mm = km }) end
    local rp, vp = ig.Checkbox(ctx, 'Pick up (wait until the controller reaches the value)##mp' .. id, a.pu)
    if rp then put({ mpu = vp }) end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Off: the control jumps to where the controller is. On: it stays where it is until the controller crosses its value, so a fader that is far away does not make it jump.') end
  else
    ig.PushTextWrapPos(ctx, 0)
    ig.TextDisabled(ctx, 'A toggle button switches at each note on (or CC of 64 and up); a momentary one is on while it is held.')
    ig.PopTextWrapPos(ctx)
  end
end

-- the Inspector's MIDI section of a Performance control (one selected)
function perf_midi_options(c)
  local pm = c.params
  ig.Spacing(ctx)
  ig.Separator(ctx)
  ig.Text(ctx, 'MIDI')
  perf_midi_fields(perf_midi_of(c),
    function(ch) for k, v in pairs(ch) do pm[k] = (v ~= false) and v or nil end; PERF_MIDI.rt[c.id] = nil; perf_save('MIDI assignment') end,
    function() perf_midi_clear(c); perf_save('Clear a MIDI assignment') end,
    function()
      PERF_MIDI.one_shot = not S.midi_learn; S.midi_learn, PERF_MIDI.listen = true, true
      PERF_SEL, PERF_MULTI = c.id, { [c.id] = true }
      PERF_MIDI.selkey = c.id .. ','
    end, c.type == 'button', 'c' .. c.id)
end

-- the MIDI section of a quick access row, in the parameter Inspector
function perf_midi_row_options(tr, r)
  perf_midi_fields(perf_midi_of_row(r),
    function(ch)
      local c2 = {}
      for k, v in pairs(ch) do c2[k == 'mm' and 'mmd' or k] = v end
      params_update(tr, r.guid, r.idx, c2)
      PERF_MIDI.rowcache = nil
    end,
    function() params_update(tr, r.guid, r.idx, { mk = false, mn = false, mc = false, mmd = false, mpu = false }); PERF_MIDI.rowcache = nil end,
    function()
      PERF_MIDI.one_shot = not S.midi_learn
      S.midi_learn = true
      PERF_MIDI.rows = { [PERF_MIDI.rowkey(tr, r)] = { tr = tr, guid = r.guid, idx = r.idx } }
      PERF_MIDI.listen = true
    end, false, 'r' .. r.guid .. r.idx)
end

-- the connections icon: three nodes joined together (the button that opens the list of every assignment)
function draw_midi_conn_icon(dl, x, y, s, on, hov, ink)
  ink = ink or perf_ink()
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

PERF_MIDI_LIST = { find = '', page = '', typ = '', kind = '', ch = '', show = 'assigned', sort = 'page', desc = false, sel = {} }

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
    CONFIRM_HOST = 'midilist'                                   -- a question asked here opens here
    local L = PERF_MIDI_LIST
    perf_midi_feedback_ui()
    ig.Spacing(ctx)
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

    -- every control and every quick access row that takes a message, as one list of items; each knows how to read and change its own
    -- assignment (a control keeps it in its settings, a row in the rack's saved rows)
    local items = {}
    local pidx = {}
    for i, pg in ipairs(PERF_PAGES) do pidx[pg.id] = { i, pg.name } end
    for _, c0 in ipairs(S.view == 'perf' and PERF_CTLS or {}) do          -- (only the view being used: the two do not overlap)
      for _, c in ipairs(perf_midi_units(c0)) do                          -- (a control, or each axis of an XY pad)
        local pm = c.params
        local pad = c0.params
        local base = (pad.caption and pad.caption ~= '' and pad.caption) or pm.pname or (PERF_MIDI_TYPE_NAMES[c0.type] .. ' ' .. c0.id)
        local name = c0.type == 'xy' and (((pad.caption and pad.caption ~= '') and pad.caption or ('XY pad ' .. c0.id)) .. '  -  ' .. c.axname) or base
        items[#items + 1] = { key = 'c:' .. c.id, a = perf_midi_of(c), name = name, id = c.id, pg = pidx[c0.page] or { 99, '?' }, typ = c0.type,
          typname = PERF_MIDI_TYPE_NAMES[c0.type], order = (pidx[c0.page] and pidx[c0.page][1] or 99) * 1e6 + c0.row * 1000 + c0.col, page_id = c0.page,
          put = function(ch)
            for k, v in pairs(ch) do pm[k] = (v ~= false) and v or nil end
            PERF_MIDI.rt[c.id] = nil
            perf_save('MIDI assignment')
          end,
          go = function() PERF_PAGE_ID, PERF_SEL, PERF_MULTI = c0.page, c0.id, { [c0.id] = true }; S.view = S.view == 'rack' and 'perf' or S.view end,
          selected = PERF_SELSET[c0.id] == true }
      end
    end
    for ti, tr in ipairs(S.view == 'quick' and racks or {}) do
      if valid(tr) then
        local trn = raw_name(tr)
        local gm = fx_guid_map(tr)
        for ri, r in ipairs(params_read(tr)) do
          local fxi = gm[r.guid]
          local fxname = ''
          if fxi then fxname = clean_fx_name((select(2, reaper.TrackFX_GetFXName(tr, fxi, '')))) end
          local key = PERF_MIDI.rowkey(tr, r)
          local pname = param_label(r)
          items[#items + 1] = { key = 'r:' .. key, a = perf_midi_of_row(r), name = trn .. '  >  ' .. fxname .. '  >  ' .. pname, id = pname, pg = { 0, 'Quick access' }, typ = 'row',
            typname = 'Row', order = ti * 1000 + ri, page_id = '',
            put = function(ch)
              local c2 = {}
              for k, v in pairs(ch) do c2[k == 'mm' and 'mmd' or k] = v end
              params_update(tr, r.guid, r.idx, c2)
              PERF_MIDI.rt['r:' .. key] = nil
              PERF_MIDI.rowcache = nil
            end,
            go = function() end, selected = PERF_MIDI.rows[key] ~= nil }
        end
      end
    end
    local rows, total = {}, #items
    local low = L.find:lower()
    for _, it in ipairs(items) do
      local a = it.a
      local ok = (L.page == '' or it.page_id == L.page) and (L.typ == '' or it.typ == L.typ)
        and (L.show == 'all' or (L.show == 'assigned') == (a ~= nil))
        and (L.kind == '' or (a and a.kind == L.kind))
        and (L.ch == '' or (a and tostring(a.ch) == L.ch))
      if ok and low ~= '' then
        local hay = (it.name .. ' ' .. it.id .. ' ' .. it.pg[2] .. ' ' .. it.typname .. ' ' .. perf_midi_text(a)):lower()
        for w in low:gmatch('%S+') do if not hay:find(w, 1, true) then ok = false; break end end
      end
      if ok then rows[#rows + 1] = it end
    end
    local function key(r)
      if L.sort == 'control' then return r.name:lower() end
      if L.sort == 'type' then return r.typ end
      if L.sort == 'message' then return r.a and ((r.a.kind == 'cc' and 0 or 1000) + r.a.num) or 99999 end
      return r.pg[1] * 1e7 + r.order
    end
    table.sort(rows, function(x, y)
      local kx, ky = key(x), key(y)
      if kx == ky then return x.key < y.key end
      if L.desc then return kx > ky end
      return kx < ky
    end)
    local nsel = 0
    for _ in pairs(L.sel) do nsel = nsel + 1 end
    if S.view == 'rack' then ig.TextColored(ctx, 0xFFB040FF, 'Switch to the Quick access or the Performance view: each one has its own assignments.')
    else ig.TextDisabled(ctx, (S.view == 'perf' and 'Performance view: the controls' or 'Quick access view: the parameter rows') .. ('  -  %d of %d that take a message'):format(#rows, total)) end

    -- the selection: click a row, Cmd / Shift + click for several (Shift: a stretch of rows); Delete removes the assignments of the selection
    local chosen = {}
    for _, it in ipairs(rows) do if L.sel[it.key] and it.a then chosen[#chosen + 1] = it end end
    ig.SameLine(ctx)
    if #chosen == 0 and ig.BeginDisabled then ig.BeginDisabled(ctx, true) end
    local ask = ig.SmallButton(ctx, ('Delete selected (%d)##mldel'):format(#chosen))
    if #chosen == 0 and ig.EndDisabled then ig.EndDisabled(ctx) end
    if #chosen > 0 and ig.IsWindowFocused(ctx, ig.FocusedFlags_RootAndChildWindows()) and not ig.IsAnyItemActive(ctx)
       and (ig.IsKeyPressed(ctx, ig.Key_Delete()) or ig.IsKeyPressed(ctx, ig.Key_Backspace())) then ask = true end
    if ask and #chosen > 0 then
      local list = chosen
      request_confirm(('Remove the MIDI assignment of %d selected %s?'):format(#list, #list == 1 and 'item' or 'items'),
        function() for _, it in ipairs(list) do it.put({ mk = false, mn = false, mc = false, mm = false, mpu = false }) end end, 'Remove')
    end

    local flags = ig.TableFlags_RowBg() | ig.TableFlags_BordersInnerV() | ig.TableFlags_ScrollY() | ig.TableFlags_Resizable()
    if ig.BeginTable(ctx, 'midi_tbl', 9, flags, 0, -1) then
      local fixed = ig.TableColumnFlags_WidthFixed()
      ig.TableSetupScrollFreeze(ctx, 0, 1)
      local cols = { { 'Control', 'control', ig.TableColumnFlags_WidthStretch(), 0 }, { 'Page', 'page', fixed, 90 }, { 'Type', 'type', fixed, 64 },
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
      local focused = false
      for ri, it in ipairs(rows) do
        local a = it.a
        ig.TableNextRow(ctx)
        ig.TableSetColumnIndex(ctx, 0)
        local isfocus = L.focus == it.key
        local on = L.sel[it.key] == true
        if on and ig.TableSetBgColor then ig.TableSetBgColor(ctx, ig.TableBgTarget_RowBg0(), 0x3A70C060) end
        if ig.Selectable(ctx, it.name .. (it.typ ~= 'row' and ('  (' .. it.id .. ')') or '') .. '##ml' .. it.key, on) then
          if has_mod('shift') and L.anchor then                                 -- a stretch of rows, from the one picked last
            local a1, b1
            for i2, r2 in ipairs(rows) do
              if r2.key == L.anchor then a1 = i2 end
              if r2.key == it.key then b1 = i2 end
            end
            if a1 and b1 then
              if a1 > b1 then a1, b1 = b1, a1 end
              if not has_mod('ctrl') then L.sel = {} end
              for i2 = a1, b1 do L.sel[rows[i2].key] = true end
            end
          elseif has_mod('ctrl') then
            if on then L.sel[it.key] = nil else L.sel[it.key] = true end
            L.anchor = it.key
          else
            L.sel, L.anchor = { [it.key] = true }, it.key
          end
        end
        if ig.IsItemHovered(ctx) and ig.IsMouseDoubleClicked(ctx, 0) then it.go() end             -- double-click: go to it
        if isfocus then ig.SetScrollHereY(ctx, 0.4); focused = true end
        if ig.IsItemHovered(ctx) and it.typ ~= 'row' then ig.SetTooltip(ctx, 'Click: select  \194\183  Cmd / Shift + click: several  \194\183  double-click: go to this control (its page)') end
        ig.TableSetColumnIndex(ctx, 1); ig.AlignTextToFramePadding(ctx); ig.Text(ctx, it.pg[2])
        ig.TableSetColumnIndex(ctx, 2); ig.Text(ctx, it.typname)
        ig.TableSetColumnIndex(ctx, 3)
        local kinds2 = { { 'none', '-' }, { 'cc', 'CC' }, { 'note', 'Note' } }
        local kp = list_combo('k' .. it.key, -1, label_of(kinds2, a and a.kind or 'none'), kinds2, a and a.kind or 'none')
        if kp == 'none' then it.put({ mk = false, mn = false, mc = false, mm = false, mpu = false })
        elseif kp then
          if a then it.put({ mk = kp }) else it.put({ mk = kp, mn = 0, mc = -1, mm = 'abs' }) end
        end
        if a then
          ig.TableSetColumnIndex(ctx, 4)
          ig.SetNextItemWidth(ctx, -1)
          local rn, n = ig.InputInt(ctx, '##n' .. it.key, a.num, 0, 0)
          L.pend = L.pend or {}
          if rn then L.pend[it.key] = clamp(n, 0, 127) end
          if ig.IsItemDeactivatedAfterEdit(ctx) and L.pend[it.key] then it.put({ mn = L.pend[it.key] }); L.pend[it.key] = nil end
          ig.TableSetColumnIndex(ctx, 5)
          local chs = { { '-1', 'Any' } }
          for i = 1, 16 do chs[#chs + 1] = { tostring(i - 1), 'Channel ' .. i } end
          local kc = list_combo('c' .. it.key, -1, a.ch >= 0 and ('Channel ' .. (a.ch + 1)) or 'Any', chs, tostring(a.ch))
          if kc then it.put({ mc = tonumber(kc) }) end
          ig.TableSetColumnIndex(ctx, 6)
          if it.typ ~= 'button' then
            local km = list_combo('m' .. it.key, -1, label_of(PERF_MIDI_MODES, a.mode), PERF_MIDI_MODES, a.mode)
            if km then it.put({ mm = km }) end
            ig.TableSetColumnIndex(ctx, 7)
            local aw = ig.GetContentRegionAvail(ctx)
            ig.SetCursorPosX(ctx, ig.GetCursorPosX(ctx) + math.max(0, (aw - ig.GetFrameHeight(ctx)) / 2))      -- (centered)
            local rp, vp = ig.Checkbox(ctx, '##p' .. it.key, a.pu)
            if rp then it.put({ mpu = vp }) end
          end
          ig.TableSetColumnIndex(ctx, 8)
          if ig.SmallButton(ctx, 'x##d' .. it.key) then del = it end
          if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Remove this assignment') end
        end
      end
      if focused or (L.focus and not focused) then L.focus = nil end
      if del then del.put({ mk = false, mn = false, mc = false, mm = false, mpu = false }) end
      ig.EndTable(ctx)
    end
    draw_confirm('midilist')
    CONFIRM_HOST = nil
    ig.End(ctx)
  end
  if confirm and confirm.host == 'midilist' and not (vis and open) then confirm = nil end
  if not open then S.midi_list = false end
end

-- the two MIDI buttons in FOH-Mate's top bar, right of the view switch (Edit mode; the quick access and Performance views): the DIN
-- button turns MIDI learn on, the other opens the list of every assignment. (x, y): their place, s: their size, gap between them.
function draw_midi_buttons(dl, x, y, s, gap)
  local ink = ig.GetStyleColor(ctx, ig.Col_Text())
  ig.SetCursorScreenPos(ctx, x, y)
  ig.InvisibleButton(ctx, 'tb_din', s, s)
  draw_din_icon(dl, x, y, s, S.midi_learn == true, ig.IsItemHovered(ctx), ink)
  if ig.IsItemClicked(ctx, 0) then
    S.midi_learn = not S.midi_learn
    PERF_MIDI.listen = false
    PERF_MIDI.selkey = ''
    if not S.midi_learn then perf_midi_forget() end                         -- (leaving MIDI learn: the selection is forgotten)
  end
  if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, S.midi_learn and 'MIDI learn is on: click a control or a parameter, then send a CC or a note. Click again to leave.' or 'MIDI learn: assign CCs and notes to controls and parameters') end
  hint_hovered(S.midi_learn and 'MIDI learn is on: click a control or a parameter, then move your controller' or 'MIDI learn')
  local lx = x + s + gap
  ig.SetCursorScreenPos(ctx, lx, y)
  ig.InvisibleButton(ctx, 'tb_midilist', s, s)
  draw_midi_conn_icon(dl, lx, y, s, S.midi_list == true, ig.IsItemHovered(ctx), ink)
  if ig.IsItemClicked(ctx, 0) then
    S.midi_list = not S.midi_list
    if S.midi_list then raise_window('perf_midi_list') end
  end
  if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'The list of every MIDI assignment') end
end

-- what is selected for MIDI learn is forgotten (the Performance panel's controls; the quick access rows)
function perf_midi_forget()
  PERF_SEL, PERF_MULTI = nil, {}
  PERF_MIDI.rows = {}
  PERF_MIDI.listen = false
end

-- Design mode: a control with an assignment has a small MIDI badge on its top right corner (click: the assignment in the list window)
local function badge_rect(c, g)
  local x1, y1, x2 = perf_bounds(c, g)
  local s = 12
  return x2 - s - 3, y1 + 3, s
end

-- the unit of a control that has an assignment (its first), or nil
local function first_assigned(c)
  for _, u in ipairs(perf_midi_units(c)) do if perf_midi_of(u) then return u end end
end

-- the badges of a control: one badge for a control, one for each assigned axis of an XY pad (side by side from the top right corner,
-- each with its axis' letter). Returns a list of { x, y, s, u (the unit), label }.
local function badges_of(c, g)
  local x1, y1, x2 = perf_bounds(c, g)
  local s = 14
  local out = {}
  local units = perf_midi_units(c)
  local right = x2 - 3
  for i = #units, 1, -1 do                                         -- (right to left, so the first axis is the leftmost)
    local u = units[i]
    local pos = u.type == 'xy' and PERF_MIDI.xyb[u.id]
    if pos and pos.f >= FRAME - 1 and perf_midi_of(u) then
      table.insert(out, { x = pos.x, y = pos.y, s = s, u = u })                    -- (an XY pad's badge: next to its axis' name)
    elseif perf_midi_of(u) then
      local lab = u.type == 'xy' and (u.axis:upper()) or nil
      local w = s + (lab and (#lab * 6 + 2) or 0)
      right = right - w
      table.insert(out, 1, { x = right, y = y1 + 3, s = s, u = u, label = lab })
      right = right - 2
    end
  end
  return out
end

function perf_midi_badges(dl, g)
  for _, c in ipairs(PERF_CTLS) do
    if perf_visible(c, g) then
      for _, b in ipairs(badges_of(c, g)) do
        local txt = perf_midi_text(perf_midi_of(b.u))
        if b.label then txt = (XY_AXIS_NAMES[b.u.axis] or b.label) .. ': ' .. txt end
        perf_midi_badge(dl, b.x, b.y, b.s, txt)
        if b.label then ig.DrawList_AddText(dl, b.x + b.s + 2, b.y + 1, 0xFFFFFFC0, b.label) end
      end
    end
  end
end

-- the unit whose badge is under (mx, my), if any
function perf_midi_badge_at(g, mx, my)
  for i = #PERF_CTLS, 1, -1 do
    local c = PERF_CTLS[i]
    if perf_visible(c, g) then
      for _, b in ipairs(badges_of(c, g)) do
        if mx >= b.x and mx <= b.x + b.s and my >= b.y and my <= b.y + b.s then return b.u.id end
      end
    end
  end
end

---------------------------------------------------------------- feedback to the controller

-- The values of the assigned controls (Performance view) or rows (Quick access view) are sent back to the controller as the same CC or
-- note, so LED rings and motorised faders follow what is moved on the screen, by the mouse, by the FX or by automation. Only what
-- changed is sent, at most 30 times a second; what came in from the controller is not sent back. The orange LED blinks.
function perf_midi_feedback()
  local out = PERF_MIDI.out
  if not PERF_MIDI.fb or not out or not reaper.StuffMIDIMessage then return end
  local now = reaper.time_precise()
  if now - (PERF_MIDI.fbt or 0) < 0.033 then return end
  PERF_MIDI.fbt = now
  if PERF_MIDI.fbview ~= S.view then PERF_MIDI.fbview = S.view; PERF_MIDI.fbs = {} end        -- (another view: its values are sent afresh)
  local sent = PERF_MIDI.fbs
  local function emit(a, key, v)                                         -- v: 0..1
    local n = math.floor(clamp(v, 0, 1) * 127 + 0.5)
    if sent[key] == n then return end
    sent[key] = n
    local ch = a.ch >= 0 and a.ch or 0
    if a.kind == 'cc' then reaper.StuffMIDIMessage(16 + out, 0xB0 | ch, a.num, n)
    else reaper.StuffMIDIMessage(16 + out, (n > 0 and 0x90 or 0x80) | ch, a.num, n) end
    PERF_MIDI.out_t = now
  end
  if S.view == 'perf' then
    local units = {}
    for _, c0 in ipairs(PERF_CTLS) do for _, u in ipairs(perf_midi_units(c0)) do units[#units + 1] = u end end
    for _, c in ipairs(units) do
      local a = perf_midi_of(c)
      if a then
        local get = target(c)
        if get then
          local v = get()
          if c.type == 'button' then
            local lo, hi = c.params.off_val or 0, c.params.on_val or 1
            v = (math.abs(v - hi) < math.abs(v - lo)) and 1 or 0
          end
          emit(a, 'c:' .. c.id, v)
        end
      end
    end
  elseif S.view == 'quick' then
    for _, e in ipairs(assigned_rows()) do
      local a = perf_midi_of_row(e.r)
      local get, _, kind = row_target(e.tr, e.r)
      if a and get then
        local v = get()
        if kind.kind == 'toggle' then v = v > 0.5 and 1 or 0 end
        emit(a, 'r:' .. row_key(e.tr, e.r), v)
      end
    end
  end
end

-- the feedback choice in the MIDI assignments window: on / off, and the output (REAPER's MIDI outputs)
function perf_midi_feedback_ui()
  local rv, v = ig.Checkbox(ctx, 'Feedback to the controller (LED rings, motorised faders)##mlfb', PERF_MIDI.fb == true)
  if rv then
    PERF_MIDI.fb = v
    PERF_MIDI.fbs = {}
    reaper.SetExtState(EXT_SECTION, 'midi_fb', v and '1' or '0', true)
  end
  if ig.IsItemHovered(ctx) then
    ig.SetTooltip(ctx, 'Sends the value of every assigned control back as the same CC or note, so the controller shows what is on the screen.\nLeave it off for a controller without LED rings or motors: it would only receive what it just sent.')
  end
  ig.SameLine(ctx)
  local outs = { { '', 'No output' } }
  for i = 0, (reaper.GetNumMIDIOutputs and reaper.GetNumMIDIOutputs() or 0) - 1 do
    local ok, name = reaper.GetMIDIOutputName(i, '')
    if ok and name and name ~= '' then outs[#outs + 1] = { tostring(i), name } end
  end
  local cur = PERF_MIDI.out and tostring(PERF_MIDI.out) or ''
  local label = label_of(outs, cur)
  if cur ~= '' and label == 'No output' then label = 'Output ' .. cur .. ' (not connected)' end
  local k = list_combo('mlout', 240, label, outs, cur)
  if k then
    PERF_MIDI.out = tonumber(k)
    PERF_MIDI.fbs = {}
    reaper.SetExtState(EXT_SECTION, 'midi_out', k, true)
  end
  if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'The MIDI output the values are sent to. It must be enabled in REAPER, Preferences > MIDI Devices (the outputs list).') end
end

-- the MIDI section of one axis of an XY pad, in the pad's Inspector (the axis' own section)
function perf_midi_axis_options(c, a)
  local units = perf_midi_units(c)
  local u, idx
  for i, x in ipairs(units) do if x.axis == a then u, idx = x, i end end
  if not u then return end
  local pm = u.params
  if section_header('MIDI', false, true, 2) then
    perf_midi_fields(perf_midi_of(u),
      function(ch) for k, v in pairs(ch) do pm[k] = (v ~= false) and v or nil end; PERF_MIDI.rt[u.id] = nil; perf_save('MIDI assignment') end,
      function() perf_midi_clear(u); perf_save('Clear a MIDI assignment') end,
      function()
        PERF_MIDI.one_shot = not S.midi_learn; S.midi_learn, PERF_MIDI.listen = true, true
        PERF_SEL, PERF_MULTI = c.id, { [c.id] = true }
        PERF_MIDI.selkey = c.id .. ','
        PERF_MIDI.xy[c.id] = { i = idx, only = true }                    -- (this axis only)
      end, false, 'x' .. u.id)
  end
end

-- the MIDI section of an XY pad, in its Inspector: two messages, across (X) and up (Y), whatever the kind of pad: the control
-- moves its parameters, not the controller
function perf_midi_pad_options(c)
  ig.TextDisabled(ctx, 'Two messages move the handle: across (X) and up (Y). The pad moves its parameters.')
  for _, u in ipairs(perf_midi_units(c)) do
    local pm = u.params
    ig.Spacing(ctx)
    ig.Text(ctx, u.axname)
    perf_midi_fields(perf_midi_of(u),
      function(ch) for k, v in pairs(ch) do pm[k] = (v ~= false) and v or nil end; PERF_MIDI.rt[u.id] = nil; perf_save('MIDI assignment') end,
      function() perf_midi_clear(u); perf_save('Clear a MIDI assignment') end,
      function()
        PERF_MIDI.one_shot = not S.midi_learn; S.midi_learn, PERF_MIDI.listen = true, true
        PERF_SEL, PERF_MULTI = c.id, { [c.id] = true }
        PERF_MIDI.selkey = c.id .. ','
        PERF_MIDI.xy[c.id] = { i = u.axis == 'x' and 1 or 2, only = true, used = {} }       -- (this one only)
      end, false, 'x' .. u.id)
  end
end
