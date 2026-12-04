-- FOHMate/perf_xy.lua: the XY pad of the Performance panel (the basic model) and its inspector options.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT

-- The basic XY pad: two axes, each linked to one parameter with its own limits, curve and default (the settings of a
-- control: perf_row). One handle moves in a square zone; a slim track beside each axis shows that parameter's limits,
-- marks and a pink dot for its value; the names run along the axes (the vertical one rotated). A parameter that is not
-- a continuous one (a list, an on / off, a stepped one) can not be on the pad.
-- The track and the pad share the axis' own 0..1 (as the slider has it: invert, limits and curve are in param_map).

-- the state of one axis this frame: A.live (the parameter is there), A.bad (but it is not continuous), and for a usable one
-- the maps (M), where the control is turned to (cpos) and the value shows (shown), the marks, default...
function perf_xy_axis(c, a)
  local ax = perf_axis(c, a)
  local pm = ax.params
  local A = { ax = ax, pm = pm, a = a }
  if pm.macro then                                               -- linked to a macro: the axis turns its position (0..1)
    local mc = perf_macro_find(pm.macro)
    if not mc then return A end
    local mm = PERF_MM[ax.id]
    if not mm then mm = {}; PERF_MM[ax.id] = mm end
    A.live, A.macro, A.m, A.ekind, A.mm, A.M = true, true, mc, 'knob', mm, { inv = false }
    A.norm = mc.pos or 0
    A.shown, A.cpos, A.ta, A.tb, A.dot, A.outside = A.norm, A.norm, 0, 1, false, false
    A.def, A.def_pos = pm.mdef, pm.mdef                          -- the default: 0 to 100 % of the macro; it can be centered on the pad too
    A.cen = pm.cen == true and pm.mdef ~= nil
    A.dpos = pm.mdef and clamp(pm.mdef, 0.001, 0.999) or 0.5
    A.vtxt = ('%d %%'):format(math.floor(A.norm * 100 + 0.5))
    return A
  end
  local tr = pm.tr and perf_track(pm.tr)
  local fxi = tr and fx_guid_map(tr)[pm.fx]
  local r = tr and fxi and perf_row(ax)
  local mr = r and param_row_memo(tr, r, fxi)
  if not (mr and not mr.missing) then return A end
  A.tr, A.fxi, A.r = tr, fxi, r
  local kind = param_kind(tr, fxi, r)
  local ek = kind.kind
  if not (ek == 'knob' or ek == 'band' or ek == 'qband' or ek == 'pan') then A.bad, A.kind = true, kind; return A end
  A.live, A.kind, A.ekind = true, kind, ek
  local mm = PERF_MM[ax.id]
  if not mm then mm = {}; PERF_MM[ax.id] = mm end
  A.mm = mm
  A.norm = reaper.TrackFX_GetParamNormalized(tr, fxi, pm.idx)
  local now = reaper.time_precise()
  -- (the text on the pad is refreshed 30 times a second at most while the value moves: easier to read; it always catches up)
  if (A.norm ~= mm.norm and now - (mm.t_txt or 0) >= 0.033) or not mm.vtxt or FRAME - (mm.f_txt or -99) >= 30 then
    local _, txt = reaper.TrackFX_GetFormattedParamValue(tr, fxi, pm.idx)
    mm.vtxt, mm.norm, mm.f_txt, mm.t_txt = param_vtext(txt, A.norm, pm.pname, tr, fxi), A.norm, FRAME, now
  end
  A.vtxt = mm.vtxt or ''
  local M = param_map(r, ek, param_curve_of(r, ek))
  A.M = M
  A.shown = param_map_flip(M, param_map_hand(M, A.norm))
  A.outside = param_map_out(M, A.norm)
  A.cpos = param_ctl_pos(M, A.norm, mm, nil)
  A.marks, A.def, A.range, A.joins = param_ctl_view(r, ek, kind.marks, M)
  A.def_pos = A.def
  if A.def and M.dot then A.def_pos = param_map_flip(M, param_map_pos(M, r.def, param_map_flip(M, A.cpos))) end
  local ta, tb = param_map_flip(M, M.A), param_map_flip(M, M.B)
  if ta > tb then ta, tb = tb, ta end
  A.ta, A.tb = ta, tb
  mm.M = M
  mm.jump_fn = mm.jump_fn or function(cc, prev)
    local m = mm.M
    local dir = (cc >= prev) and 1 or -1
    if m.inv then dir = -dir end
    local x = param_map_skip(m, param_map_flip(m, cc), dir)
    return x and param_map_flip(m, x) or prev
  end
  A.dot = M.dot or A.outside
  -- the default in the middle of the axis: the two halves are stretched (a warp), when asked for and there is a default
  A.cen = pm.cen == true and r.def ~= nil and A.def_pos ~= nil
  A.dpos = A.def_pos and clamp(A.def_pos, 0.001, 0.999) or 0.5
  -- centered default: with the parameter at its default, the handle is at the default's place (in the middle), whatever
  -- the curve and wherever it was turned to (the pink dot does not have to be there)
  if A.cen and math.abs(A.norm - r.def) < 1e-4 then A.cpos = A.def_pos end
  return A
end

-- control position (0..1 of the axis) <-> place on the pad / track (0..1); the identity unless the default is centered
function perf_xy_warp(A, c)
  if not A.cen then return c end
  local d = A.dpos
  if c <= d then return 0.5 * c / d end
  return 0.5 + 0.5 * (c - d) / (1 - d)
end
function perf_xy_unwarp(A, u)
  if not A.cen then return u end
  local d = A.dpos
  if u <= 0.5 then return d * (u / 0.5) end
  return d + (1 - d) * ((u - 0.5) / 0.5)
end

-- the control of the axis put at the place c (0..1): the parameter follows, through the axis' limits and curve
function perf_xy_apply(A, newc)
  if A.macro then                                                -- a macro: its position follows
    local c1 = clamp(newc, 0, 1)
    if c1 == A.cpos then return end
    A.m.pos = c1
    perf_macro_apply(A.m)
    PERF_MACRO_DIRTY = reaper.time_precise()
    A.cpos, A.norm, A.shown = c1, c1, c1
    return
  end
  local M, mm = A.M, A.mm
  local c1 = clamp(newc, A.ta, A.tb)
  if M.jumps then c1 = mm.jump_fn(c1, A.cpos) end
  if c1 == A.cpos then return end
  local newv = param_map_val(M, param_map_flip(M, c1), A.norm)
  reaper.TrackFX_SetParamNormalized(A.tr, A.fxi, A.pm.idx, newv)
  mm.cpos, mm.cu, mm.csig, mm.ct = c1, newv, M.sig, reaper.time_precise()
  A.cpos = c1
end

-- A track beside the pad: the axis' limits, marks and a pink dot for its value (no handle). Positions are warped when the
-- default is centered. vertical: the Y axis. (x, y, w, h): the track's strip, a whole pad long plus the ends.
function perf_xy_track(c, A, vertical, sl, cl, s, mirror, flip)
  local pm = c.params
  local function wp(v) return perf_xy_warp(A, v) end            -- (mirror: the second parameter of a pair: its minimum is at the other end)
  local o = { body = cl.body, col = cl.col, ptr = cl.ptr, s = s, static = true, slim = true, dot = true, show = nil, flip = (flip == nil) and vertical or flip, reverse = mirror,
              style = A.live and (A.ekind == 'pan' and 'pan' or ((A.ekind == 'band' or A.ekind == 'qband') and 'band' or 'line')) or 'line',
              narrow = A.live and A.ekind == 'qband' }
  local norm = 0
  if A.live then
    norm = wp(A.shown)
    o.pos = wp(A.cpos)
    if A.marks then o.marks = {}; for _, m in ipairs(A.marks) do o.marks[#o.marks + 1] = wp(m) end end
    if pm.marks and A.def then o.def = wp(A.def) end
    if A.range then
      o.range = { wp(A.range[1]), wp(A.range[2]), parts = {} }
      for _, p in ipairs(A.range.parts or {}) do o.range.parts[#o.range.parts + 1] = { wp(p[1]), wp(p[2]) } end
    end
    if A.joins then o.joins = {}; for _, m in ipairs(A.joins) do o.joins[#o.joins + 1] = wp(m) end end
  end
  draw_slider('xyt' .. c.id .. (vertical and 'y' or 'x') .. (mirror and '2' or ''), { x = sl.x, y = sl.y, w = sl.w, h = sl.h, vertical = vertical }, norm, o)
end

-- The physics of the handle (the Behaviour section), simplified: all the settings are 0..1 and become the numbers the movement
-- needs. mass: the weight of the handle; friction: how fast it slows on the surface; bounce: how much it keeps of its speed
-- when it hits an edge; k, zeta: the spring's stiffness and damping; stretch: how elastic the hold on the pointer is.
PERF_XY_PHYS_DEFAULT = { bw = 0.2, bfr = 0.35, bbo = 0.4, bk = 0.5, bd = 0.68, bst = 0 }
function perf_xy_phys(pm)
  local function v(k) local x = pm.rt and pm.rt[k]; if x == nil then x = pm[k] end; if x == nil then x = PERF_XY_PHYS_DEFAULT[k] end; return clamp(x, 0, 1) end
  return { mass = 0.3 + 3.7 * v('bw'), friction = 0.4 + 8 * v('bfr') ^ 1.5, bounce = (pm.behav == 'inertia') and v('bbo') or 0,
           k = 20 + 580 * v('bk') ^ 2, zeta = 0.05 + 1.2 * v('bd') ^ 3.4, stretch = v('bst') }
end

-- The handle's movement (Behaviour), called every frame by a pad with its state st: st.ux, st.uy is where the pointer has put the
-- handle (0..1 across and up), st.hx, st.hy where the handle really is. dragging: the pointer is down. rest_x, rest_y: where a
-- spring pulls it. apply(ux, uy) puts the parameters there. Basics: the handle is where the pointer is. Inertia: after
-- letting go the speed it had carries on, slowing down. Spring: held on the pointer by an elastic (stretch: 0 rigid), and
-- after letting go pulled back to the rest place. Both bounce off the edges.
function perf_xy_motion(st, pm, dragging, rest_x, rest_y, apply)
  local bh = pm.behav or 'basic'
  local now = reaper.time_precise()
  local dt = clamp(now - (st.mt or now), 0, 0.05)
  st.mt = now
  if not st.ux then return end
  st.hx, st.hy = st.hx or st.ux, st.hy or st.uy
  st.hvx, st.hvy = st.hvx or 0, st.hvy or 0
  local ph = perf_xy_phys(pm)
  local function edges()                                       -- (bounce off the edges, keeping a part of the speed)
    if st.hx < 0 then st.hx, st.hvx = 0, -st.hvx * ph.bounce elseif st.hx > 1 then st.hx, st.hvx = 1, -st.hvx * ph.bounce end
    if st.hy < 0 then st.hy, st.hvy = 0, -st.hvy * ph.bounce elseif st.hy > 1 then st.hy, st.hvy = 1, -st.hvy * ph.bounce end
  end
  if dragging then
    local ox, oy = st.hx, st.hy
    if bh == 'spring' and ph.stretch > 0.001 and dt > 0 then
      local kp = 25 + 1500 * (1 - ph.stretch) ^ 2                 -- the elastic to the pointer: stiff .. soft
      local cp = 2 * 0.8 * math.sqrt(kp * ph.mass)
      st.hvx = st.hvx + ((-kp * (st.hx - st.ux) - cp * st.hvx) / ph.mass) * dt
      st.hvy = st.hvy + ((-kp * (st.hy - st.uy) - cp * st.hvy) / ph.mass) * dt
      st.hx, st.hy = st.hx + st.hvx * dt, st.hy + st.hvy * dt
      edges()
    else
      st.hx, st.hy = st.ux, st.uy
      if dt > 0 then                                              -- (the speed the pointer gives it, smoothed)
        st.hvx = st.hvx * 0.65 + 0.35 * (st.hx - ox) / dt
        st.hvy = st.hvy * 0.65 + 0.35 * (st.hy - oy) / dt
      end
    end
    st.mov = true
    apply(st.hx, st.hy)
    return
  end
  if bh == 'basic' then st.hvx, st.hvy, st.mov = 0, 0, false; return end
  if not st.mov or dt <= 0 then return end
  if bh == 'inertia' then
    local f = math.exp(-ph.friction / ph.mass * dt)               -- (a heavier handle glides further)
    st.hvx, st.hvy = st.hvx * f, st.hvy * f
  else
    local cdamp = 2 * ph.zeta * math.sqrt(ph.k * ph.mass)
    st.hvx = st.hvx + ((-ph.k * (st.hx - rest_x) - cdamp * st.hvx) / ph.mass) * dt
    st.hvy = st.hvy + ((-ph.k * (st.hy - rest_y) - cdamp * st.hvy) / ph.mass) * dt
  end
  st.hx, st.hy = st.hx + st.hvx * dt, st.hy + st.hvy * dt
  edges()
  local slow = math.abs(st.hvx) + math.abs(st.hvy) < 0.03
  if bh == 'spring' and slow and math.abs(st.hx - rest_x) + math.abs(st.hy - rest_y) < 0.004 then
    st.hx, st.hy = rest_x, rest_y
    st.mov, st.hvx, st.hvy = false, 0, 0
  elseif bh == 'inertia' and slow then
    st.mov, st.hvx, st.hvy = false, 0, 0
  end
  st.ux, st.uy = st.hx, st.hy
  apply(st.hx, st.hy)
end

-- text on the pad that can be read on any background (a gradient included): the text in the panel's ink with a thin halo of
-- the opposite tone around it
function perf_xy_text(dl, x, y, text, ink)
  local lum = (((ink >> 24) & 255) * 0.3 + ((ink >> 16) & 255) * 0.59 + ((ink >> 8) & 255) * 0.11)
  local halo = lum > 128 and 0x000000D0 or 0xFFFFFFD0
  x, y = math.floor(x), math.floor(y)
  ig.DrawList_AddText(dl, x - 1, y, halo, text)
  ig.DrawList_AddText(dl, x + 1, y, halo, text)
  ig.DrawList_AddText(dl, x, y - 1, halo, text)
  ig.DrawList_AddText(dl, x, y + 1, halo, text)
  ig.DrawList_AddText(dl, x, y, (ink & 0xFFFFFF00) | 0xF2, text)
end

-- the XY pad, drawn in the area (x, y, w, h); the same call as the other controls of the panel
function perf_xy(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  if pm.pad == 'pairs' or pm.pad == 'corners' then return perf_xy_multi(c, dl, x, y, w, h, ink, design, sel_col, selected) end
  local X, Y = perf_xy_axis(c, 'x'), perf_xy_axis(c, 'y')
  local st = PERF_MM[c.id .. ':xy']
  if not st then st = {}; PERF_MM[c.id .. ':xy'] = st end
  if design == 'tick' then                                   -- (not on show: only the motion goes on, see perf_tick_hidden)
    if st.mov and (X.live or Y.live) then
      perf_xy_motion(st, pm, false, X.live and X.def_pos and perf_xy_warp(X, X.def_pos) or 0.5, Y.live and Y.def_pos and perf_xy_warp(Y, Y.def_pos) or 0.5,
                     function(ux, uy)
                       if X.live then perf_xy_apply(X, perf_xy_unwarp(X, ux)) end
                       if Y.live then perf_xy_apply(Y, perf_xy_unwarp(Y, uy)) end
                     end)
    end
    return
  end
  st.drawn = FRAME
  local grey = (ink & 0xFFFFFF00)
  local function colors(A, other)
    local base = pm.color and ((pm.color << 8) | 0xFF)
    if not base and A.macro then base = perf_macro_rgba(A.m) end                                                        -- (its own color first)
    if not base and A.live and A.tr then base = param_row_color(fx_color(A.tr, A.pm.fx, track_color(A.tr)), A.r) end
    if not base and other and other.macro then base = perf_macro_rgba(other.m) end
    if not base and other and other.live and other.tr then base = param_row_color(fx_color(other.tr, other.pm.fx, track_color(other.tr)), other.r) end
    base = base or 0x808080FF
    local rc = rack_colors(base, false)
    local on = A.live or pm.color
    return { body = on and rc.sec_bg or (grey | 0x20), col = on and rc.border or (grey | 0x80), ptr = A.live and T.dots or T.dim }, base, rc
  end
  local clx, basex = colors(X, Y)
  local cly, basey = colors(Y, X)
  local clp, basep, rcp = colors(X.live and X or Y, X.live and Y or X)     -- the pad: the first axis that is there
  local lh = ig.GetTextLineHeight(ctx)
  local s = clamp(math.min(w, h) / 150, 0.5, 1.1)
  -- just the tracks beside the pad, no frame around them: the track's line c0 from the pad, its marks and limits on
  -- the far side (the pad takes all the rest)
  local c0 = 4 * s
  local tw = math.floor(c0 + 9 * s)
  local side = math.floor(math.min(w - tw, h - tw))
  if selected then ig.DrawList_AddRect(dl, x - PERF_SEL_PAD, y - PERF_SEL_PAD, x + w + PERF_SEL_PAD, y + h + PERF_SEL_PAD, sel_col, 8, 0, 2) end
  if side < 24 then
    ig.DrawList_AddText(dl, x + 4, y + 4, (grey | 0x90), 'Too small')
    return
  end
  -- the block (tracks and pad), centered in the area
  local bw, bh = tw + side, side + tw
  local bx, by = math.floor(x + (w - bw) / 2), math.floor(y + (h - bh) / 2)
  local px, py = bx + tw, by
  local lead = 8 * s                                       -- (a slider's track starts this far inside its rectangle: its length is then the pad's side)
  local ytr = { x = px - 2 * c0, y = py - lead, w = 2 * c0, h = side + 2 * lead + 0.01 }
  local xtr = { x = px - lead, y = py + side, w = side + 2 * lead + 0.01, h = 2 * c0 }

  -- an axis that goes back to its default when released: with Alt / Option held at that moment it stays, and goes back
  -- when the key is let go
  if st.latched and not mod_down('alt') then
    st.latched = false
    if (pm.behav or 'basic') == 'basic' then
      if X.live and X.pm.ret and X.def_pos then perf_xy_apply(X, X.def_pos) end
      if Y.live and Y.pm.ret and Y.def_pos then perf_xy_apply(Y, Y.def_pos) end
    end
  end

  -- the pointer on the pad
  local hov = false
  local hot_fx = (X.live and X.pm.fx) or (Y.live and Y.pm.fx)
  if (X.live or Y.live) and not design then
    ig.SetCursorScreenPos(ctx, px, py)
    ig.InvisibleButton(ctx, '##xy' .. c.id, side, side)
    hov = ig.IsItemHovered(ctx)
    if hov or ig.IsItemActive(ctx) then set_drag_cursor('all') end
    local function put(ux, uy)
      if X.live then perf_xy_apply(X, perf_xy_unwarp(X, ux)) end
      if Y.live then perf_xy_apply(Y, perf_xy_unwarp(Y, uy)) end
    end
    if ig.IsItemActivated(ctx) then
      st.ux = X.live and perf_xy_warp(X, X.cpos) or 0.5
      st.uy = Y.live and perf_xy_warp(Y, Y.cpos) or 0.5
      st.moved = false
      st.hx, st.hy, st.hvx, st.hvy = st.ux, st.uy, 0, 0
    end
    if hov and ig.IsMouseDoubleClicked(ctx, 0) then                -- the defaults (and no dragging until the button is let go:
      st.dbl, st.mov = true, false                                 -- the handle would jump back to where the click was)
      if X.live and X.def_pos then perf_xy_apply(X, X.def_pos) end
      if Y.live and Y.def_pos then perf_xy_apply(Y, Y.def_pos) end
    elseif ig.IsItemActive(ctx) and not st.dbl then
      local mx, my = ig.GetMousePos(ctx)
      if has_mod('shift') then                                      -- finer, from where it is
        local dx, dy = ig.GetMouseDelta(ctx)
        st.ux, st.uy = st.ux + dx / side * 0.25, st.uy - dy / side * 0.25
      else
        st.ux, st.uy = (mx - px) / side, 1 - (my - py) / side
      end
      st.ux, st.uy = clamp(st.ux, 0, 1), clamp(st.uy, 0, 1)
      st.moved = true
    end
    perf_xy_motion(st, pm, ig.IsItemActive(ctx) and not st.dbl,
                   X.live and X.def_pos and perf_xy_warp(X, X.def_pos) or 0.5, Y.live and Y.def_pos and perf_xy_warp(Y, Y.def_pos) or 0.5, put)
    if ig.IsItemDeactivated(ctx) then st.dbl = false end
    if ig.IsItemDeactivated(ctx) and mod_down('alt') then st.latched = true      -- (waits for the key)
    elseif ig.IsItemDeactivated(ctx) and (pm.behav or 'basic') == 'basic' then   -- let go: an axis that goes back to its default does
      if X.live and X.pm.ret and X.def_pos then perf_xy_apply(X, X.def_pos) end
      if Y.live and Y.pm.ret and Y.def_pos then perf_xy_apply(Y, Y.def_pos) end
    end
    if hov and ig.IsWindowHovered(ctx) then
      row_hot_now, row_hot_col_now = hot_fx, basep
      hint_hovered('Drag: move the handle  \194\183  Shift: finer  \194\183  double-click: the defaults')
    end
  end

  -- the pad
  ig.DrawList_AddRectFilled(dl, px, py, px + side, py + side, clp.body, 4)
  -- two parameters from different racks: a color gradient over the pad (one quad, four corner colors). It follows the
  -- values, not the places: where both are at their lowest it is black (white in Daylight), where X is highest the X rack's
  -- color, where Y is highest the Y rack's, and where both are highest the sum of the two (Daylight: the colors mixed
  -- as paints, so their product). An axis with its direction reversed has its lowest value on the other side.
  if X.live and Y.live and pm.color == nil and basex ~= basey and ig.DrawList_AddRectFilledMultiColor then
    local day = S.daylight
    local function ch(c, sh) return (c >> sh) & 255 end
    local function corner(xhigh, yhigh)
      local out = 0
      for _, sh in ipairs({ 24, 16, 8 }) do
        local v
        if day then
          v = 255
          if xhigh then v = v * ch(basex, sh) / 255 end
          if yhigh then v = v * ch(basey, sh) / 255 end
        else
          v = math.min(255, (xhigh and ch(basex, sh) or 0) + (yhigh and ch(basey, sh) or 0))
        end
        out = (out << 8) | math.floor(v + 0.5)
      end
      return (out << 8) | 0xFF
    end
    local ix, iy = X.M.inv == true, Y.M.inv == true
    ig.DrawList_AddRectFilledMultiColor(dl, px + 1, py + 1, px + side - 1, py + side - 1,
      corner(ix, not iy), corner(not ix, not iy), corner(not ix, iy), corner(ix, iy))
  end
  local gcol = grey | 0x24
  local function vline(u, col) local lx = math.floor(px + u * side) + 0.5; ig.DrawList_AddLine(dl, lx, py + 1, lx, py + side - 1, col, 1) end
  local function hline(u, col) local ly = math.floor(py + (1 - u) * side) + 0.5; ig.DrawList_AddLine(dl, px + 1, ly, px + side - 1, ly, col, 1) end
  if pm.grid then                                                  -- the graduation: the parameters' marks and ends
    for _, A in ipairs({ X, Y }) do
      if A.live then
        local line = (A == X) and vline or hline
        local list = { 0.25, 0.5, 0.75 }
        if A.marks and #A.marks > 0 then list = {}; for _, m in ipairs(A.marks) do list[#list + 1] = perf_xy_warp(A, m) end end
        for _, u in ipairs(list) do line(u, gcol) end
      end
    end
  end
  -- the default's place (the Show marks option); a centered default is always marked, in the middle
  for _, A in ipairs({ X, Y }) do
    if A.live and A.def_pos and (pm.marks or A.cen) then
      local u = perf_xy_warp(A, A.def_pos)
      local line = (A == X) and vline or hline
      line(u, grey | (A.cen and 0x40 or 0x38))
    end
  end
  ig.DrawList_AddRect(dl, px + 0.5, py + 0.5, px + side - 0.5, py + side - 0.5, hov and mix(clp.col, WHITE, 0.3) or clp.col, 4, 0, 1)
  -- the names, inside the pad (X bottom right, Y top left), under the handle
  local ybx, xbx, xby = px + 4, px + side - 4 - 14, py + side - 4 - 14           -- (where the MIDI badges of the axes go: next to the names)
  if pm.show_name then
    local function label(A)
      return (A.pm.caption and A.pm.caption ~= '') and A.pm.caption
             or (A.macro and ('Macro: ' .. A.m.name)) or (A.live and A.pm.pname) or (A.pm.tr and 'Parameter missing' or 'No parameter')
    end
    -- (the value, when asked for, is under the name)
    local ty = fit_text(label(Y), side - 12)
    perf_xy_text(dl, px + 6, py + 5, ty, ink)
    ybx = px + 6 + ig.CalcTextSize(ctx, ty) + 5
    if pm.show_value and Y.live then perf_xy_text(dl, px + 6, py + 5 + lh, fit_text(Y.vtxt, side - 12), ink) end
    local tx = fit_text(label(X), side - 12)
    local xy0 = py + side - 5 - lh * ((pm.show_value and X.live) and 2 or 1)
    perf_xy_text(dl, px + side - 6 - ig.CalcTextSize(ctx, tx), xy0, tx, ink)
    xbx, xby = px + side - 6 - ig.CalcTextSize(ctx, tx) - 5 - 14, xy0 - 1
    if pm.show_value and X.live then
      local vt = fit_text(X.vtxt, side - 12)
      perf_xy_text(dl, px + side - 6 - ig.CalcTextSize(ctx, vt), xy0 + lh, vt, ink)
    end
  end
  if S.design then                                           -- (the MIDI badges are drawn over everything, by the panel)
    PERF_MIDI.xyb[c.id .. ':x'] = { x = xbx, y = xby, f = FRAME }
    PERF_MIDI.xyb[c.id .. ':y'] = { x = ybx, y = py + 4, f = FRAME }
  end
  -- the handle: where the control is turned to; the pink dot: where the values really are, when that differs
  local function place(A)
    if not A.live then return 0.5, 0.5 end
    local hp = (A.dot and A.cpos) or A.shown
    return perf_xy_warp(A, hp), perf_xy_warp(A, A.shown)
  end
  local hxu, vxu = place(X)
  local hyu, vyu = place(Y)
  local hx, hy = px + hxu * side, py + (1 - hyu) * side
  local vx, vy = px + vxu * side, py + (1 - vyu) * side
  local hr = clamp(6 * s, 5, 9)
  ig.DrawList_AddCircle(dl, hx, hy, hr + 2, 0xFFFFFFA0, 0, 1)
  ig.DrawList_AddCircle(dl, hx, hy, hr + 1, 0x000000B0, 0, 1)
  ig.DrawList_AddCircleFilled(dl, hx, hy, hr, clp.ptr, 0)
  ig.DrawList_AddCircle(dl, hx, hy, hr, hov and mix(clp.col, WHITE, 0.3) or clp.col, 0, 1.5)
  if (X.live and X.dot or Y.live and Y.dot) and (math.abs(vx - hx) > 0.5 or math.abs(vy - hy) > 0.5) then
    draw_pos_dot(dl, vx, vy, 2.6 * s + 0.6, clp.body)
  end

  -- the tracks
  perf_xy_track(c, Y, true, ytr, cly, s)
  perf_xy_track(c, X, false, xtr, clx, s)
  if S.midi_learn then perf_midi_xy_marks(dl, c, { x = { x = xtr.x + lead, y = xtr.y, w = xtr.w - 2 * lead, h = xtr.h }, y = { x = ytr.x, y = ytr.y + lead, w = ytr.w, h = ytr.h - 2 * lead }, pad = { x = px, y = py, w = side, h = side } }) end     -- (MIDI learn: which axis listens)
end

---------------------------------------------------------------- the pad types with four parameters
-- 'pairs': two parameters on each axis, going in opposite directions (X1 rises to the right, X2 to the left, Y1 upward, Y2
-- downward). 'corners': one parameter per corner (top left, top right, bottom left, bottom right: the slots x, y, x2, y2); all
-- at their minimum in the middle, a parameter at its maximum when the handle is in its corner, and in between
-- (projection on the diagonal) ^ fall-off.

PERF_XY_CORNERS = { { 'x', -1, 1 }, { 'y', 1, 1 }, { 'x2', -1, -1 }, { 'y2', 1, -1 } }
function perf_xy_fall(pm) return clamp((pm.rt and pm.rt.fall) or pm.fall or 1, 0.25, 4) end

-- the color of an axis' rack (nil: nothing linked and no color of its own)
function perf_xy_base(c, A)
  if c.params.color then return (c.params.color << 8) | 0xFF end
  if A.macro then return perf_macro_rgba(A.m) end
  if A.live and A.tr then return param_row_color(fx_color(A.tr, A.pm.fx, track_color(A.tr)), A.r) end
end

-- colors added together (Daylight: mixed as paints, white being nothing). parts: { { base color, weight } }
function perf_xy_mixcolor(parts, day)
  local out = 0
  for _, sh in ipairs({ 24, 16, 8 }) do
    local v = day and 255 or 0
    for _, pt in ipairs(parts) do
      local ch = (pt[1] >> sh) & 255
      if day then v = v - pt[2] * (255 - ch) else v = v + pt[2] * ch end
    end
    out = (out << 8) | math.floor(clamp(v, 0, 255) + 0.5)
  end
  return (out << 8) | 0xFF
end

function perf_xy_multi(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  local corners = pm.pad == 'corners'
  local A4 = {}
  local live_n, first, hot_fx = 0, nil, nil
  for _, a in ipairs(PERF_XY_SLOTS) do
    local A = perf_xy_axis(c, a)
    A4[a] = A
    if A.live then live_n = live_n + 1; first = first or A; hot_fx = hot_fx or A.pm.fx end
  end
  local st = PERF_MM[c.id .. ':xy']
  if not st then st = {}; PERF_MM[c.id .. ':xy'] = st end
  local grey = (ink & 0xFFFFFF00)
  local padbase = (first and perf_xy_base(c, first)) or (pm.color and ((pm.color << 8) | 0xFF)) or 0x808080FF
  local base4, cl4 = {}, {}
  for _, a in ipairs(PERF_XY_SLOTS) do
    local A = A4[a]
    local base = perf_xy_base(c, A) or padbase
    local rc = rack_colors(base, false)
    local on = A.live or pm.color
    base4[a] = base
    cl4[a] = { body = on and rc.sec_bg or (grey | 0x20), col = on and rc.border or (grey | 0x80), ptr = A.live and T.dots or T.dim }
  end
  local padrc = rack_colors(padbase, false)
  local clp = { body = (first or pm.color) and padrc.sec_bg or (grey | 0x20), col = (first or pm.color) and padrc.border or (grey | 0x80),
                ptr = first and T.dots or T.dim }
  local lh = ig.GetTextLineHeight(ctx)
  local s = clamp(math.min(w, h) / 150, 0.5, 1.1)
  -- two tracks back to back, as compact as can be: a slim margin for the marks of the one next to the pad, and one outside the
  -- other for its marks
  local function odd(v) local n = math.floor(v + 0.5); if n % 2 == 0 then n = n - 1 end; return math.max(1, n) end
  local gt = odd(3.5 * s)
  local mk = gt / 2 + 4.5 * s
  local tw = corners and 0 or math.floor(2 * mk + gt)
  local side = math.floor(math.min(w - tw, h - tw))
  if selected then ig.DrawList_AddRect(dl, x - PERF_SEL_PAD, y - PERF_SEL_PAD, x + w + PERF_SEL_PAD, y + h + PERF_SEL_PAD, sel_col, 8, 0, 2) end
  if side < 24 then
    ig.DrawList_AddText(dl, x + 4, y + 4, (grey | 0x90), 'Too small')
    return
  end
  local bw, bh = tw + side, side + tw
  local bx, by = math.floor(x + (w - bw) / 2), math.floor(y + (h - bh) / 2)
  local px, py = bx + tw, by
  local lead = 8 * s
  local mid_x, mid_y = px + side / 2, py + side / 2

  -- where the handle is (0..1 across, 0..1 up), from the values; and putting the parameters where it is moved to
  local function derived()
    if corners then
      local fall = perf_xy_fall(pm)
      local function p(a) local A = A4[a]; if not A.live then return 0 end; return clamp(A.cpos or 0, 0, 1) ^ (1 / fall) end
      local s1, s2 = p('y') - p('x2'), p('x') - p('y2')                -- (top right - bottom left, top left - bottom right)
      return (clamp(s1 - s2, -1, 1) + 1) / 2, (clamp(s1 + s2, -1, 1) + 1) / 2
    end
    local X1, X2, Y1, Y2 = A4.x, A4.x2, A4.y, A4.y2
    local ux = X1.live and perf_xy_warp(X1, X1.cpos) or (X2.live and 1 - perf_xy_warp(X2, X2.cpos)) or 0.5
    local uy = Y1.live and perf_xy_warp(Y1, Y1.cpos) or (Y2.live and 1 - perf_xy_warp(Y2, Y2.cpos)) or 0.5
    return ux, uy
  end
  local function apply(ux, uy)
    if corners then
      local hx, hy, fall = 2 * ux - 1, 2 * uy - 1, perf_xy_fall(pm)
      for _, d in ipairs(PERF_XY_CORNERS) do
        local A = A4[d[1]]
        if A.live then perf_xy_apply(A, math.max(0, (d[2] * hx + d[3] * hy) / 2) ^ fall) end
      end
      return
    end
    if A4.x.live then perf_xy_apply(A4.x, perf_xy_unwarp(A4.x, ux)) end
    if A4.x2.live then perf_xy_apply(A4.x2, perf_xy_unwarp(A4.x2, 1 - ux)) end
    if A4.y.live then perf_xy_apply(A4.y, perf_xy_unwarp(A4.y, uy)) end
    if A4.y2.live then perf_xy_apply(A4.y2, perf_xy_unwarp(A4.y2, 1 - uy)) end
  end
  local function defaults(only_ret)               -- every axis to its default (a corner without one: to its minimum)
    for _, a in ipairs(PERF_XY_SLOTS) do
      local A = A4[a]
      if A.live and (not only_ret or A.pm.ret) then
        if A.def_pos then perf_xy_apply(A, A.def_pos) elseif corners and not only_ret then perf_xy_apply(A, A.ta) end
      end
    end
  end

  PERF_MM[c.id .. ':xyfn'] = { apply = apply, derived = derived, f = FRAME }        -- (what a MIDI message moves: the handle, whatever the parameters)
  if design == 'tick' then                                   -- (not on show: only the motion goes on, see perf_tick_hidden)
    if st.mov then
      perf_xy_motion(st, pm, false, (not corners and A4.x.live and A4.x.def_pos) and perf_xy_warp(A4.x, A4.x.def_pos) or 0.5,
                     (not corners and A4.y.live and A4.y.def_pos) and perf_xy_warp(A4.y, A4.y.def_pos) or 0.5, apply)
    end
    return
  end
  st.drawn = FRAME
  if st.latched and not mod_down('alt') then st.latched = false; if not corners and (pm.behav or 'basic') == 'basic' then defaults(true) end end

  local hov = false
  if live_n > 0 and not design then
    ig.SetCursorScreenPos(ctx, px, py)
    ig.InvisibleButton(ctx, '##xy' .. c.id, side, side)
    hov = ig.IsItemHovered(ctx)
    if hov or ig.IsItemActive(ctx) then set_drag_cursor('all') end
    if ig.IsItemActivated(ctx) then st.ux, st.uy = derived(); st.hx, st.hy, st.hvx, st.hvy = st.ux, st.uy, 0, 0 end
    if hov and ig.IsMouseDoubleClicked(ctx, 0) then
      st.dbl, st.mov = true, false                 -- (no dragging until the button is let go: the handle would jump back to the click)
      defaults(false)
    elseif ig.IsItemActive(ctx) and not st.dbl then
      local mx, my = ig.GetMousePos(ctx)
      if has_mod('shift') then
        local dx, dy = ig.GetMouseDelta(ctx)
        st.ux, st.uy = st.ux + dx / side * 0.25, st.uy - dy / side * 0.25
      else
        st.ux, st.uy = (mx - px) / side, 1 - (my - py) / side
      end
      st.ux, st.uy = clamp(st.ux, 0, 1), clamp(st.uy, 0, 1)
    end
    local rx = (not corners and A4.x.live and A4.x.def_pos) and perf_xy_warp(A4.x, A4.x.def_pos) or 0.5
    local ry = (not corners and A4.y.live and A4.y.def_pos) and perf_xy_warp(A4.y, A4.y.def_pos) or 0.5
    perf_xy_motion(st, pm, ig.IsItemActive(ctx) and not st.dbl, rx, ry, apply)
    if ig.IsItemDeactivated(ctx) then st.dbl = false end
    if ig.IsItemDeactivated(ctx) and mod_down('alt') then st.latched = true
    elseif ig.IsItemDeactivated(ctx) and not corners and (pm.behav or 'basic') == 'basic' then defaults(true) end
    if hov and ig.IsWindowHovered(ctx) then
      row_hot_now, row_hot_col_now = hot_fx, padbase
      hint_hovered('Drag: move the handle  \194\183  Shift: finer  \194\183  double-click: the defaults')
    end
  end

  -- the pad
  ig.DrawList_AddRectFilled(dl, px, py, px + side, py + side, clp.body, 4)
  -- a color gradient when the parameters come from different racks (one rack, or a color of its own: flat)
  local tracks, n_tr = {}, 0
  for _, a in ipairs(PERF_XY_SLOTS) do
    local A = A4[a]
    if A.live and not tracks[A.pm.tr] then tracks[A.pm.tr] = true; n_tr = n_tr + 1 end
  end
  if n_tr > 1 and pm.color == nil and ig.DrawList_AddRectFilledMultiColor then
    local day = S.daylight
    local x1, y1, x2, y2 = px + 1, py + 1, px + side - 1, py + side - 1
    local function wc(list)                        -- list: { slot = weight } of the live axes
      local parts = {}
      for a, wgt in pairs(list) do if A4[a].live then parts[#parts + 1] = { base4[a], wgt } end end
      return perf_xy_mixcolor(parts, day)
    end
    if corners then
      -- each corner's color fades with the distance from it (smoothly, so no seams show along the diagonals): a grid of small
      -- cells, each blended between its four corner colors. The colors are worked out once (they only change with the racks).
      local N = 12
      local key = tostring(day)
      for _, a in ipairs(PERF_XY_SLOTS) do key = key .. ':' .. (A4[a].live and base4[a] or 0) end
      local g = PERF_MM[c.id .. ':grad']
      if not g or g.key ~= key then
        g = { key = key }
        local slots = { { 'x', -1, 1 }, { 'y', 1, 1 }, { 'x2', -1, -1 }, { 'y2', 1, -1 } }      -- (the corners: top left, top right, bottom left, bottom right)
        for j = 0, N do
          for i = 0, N do
            local u, v = i / N * 2 - 1, 1 - j / N * 2
            local list = {}
            for _, sl in ipairs(slots) do
              local d = math.sqrt((u - sl[2]) ^ 2 + (v - sl[3]) ^ 2)
              local t = clamp(1 - d / 1.5, 0, 1)
              list[sl[1]] = t * t * (3 - 2 * t)
            end
            g[j * (N + 1) + i] = wc(list)
          end
        end
        PERF_MM[c.id .. ':grad'] = g
      end
      local cw, chh = (x2 - x1) / N, (y2 - y1) / N
      for j = 0, N - 1 do
        for i = 0, N - 1 do
          ig.DrawList_AddRectFilledMultiColor(dl, x1 + i * cw, y1 + j * chh, x1 + (i + 1) * cw + 0.5, y1 + (j + 1) * chh + 0.5,
            g[j * (N + 1) + i], g[j * (N + 1) + i + 1], g[(j + 1) * (N + 1) + i + 1], g[(j + 1) * (N + 1) + i])
        end
      end
    else
      local inv = {}
      for _, a in ipairs(PERF_XY_SLOTS) do inv[a] = A4[a].live and A4[a].M.inv == true end
      local function corner(u, v)                  -- (u: 1 right, v: 1 top) the racks of the parameters at their highest there
        local hi = {}
        if A4.x.live and (u == 1) ~= inv.x then hi[#hi + 1] = 'x' end
        if A4.x2.live and (u == 0) ~= inv.x2 then hi[#hi + 1] = 'x2' end
        if A4.y.live and (v == 1) ~= inv.y then hi[#hi + 1] = 'y' end
        if A4.y2.live and (v == 0) ~= inv.y2 then hi[#hi + 1] = 'y2' end
        if #hi == 0 then return 0 end
        -- the brightest of each channel (an average goes grey), made a little more vivid
        local ch = {}
        for i, sh in ipairs({ 24, 16, 8 }) do
          local m = 0
          for _, a in ipairs(hi) do m = math.max(m, (base4[a] >> sh) & 255) end
          ch[i] = m
        end
        local lum = 0.3 * ch[1] + 0.59 * ch[2] + 0.11 * ch[3]
        local out = 0
        for i = 1, 3 do out = (out << 8) | math.floor(clamp(lum + (ch[i] - lum) * 1.3, 0, 255) + 0.5) end
        return (out << 8) | 0xC8                   -- (not the whole strength: the pad's own color and the texts stay readable)
      end
      ig.DrawList_AddRectFilledMultiColor(dl, x1, y1, x2, y2, corner(0, 1), corner(1, 1), corner(1, 0), corner(0, 0))
    end
  end
  local gcol = grey | 0x24
  if pm.grid then
    ig.DrawList_AddLine(dl, math.floor(mid_x) + 0.5, py + 1, math.floor(mid_x) + 0.5, py + side - 1, gcol, 1)
    ig.DrawList_AddLine(dl, px + 1, math.floor(mid_y) + 0.5, px + side - 1, math.floor(mid_y) + 0.5, gcol, 1)
    if corners then
      ig.DrawList_AddLine(dl, px + 1, py + 1, px + side - 1, py + side - 1, gcol, 1)
      ig.DrawList_AddLine(dl, px + side - 1, py + 1, px + 1, py + side - 1, gcol, 1)
    end
  end
  if not corners and pm.marks then                 -- the defaults of the first parameters, as lines
    local function vline(u) local lx = math.floor(px + u * side) + 0.5; ig.DrawList_AddLine(dl, lx, py + 1, lx, py + side - 1, grey | 0x38, 1) end
    local function hline(u) local ly = math.floor(py + (1 - u) * side) + 0.5; ig.DrawList_AddLine(dl, px + 1, ly, px + side - 1, ly, grey | 0x38, 1) end
    if A4.x.live and A4.x.def_pos then vline(perf_xy_warp(A4.x, A4.x.def_pos)) end
    if A4.y.live and A4.y.def_pos then hline(perf_xy_warp(A4.y, A4.y.def_pos)) end
  end
  ig.DrawList_AddRect(dl, px + 0.5, py + 0.5, px + side - 0.5, py + side - 0.5, hov and mix(clp.col, WHITE, 0.3) or clp.col, 4, 0, 1)

  -- the names (and values), inside the pad, under the handle
  local function label(A)
    return (A.pm.caption and A.pm.caption ~= '') and A.pm.caption or (A.macro and ('Macro: ' .. A.m.name)) or (A.live and A.pm.pname) or (A.pm.tr and 'Parameter missing' or 'No parameter')
  end
  if pm.show_name then
    local half = corners and (side / 2 - 8) or (side - 12)
    local function put(A, left, top)               -- the name, and under it the value; returns the lines used
      local lines = { fit_text(label(A), half) }
      if pm.show_value and A.live then lines[2] = fit_text(A.vtxt, half) end
      local yy = top
      for _, t in ipairs(lines) do
        perf_xy_text(dl, left and (px + 6) or (px + side - 6 - ig.CalcTextSize(ctx, t)), yy, t, ink)
        yy = yy + lh
      end
      if S.design then                             -- the MIDI badges (Y up, X across): at the same corners on every pad: Y top left, X bottom right
        local nw = ig.CalcTextSize(ctx, lines[1])
        local key = A.a
        if corners then key = (A.a == 'x' and 'y') or (A.a == 'y2' and 'x') or nil end       -- (a corners pad: its top left and bottom right names)
        if key then PERF_MIDI.xyb[c.id .. ':' .. key] = { x = left and (px + 6 + nw + 5) or (px + side - 6 - nw - 5 - 14), y = top - 1, f = FRAME } end
      end
      return #lines
    end
    local function lines_of(A) return (pm.show_value and A.live) and 2 or 1 end
    if corners then
      put(A4.x, true, py + 5)
      put(A4.y, false, py + 5)
      put(A4.x2, true, py + side - 5 - lh * lines_of(A4.x2))
      put(A4.y2, false, py + side - 5 - lh * lines_of(A4.y2))
    else
      local top = py + 5
      top = top + lh * put(A4.y, true, top)
      put(A4.y2, true, top)
      local bottom = py + side - 5 - lh * (lines_of(A4.x) + lines_of(A4.x2))
      bottom = bottom + lh * put(A4.x2, false, bottom)
      put(A4.x, false, bottom)
    end
  end

  -- corners: the way to each corner, and a dot of the parameter's color at its value on it
  if corners then
    for _, d in ipairs(PERF_XY_CORNERS) do
      local A = A4[d[1]]
      local ex, ey = mid_x + d[2] * side / 2, mid_y - d[3] * side / 2
      local col = base4[d[1]]
      ig.DrawList_AddLine(dl, mid_x, mid_y, ex, ey, (col & 0xFFFFFF00) | 0x40, 1)
      if A.live then
        local v = clamp(A.shown, 0, 1)
        local dx, dy = mid_x + (ex - mid_x) * v, mid_y + (ey - mid_y) * v
        local r = 3.2 * s + 0.6
        ig.DrawList_AddCircleFilled(dl, dx, dy, r + 1.2, 0x000000A0, 0)
        ig.DrawList_AddCircleFilled(dl, dx, dy, r, col, 0)
        ig.DrawList_AddCircle(dl, dx, dy, r, 0xFFFFFFC0, 0, 1)
      end
    end
  end

  -- the handle
  local ux, uy = derived()
  local hx, hy = px + ux * side, py + (1 - uy) * side
  local hr = clamp(6 * s, 5, 9)
  ig.DrawList_AddCircle(dl, hx, hy, hr + 2, 0xFFFFFFA0, 0, 1)
  ig.DrawList_AddCircle(dl, hx, hy, hr + 1, 0x000000B0, 0, 1)
  ig.DrawList_AddCircleFilled(dl, hx, hy, hr, clp.ptr, 0)
  ig.DrawList_AddCircle(dl, hx, hy, hr, hov and mix(clp.col, WHITE, 0.3) or clp.col, 0, 1.5)

  -- pairs: two tracks side by side along the left (Y1 next to the pad, Y2 outside it) and below (X1, X2); the second of
  -- each pair is drawn the other way round, as it rises the other way
  local function vtr_rect(k) local cx = px - mk - (k - 1) * gt; return { x = cx - gt, y = py - lead, w = 2 * gt, h = side + 2 * lead + 0.01 } end
  local function htr_rect(k) local cy = py + side + mk + (k - 1) * gt; return { x = px - lead, y = cy - gt, w = side + 2 * lead + 0.01, h = 2 * gt } end
  if not corners then
    local vtr, htr = vtr_rect, htr_rect
    perf_xy_track(c, A4.y, true, vtr(1), cl4.y, s, false, false)            -- (marks: toward the pad for the track next to it, outside for the other)
    perf_xy_track(c, A4.y2, true, vtr(2), cl4.y2, s, true, true)
    perf_xy_track(c, A4.x, false, htr(1), cl4.x, s, false, true)
    perf_xy_track(c, A4.x2, false, htr(2), cl4.x2, s, true, false)
  end
  if S.midi_learn then                                                       -- (MIDI learn: which axis listens; a corners pad: the whole pad)
    local pad = { x = px, y = py, w = side, h = side }
    if corners then perf_midi_xy_marks(dl, c, { pad = pad })
    else
      local function vs(r) return { x = r.x, y = r.y + lead, w = r.w, h = r.h - 2 * lead } end      -- (as long as the track itself: the pad's side)
      local function hs(r) return { x = r.x + lead, y = r.y, w = r.w - 2 * lead, h = r.h } end
      perf_midi_xy_marks(dl, c, { y = vs(vtr_rect(1)), y2 = vs(vtr_rect(2)), x = hs(htr_rect(1)), x2 = hs(htr_rect(2)), pad = pad })
    end
  end
end

PERF_DRAW.xy = perf_xy

---------------------------------------------------------------- inspector

PERF_XY_KINDS = { { nil, 'Automatic' }, { 'knob', 'Encoder' }, { 'band', 'Width band' }, { 'qband', 'Q band' }, { 'pan', 'Pan' } }
CINSP_PX, CINSP_PY = {}, {}
PERF_XY_P = { x = CINSP_PX, y = CINSP_PY, x2 = {}, y2 = {} }        -- (what the row settings keep between frames, per parameter)

-- the names of the parameters of a pad type: for the tooltips of the chains and the titles of the sections
PERF_XY_NAMES = {
  basic   = { x = 'X', y = 'Y' },
  pairs   = { x = 'X1 (rises to the right)', x2 = 'X2 (rises to the left)', y = 'Y1 (rises upward)', y2 = 'Y2 (rises downward)' },
  corners = { x = 'top left', y = 'top right', x2 = 'bottom left', y2 = 'bottom right' },
}
PERF_XY_ORDER = { basic = { 'x', 'y' }, pairs = { 'x', 'x2', 'y', 'y2' }, corners = { 'x', 'y', 'x2', 'y2' } }

-- the parameters, at the top of the inspector: a square (the pad) with a chain for each parameter where its side or corner
-- is (a chain that is hooked unlinks, one that is apart chooses a parameter). Basic: Y centered on the left, X centered below.
-- Opposite pairs: two on the left (Y1 up, Y2 down) and two below (X1 left, X2 right). Corners: one outside each corner. The
-- names sit in the square the way they sit on the pad; for corners the fall-off curve is drawn in it.
function perf_xy_params_box(c)
  local pm = c.params
  local ptype = pm.pad or 'basic'
  local corners = ptype == 'corners'
  local W = ig.GetContentRegionAvail(ctx)
  local sz = math.floor(ig.GetFrameHeight(ctx))
  local bw = corners and (sz + 4) or (2 * sz + 8)                    -- (the left column: a chain button, or the 2 x 2 buttons of an axis)
  local sq = clamp(math.floor(W - bw - 12 - (corners and bw or 0)), 100, 150)
  local x0, y0 = ig.GetCursorScreenPos(ctx)
  local total = bw + 4 + sq + (corners and bw or 0)
  local shift = math.max(0, math.floor((W - total) / 2))          -- (the square and its chains are centered in the inspector)
  x0 = x0 + shift
  local sx = x0 + bw + 4
  local dl = ig.GetWindowDrawList(ctx)
  local lh = ig.GetTextLineHeight(ctx)
  local ink = ig.GetStyleColor(ctx, ig.Col_Text())
  ig.DrawList_AddRect(dl, sx, y0, sx + sq, y0 + sq, (ink & 0xFFFFFF00) | 0x60, 4, 0, 1)
  if corners then                                    -- the fall-off: how far a parameter is when the handle has gone this far toward its corner
    local fall, n = perf_xy_fall(pm), 24
    for k = 0, n - 1 do
      local t0, t1 = k / n, (k + 1) / n
      ig.DrawList_AddLine(dl, sx + 5 + t0 * (sq - 10), y0 + sq - 5 - (t0 ^ fall) * (sq - 10),
                          sx + 5 + t1 * (sq - 10), y0 + sq - 5 - (t1 ^ fall) * (sq - 10), (ink & 0xFFFFFF00) | 0x55, 1.5)
    end
  end
  local function name_of(ax)
    local p = ax.params
    if p.tr and not perf_link_text(p) then return (p.pname or '?') .. ' (gone)', 0xFF6060FF end
    if p.tr then return (p.caption and p.caption ~= '' and p.caption) or p.pname or '?', (ink & 0xFFFFFF00) | 0xB0 end
    if p.macro then local mc = perf_macro_find(p.macro); return 'Macro: ' .. (mc and mc.name or '?'), mc and perf_macro_rgba(mc) or ((ink & 0xFFFFFF00) | 0xB0) end
    return 'none yet', (ink & 0xFFFFFF00) | 0x60
  end
  local axes, names, racks = {}, {}, {}
  local day = S.daylight
  for _, a in ipairs(PERF_XY_SLOTS) do
    local ax = perf_axis(c, a)
    axes[a] = ax
    local nm, col = name_of(ax)
    local p = ax.params
    local tr = p.tr and perf_track(p.tr)
    if pm.color then racks[a] = (pm.color << 8) | 0xFF
    elseif tr and fx_guid_map(tr)[p.fx] then racks[a] = param_row_color(fx_color(tr, p.fx, track_color(tr)), perf_row(ax)) end
    if racks[a] and p.tr and col ~= 0xFF6060FF then col = (mix(racks[a], day and BLACK or WHITE, 0.2) & 0xFFFFFF00) | 0xF0 end   -- (the rack's color)
    names[a] = { nm, col }
  end
  -- where each chain goes (its center) and where its name goes in the square: { chain x, y, text x, y, how (l left, r right, c centered) }
  local lay, below = {}, y0 + sq + 4 + sz / 2
  local lx = x0 + 2 + sz / 2
  if ptype == 'basic' then
    lay.y = { lx, y0 + sq / 2, sx + 6, y0 + 5, 'l' }
    lay.x = { sx + sq / 2, below, sx + sq - 6, y0 + sq - 5 - lh, 'r' }
  elseif ptype == 'pairs' then
    lay.y  = { lx, y0 + sq * 0.25, sx + 6, y0 + sq * 0.25 - lh / 2, 'l' }
    lay.y2 = { lx, y0 + sq * 0.75, sx + 6, y0 + sq * 0.75 - lh / 2, 'l' }
    lay.x  = { sx + sq * 0.25, below, sx + sq * 0.25, y0 + sq - 5 - lh, 'c' }
    lay.x2 = { sx + sq * 0.75, below, sx + sq * 0.75, y0 + sq - 5 - lh, 'c' }
  else
    local rx = sx + sq + 4 + sz / 2
    lay.x  = { lx, y0 + sz / 2, sx + 6, y0 + 5, 'l' }
    lay.y  = { rx, y0 + sz / 2, sx + sq - 6, y0 + 5, 'r' }
    lay.x2 = { lx, y0 + sq - sz / 2, sx + 6, y0 + sq - 5 - lh, 'l' }
    lay.y2 = { rx, y0 + sq - sz / 2, sx + sq - 6, y0 + sq - 5 - lh, 'r' }
  end
  ig.DrawList_PushClipRect(dl, sx + 2, y0 + 2, sx + sq - 2, y0 + sq - 2, true)
  local tw_max = (ptype == 'basic') and (sq - 12) or (sq / 2 - 8)
  for a, l in pairs(lay) do
    local t = fit_text(names[a][1], tw_max - (axes[a].params.macro and (lh + 8) or 0))      -- (room for the pencil of a macro)
    local tx = l[5] == 'l' and l[3] or (l[5] == 'r' and l[3] - ig.CalcTextSize(ctx, t) or l[3] - ig.CalcTextSize(ctx, t) / 2)
    ig.DrawList_AddText(dl, tx, l[4], names[a][2], t)
    names[a].tx, names[a].tw = tx, ig.CalcTextSize(ctx, t)
  end
  ig.DrawList_PopClipRect(dl)
  for a, l in pairs(lay) do
    local p = axes[a].params
    local mcr = p.macro and perf_macro_find(p.macro)
    if mcr and names[a].tx then                               -- an axis on a macro: a pencil beside its name opens the macro editor
      local ph = math.floor(lh + 2)
      local bx = (l[5] == 'l') and (names[a].tx + names[a].tw + 5) or (names[a].tx - ph - 5)
      ig.SetCursorScreenPos(ctx, bx, l[4] - 1)
      ig.InvisibleButton(ctx, '##xyedm' .. a, ph, ph)
      local phov = ig.IsItemHovered(ctx)
      draw_pencil(dl, bx, l[4] - 1, ph, false, true, phov, ink, false)
      if phov then ig.SetTooltip(ctx, 'Edit the macro "' .. mcr.name .. '" in the macro editor') end
      if ig.IsItemClicked(ctx, 0) then perf_macro_open(mcr) end
    end
    local nm = PERF_XY_NAMES[ptype][a]
    local function link()
      if chain_button('##xylink' .. a, p.tr ~= nil or p.macro ~= nil, sz, ('Choose the %s parameter...'):format(nm), racks[a]) then
        perf_open_cpick(axes[a])          -- (the window has the Unlink button)
      end
    end
    if corners then
      ig.SetCursorScreenPos(ctx, l[1] - sz / 2, l[2] - sz / 2)
      link()
    else
      -- the axis' four buttons in a 2 x 2 grid: the link and "go back to the default when released" above, the bookmark (the
      -- current value becomes the default) and the crosshair (the default is centered on the pad) under them
      local gap = sz + 4
      local gx, gy
      if a == 'y' or a == 'y2' then gx, gy = x0 + 2, l[2] - sz - 2 else gx, gy = l[1] - sz - 2, l[2] - sz / 2 end
      ig.SetCursorScreenPos(ctx, gx, gy)
      link()
      ig.SetCursorScreenPos(ctx, gx + gap, gy)
      local free = (pm.behav or 'basic') == 'basic'
      if return_button('##xyret' .. a, p.ret == true, sz, free and ('Go back to the default when released: ' .. (p.ret and 'on (click to turn off)' or 'off (click to turn on)'))
                       or 'Not with Inertia or Spring: they have their own way of moving', not free) then
        p.ret = not (p.ret == true)
        perf_save('Change a control')
      end
      local ptr = p.tr and perf_track(p.tr)
      local linked = (ptr and fx_guid_map(ptr)[p.fx] ~= nil) or (p.macro ~= nil and perf_macro_find(p.macro) ~= nil)
      local row = linked and not p.macro and perf_row(axes[a])
      ig.SetCursorScreenPos(ctx, gx, gy + gap)
      if perf_xy_icon_button('xyd' .. a, 'bookmark', false, linked, ('Use the current value of the %s parameter as its default'):format(nm)) then perf_xy_set_default(c, a) end
      ig.SetCursorScreenPos(ctx, gx + gap, gy + gap)
      local can = (row and row.def ~= nil) or (p.macro ~= nil and p.mdef ~= nil)
      if perf_xy_icon_button('xyc' .. a, 'cross', p.cen == true, can and true or false,
                             ('Center the %s default on the pad (stretches each half)'):format(nm) .. (can and '' or '\nSet a default value first.')) then
        p.cen = not (p.cen == true)
        perf_save('Change a control')
      end
    end
  end
  ig.SetCursorScreenPos(ctx, x0 - shift, y0)
  ig.Dummy(ctx, W, sq + 4 + (corners and 0 or (2 * sz + 8)))
end

-- the options of one axis, in its section: the parameter (its name and where it is now), its name along the axis, its
-- control, then (invert, the default and what it does on the pad, limits, curve)
function perf_xy_axis_options(c, a)
  local ax = perf_axis(c, a)
  local pm = ax.params
  ig.PushID(ctx, 'xyax' .. a)
  local txt, tr, fxi
  if pm.tr then txt, tr, fxi = perf_link_text(pm) end
  if pm.tr and not txt then
    ig.TextColored(ctx, 0xFF6060FF, ('%s: not there any more (the FX or the rack was removed or changed).'):format(pm.pname or ''))
  elseif pm.macro then
    local mc = perf_macro_find(pm.macro)
    local ph = math.floor(ig.GetFrameHeight(ctx))              -- the pencil (the design mode's): opens the macro editor on this macro
    local pbx, pby = ig.GetCursorScreenPos(ctx)
    ig.InvisibleButton(ctx, '##xyedmac' .. a, ph, ph)
    local phov = ig.IsItemHovered(ctx)
    draw_pencil(ig.GetWindowDrawList(ctx), pbx, pby, ph, false, mc ~= nil, phov, perf_ink(), false)
    if phov and mc then ig.SetTooltip(ctx, 'Edit the macro "' .. mc.name .. '" in the macro editor') end
    if ig.IsItemClicked(ctx, 0) and mc then perf_macro_open(mc) end
    ig.SameLine(ctx)
    ig.AlignTextToFramePadding(ctx)
    ig.PushStyleColor(ctx, ig.Col_Text(), mc and perf_macro_rgba(mc) or 0x808080FF)
    ig.TextWrapped(ctx, 'Linked to the macro "' .. (mc and mc.name or '?') .. '": the axis turns its position.')
    ig.PopStyleColor(ctx)
    frame_begin('Default')                                      -- (a macro has no limits or curve here: they are in its lanes)
    ig.AlignTextToFramePadding(ctx)
    ig.Text(ctx, 'Default value')
    ig.SameLine(ctx)
    ig.SetNextItemWidth(ctx, field_right())
    local rvd, dv = ig.SliderDouble(ctx, '##xymdef', (pm.mdef or (mc and mc.pos) or 0) * 100, 0, 100, pm.mdef and '%.1f %%' or 'none (%.1f %%)')
    if rvd then pm.mdef = clamp(dv / 100, 0, 1) end
    if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('Change a control') end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Where the macro goes when the pad is released (with Go back to the default) or double-clicked, and the value the Center button puts in the middle of the pad.') end
    if pm.mdef ~= nil and ig.SmallButton(ctx, 'No default##xymdefclr') then pm.mdef = nil; pm.cen = false; perf_save('Change a control') end
    frame_end()
  elseif not pm.tr then
    ig.TextDisabled(ctx, 'No parameter linked yet (use its button above).')
  end
  frame_begin('Name and control')
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, 'Name')
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, field_right())
  local rvc, cap = ig.InputTextWithHint(ctx, '##xycap', 'the parameter\'s name when empty', pm.caption or '')
  if rvc then pm.caption = (cap ~= '') and cap or nil; perf_save('Change a control') end
  if txt then
    ig.AlignTextToFramePadding(ctx)
    ig.Text(ctx, 'Control')
    ig.SameLine(ctx)
    ig.SetNextItemWidth(ctx, field_right())
    local cur = 'Automatic'
    for _, o in ipairs(PERF_XY_KINDS) do if o[1] == pm.kind then cur = o[2] end end
    if ig.BeginCombo(ctx, '##xykind', cur) then
      for _, o in ipairs(PERF_XY_KINDS) do
        if ig.Selectable(ctx, o[2], o[1] == pm.kind) then pm.kind = o[1]; perf_save('Change a control') end
      end
      ig.EndCombo(ctx)
    end
  end
  frame_end()
  if txt then
    local row = perf_row(ax)
    local k = param_kind(tr, fxi, row)
    if not (k.kind == 'knob' or k.kind == 'band' or k.kind == 'qband' or k.kind == 'pan') then
      ig.TextColored(ctx, 0xFFB040FF, 'This parameter is not a continuous one (a list, an on / off or a stepped one): it can not be on the pad.')
    else
      -- invert and the default right under the parameter, then what the default does on the pad; the limits and the
      -- curve are sections of this axis
      draw_param_row_settings(PERF_XY_P[a], tr, fxi, { guid = pm.fx, idx = pm.idx, name = pm.pname }, row, k,
                              { update = pm.upd, find = function() return pm.row end, control = true, level = 2, flat = true,
                                before_default = function()
                                  local _, v = reaper.TrackFX_GetFormattedParamValue(tr, fxi, pm.idx)
                                  ig.TextDisabled(ctx, ('Value now: %s'):format(v or ''))
                                end })
    end
  end
  ig.PopID(ctx)
end

-- a square icon button: shape 'cross' (a crosshair) or 'bookmark'; lit while on, grey when it can not be used. Returns true when clicked.
function perf_xy_icon_button(id, shape, on, enabled, tip)
  local sz = math.floor(ig.GetFrameHeight(ctx))
  local x, y = ig.GetCursorScreenPos(ctx)
  ig.InvisibleButton(ctx, '##' .. id, sz, sz)
  local hov, clicked = ig.IsItemHovered(ctx), ig.IsItemClicked(ctx, 0) and enabled
  local dl = ig.GetWindowDrawList(ctx)
  local ink = perf_ink()
  local a = enabled and 0xFF or 0x50
  local col = (ink & 0xFFFFFF00) | a
  ig.DrawList_AddRectFilled(dl, x, y, x + sz, y + sz, (ink & 0xFFFFFF00) | (on and 0x50 or ((hov and enabled) and 0x30 or 0x18)), 4)
  ig.DrawList_AddRect(dl, x, y, x + sz, y + sz, (ink & 0xFFFFFF00) | (on and 0xFF or (hov and enabled and 0xC0 or 0x70)), 4, 0, on and 2 or 1)
  local cx, cy, r = x + sz / 2, y + sz / 2, sz * 0.22
  if shape == 'cross' then
    ig.DrawList_AddCircle(dl, cx, cy, r, col, 0, 1.5)
    local o = sz * 0.36
    ig.DrawList_AddLine(dl, cx, cy - o, cx, cy - r + 0.5, col, 1.5); ig.DrawList_AddLine(dl, cx, cy + r - 0.5, cx, cy + o, col, 1.5)
    ig.DrawList_AddLine(dl, cx - o, cy, cx - r + 0.5, cy, col, 1.5); ig.DrawList_AddLine(dl, cx + r - 0.5, cy, cx + o, cy, col, 1.5)
  else                                                          -- the bookmark: a ribbon with a notch at the bottom
    local l, rr, t, b = cx - sz * 0.2, cx + sz * 0.2, cy - sz * 0.3, cy + sz * 0.3
    local pts = { { l, t }, { rr, t }, { rr, b }, { cx, b - sz * 0.17 }, { l, b }, { l, t } }
    for i = 1, #pts - 1 do ig.DrawList_AddLine(dl, pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2], col, 1.5) end
  end
  if hov and tip then ig.SetTooltip(ctx, tip) end
  return clicked
end

-- design mode, right-click: the current value of an axis (or both) becomes its default. Returns true when it did.
function perf_xy_set_default(c, a)
  local ax = perf_axis(c, a)
  local pm = ax.params
  if pm.macro then                                              -- a macro: its position now
    local mc = perf_macro_find(pm.macro)
    if not mc then return false end
    pm.mdef = mc.pos or 0
    perf_save('Change a control')
    return true
  end
  local tr = pm.tr and perf_track(pm.tr)
  local fxi = tr and fx_guid_map(tr)[pm.fx]
  if not fxi then return false end
  perf_row(ax)
  pm.upd({ def = reaper.TrackFX_GetParamNormalized(tr, fxi, pm.idx) })
  return true
end

-- design mode, right-click: an axis' default is centered on the pad (or not), when it has one
function perf_xy_toggle_center(c, a)
  local ax = perf_axis(c, a)
  ax.params.cen = not (ax.params.cen == true)
  perf_save('Change a control')
end

-- the options of an XY pad (several selected: only the ones they share)
PERF_XY_BEHAV = { { 'basic', 'Basics' }, { 'inertia', 'Inertia' }, { 'spring', 'Spring' } }       -- how the handle moves

-- the Behaviour section: how the handle moves. Basics: it follows the pointer. Inertia: let go while moving and it keeps
-- gliding, slowing down (and bouncing softly off the edges). Spring: it follows the pointer, but let go and it springs back to
-- its default (the middle without one), overshooting a little.
function perf_xy_behaviour_options(c)
  local pm = c.params
  local cur_k = pm.behav or 'basic'
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, 'Type')
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, 160)
  local cur = 'Basics'
  for _, o in ipairs(PERF_XY_BEHAV) do if o[1] == cur_k then cur = o[2] end end
  if ig.BeginCombo(ctx, '##xybehav', cur) then
    for _, o in ipairs(PERF_XY_BEHAV) do
      if ig.Selectable(ctx, o[2], o[1] == cur_k) then pm.behav = o[1]; perf_save('Change a control') end
    end
    ig.EndCombo(ctx)
  end
  ig.PushTextWrapPos(ctx, 0)
  ig.TextDisabled(ctx, ({ basic = 'The handle follows the pointer.',
                          inertia = 'Let go while moving: the handle keeps gliding and slows down.',
                          spring = 'Let go: the handle springs back to the default (the middle without one).' })[cur_k])
  ig.PopTextWrapPos(ctx)
  local function slider(label, key, tip)
    ig.AlignTextToFramePadding(ctx)
    ig.Text(ctx, label)
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, tip) end
    ig.SameLine(ctx, 110)
    ig.SetNextItemWidth(ctx, field_right())
    local v = pm[key]; if v == nil then v = PERF_XY_PHYS_DEFAULT[key] end
    local rv, nv = ig.SliderDouble(ctx, '##xyb' .. key, v, 0, 1, '%.2f')
    if rv then pm[key] = nv end
    if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('Change a control') end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, tip) end
  end
  if cur_k == 'inertia' then
    slider('Weight', 'bw', 'How heavy the handle is: a heavier one glides further.')
    slider('Friction', 'bfr', 'How much the surface slows the handle: low, it glides for a long time; high, it stops soon.')
    slider('Bounciness', 'bbo', 'How much speed it keeps when it hits an edge: 0 stops dead, 1 bounces back as fast.')
  elseif cur_k == 'spring' then
    slider('Weight', 'bw', 'How heavy the handle is: a heavier one is slower to move and to come back.')
    slider('Stiffness', 'bk', 'How hard the spring pulls it back to the default.')
    slider('Damping', 'bd', 'How quickly the swinging dies out: low, it overshoots and wobbles; high, it creeps back.')
    slider('Stretchiness', 'bst', 'How elastic the hold on the pointer is: 0, the handle sticks to the pointer; high, it trails behind it and swings.')
  end
end

PERF_XY_PADS = { { 'basic', 'Basic' }, { 'pairs', 'Opposite pairs' }, { 'corners', 'Corners' } }          -- the kinds of pad

function perf_xy_options(c, multi)
  local pm = c.params
  -- 1. the pad: its type, its color and what it shows
  frame_begin('Pad')
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, 'Type')
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, 160)
  local curp = 'Basic'
  for _, o in ipairs(PERF_XY_PADS) do if o[1] == (pm.pad or 'basic') then curp = o[2] end end
  if ig.BeginCombo(ctx, '##xypad', curp) then
    for _, o in ipairs(PERF_XY_PADS) do
      if ig.Selectable(ctx, o[2], o[1] == (pm.pad or 'basic')) then pm.pad = o[1]; perf_save('Change a control') end
    end
    ig.EndCombo(ctx)
  end
  local rv, v = ig.Checkbox(ctx, 'Color of the rack', pm.color == nil)
  if rv then
    if v then pm.color = nil else pm.color = 0x6FB4FF end
    perf_save('Change a control')
  end
  if pm.color then
    ig.SameLine(ctx)
    local rvk, col = ig.ColorEdit3(ctx, '##xycol', pm.color, ig.ColorEditFlags_NoInputs())
    if rvk then pm.color = col; perf_save('Change a control') end
  end
  if (pm.pad or 'basic') == 'corners' then
    ig.AlignTextToFramePadding(ctx)
    ig.Text(ctx, 'Fall-off')
    ig.SameLine(ctx)
    ig.SetNextItemWidth(ctx, 160)
    local rvf, fv = ig.SliderDouble(ctx, '##xyfall', perf_xy_fall(pm), 0.25, 4, '%.2f')
    if rvf then pm.fall = fv end
    if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('Change a control') end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, '1: straight (halfway to a corner = half way up). Below 1 a parameter rises sooner, above 1 later.\nThe curve is drawn in the square below.') end
  end
  ig.Spacing(ctx)
  ig.TextDisabled(ctx, 'Show on the pad')
  rv, v = ig.Checkbox(ctx, 'The names along the axes', pm.show_name == true)
  if rv then pm.show_name = v; perf_save('Change a control') end
  rv, v = ig.Checkbox(ctx, 'The values with the names', pm.show_value == true)
  if rv then pm.show_value = v; perf_save('Change a control') end
  rv, v = ig.Checkbox(ctx, 'The marks (the default, on the tracks and the pad)', pm.marks == true)
  if rv then pm.marks = v; perf_save('Change a control') end
  rv, v = ig.Checkbox(ctx, 'The grid on the pad', pm.grid == true)
  if rv then pm.grid = v; perf_save('Change a control') end
  frame_end()
  -- 2. the two parameters, then 3. the axes
  if not multi then
    ig.Spacing(ctx)
    perf_xy_params_box(c)
    if section_header('Behaviour', true, true) then perf_xy_behaviour_options(c) end
    if section_header('MIDI', false, true) then perf_midi_pad_options(c) end
    local ptype = pm.pad or 'basic'
    for _, a in ipairs(PERF_XY_ORDER[ptype] or PERF_XY_ORDER.basic) do
      local title = PERF_XY_NAMES[ptype][a]
      if ptype == 'basic' then title = (a == 'x') and 'X axis (horizontal)' or 'Y axis (vertical)'
      elseif ptype == 'corners' then title = title:sub(1, 1):upper() .. title:sub(2) end
      if section_header(title, ptype == 'basic', true) then perf_xy_axis_options(c, a) end
    end
    section_close()
  end
end

-- An XY pad that is not shown (on another page, outside the grid, the panel closed) goes on moving: a handle with inertia glides
-- on, one with a spring returns to its rest place, and the parameters follow. Called every frame.
function perf_tick_hidden()
  if PERF_PROP_DIRTY and not ig.IsMouseDown(ctx, 0) then PERF_PROP_DIRTY = false; perf_save('Change a control') end   -- (a property turned in design mode: saved when let go)
  for _, c in ipairs(PERF_CTLS) do
    if c.type == 'xy' then
      local st = PERF_MM[c.id .. ':xy']
      if st and st.mov and (st.drawn or 0) < FRAME - 1 then perf_xy(c, nil, 0, 0, 200, 200, 0xFFFFFFFF, 'tick', 0, false) end
    end
  end
end

-- The XY pad's physics as properties a control can show or turn (FOH-Mate > Controls in the parameter link window): the key in the
-- pad's settings, its name, where it applies, its range (lo, hi), its default, a tip. In Show mode a turn is only for now (pm.rt,
-- not saved: the panel comes back with the values set in design mode); in design mode (Alt held) it changes the saved value.
PERF_PROPS = {
  { 'bw', 'Weight', { inertia = true, spring = true }, 0, 1, 0.2 },
  { 'bfr', 'Friction', { inertia = true }, 0, 1, 0.35 },
  { 'bbo', 'Bounciness', { inertia = true }, 0, 1, 0.4 },
  { 'bk', 'Stiffness', { spring = true }, 0, 1, 0.5 },
  { 'bd', 'Damping', { spring = true }, 0, 1, 0.68 },
  { 'bst', 'Stretchiness', { spring = true }, 0, 1, 0 },
  { 'fall', 'Fall-off', { corners = true }, 0.25, 4, 1 },
}

function perf_prop_info(key) for _, p in ipairs(PERF_PROPS) do if p[1] == key then return p end end end

-- the properties of an XY pad that apply to how it is set now
function perf_props_of(tc)
  local out = {}
  local bh = tc.params.behav or 'basic'
  for _, p in ipairs(PERF_PROPS) do
    if p[3][bh] or (p[3].corners and tc.params.pad == 'corners') then out[#out + 1] = p end
  end
  return out
end

-- the property a control (encoder, slider, value box) is linked to (pm.psrc: the pad's id, pm.pkey): { norm, def, text, name, apply } or nil
function perf_prop(c)
  local pm = c.params
  local tc = pm.psrc and perf_find(pm.psrc)
  local info = pm.pkey and perf_prop_info(pm.pkey)
  if not tc or tc.type ~= 'xy' or not info then return nil end
  local tp, key, lo, hi = tc.params, info[1], info[4], info[5]
  local v = tp.rt and tp.rt[key]
  if v == nil then v = tp[key] end
  if v == nil then v = info[6] end
  return { norm = clamp((v - lo) / (hi - lo), 0, 1), def = (info[6] - lo) / (hi - lo), text = ('%.2f'):format(v),
           name = info[2] .. ' (XY pad ' .. tc.id .. ')',
           apply = function(n)
             local nv = lo + clamp(n, 0, 1) * (hi - lo)
             if S.design then tp[key] = nv; if tp.rt then tp.rt[key] = nil end; PERF_PROP_DIRTY = true
             else tp.rt = tp.rt or {}; tp.rt[key] = nv end
           end }
end
