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
  if A.norm ~= mm.norm or FRAME - (mm.f_txt or -99) >= 30 then
    local _, txt = reaper.TrackFX_GetFormattedParamValue(tr, fxi, pm.idx)
    mm.vtxt, mm.norm, mm.f_txt = param_vtext(txt, A.norm, pm.pname, tr, fxi), A.norm, FRAME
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
function perf_xy_track(c, A, vertical, sl, cl, s)
  local pm = c.params
  local function wp(v) return perf_xy_warp(A, v) end
  local o = { body = cl.body, col = cl.col, ptr = cl.ptr, s = s, static = true, slim = true, dot = true, show = nil, flip = vertical,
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
  draw_slider('xyt' .. c.id .. (vertical and 'y' or 'x'), { x = sl.x, y = sl.y, w = sl.w, h = sl.h, vertical = vertical }, norm, o)
end

-- the XY pad, drawn in the area (x, y, w, h); the same call as the other controls of the panel
function perf_xy(c, dl, x, y, w, h, ink, design, sel_col, selected)
  local pm = c.params
  local X, Y = perf_xy_axis(c, 'x'), perf_xy_axis(c, 'y')
  local st = PERF_MM[c.id .. ':xy']
  if not st then st = {}; PERF_MM[c.id .. ':xy'] = st end
  local grey = (ink & 0xFFFFFF00)
  local function colors(A, other)
    local base = pm.color and ((pm.color << 8) | 0xFF)
    if not base and A.live then base = param_row_color(fx_color(A.tr, A.pm.fx, track_color(A.tr)), A.r) end
    if not base and other and other.live then base = param_row_color(fx_color(other.tr, other.pm.fx, track_color(other.tr)), other.r) end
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
    if X.live and X.pm.ret and X.def_pos then perf_xy_apply(X, X.def_pos) end
    if Y.live and Y.pm.ret and Y.def_pos then perf_xy_apply(Y, Y.def_pos) end
  end

  -- the pointer on the pad
  local hov = false
  local hot_fx = (X.live and X.pm.fx) or (Y.live and Y.pm.fx)
  if (X.live or Y.live) and not design then
    ig.SetCursorScreenPos(ctx, px, py)
    ig.InvisibleButton(ctx, '##xy' .. c.id, side, side)
    hov = ig.IsItemHovered(ctx)
    if ig.IsItemActivated(ctx) then
      st.ux = X.live and perf_xy_warp(X, X.cpos) or 0.5
      st.uy = Y.live and perf_xy_warp(Y, Y.cpos) or 0.5
      st.moved = false
    end
    if hov and ig.IsMouseDoubleClicked(ctx, 0) then                -- the defaults
      if X.live and X.def_pos then perf_xy_apply(X, X.def_pos) end
      if Y.live and Y.def_pos then perf_xy_apply(Y, Y.def_pos) end
    elseif ig.IsItemActive(ctx) then
      local mx, my = ig.GetMousePos(ctx)
      if has_mod('shift') then                                      -- finer, from where it is
        local dx, dy = ig.GetMouseDelta(ctx)
        st.ux, st.uy = st.ux + dx / side * 0.25, st.uy - dy / side * 0.25
      else
        st.ux, st.uy = (mx - px) / side, 1 - (my - py) / side
      end
      st.ux, st.uy = clamp(st.ux, 0, 1), clamp(st.uy, 0, 1)
      if X.live then perf_xy_apply(X, perf_xy_unwarp(X, st.ux)) end
      if Y.live then perf_xy_apply(Y, perf_xy_unwarp(Y, st.uy)) end
      st.moved = true
    end
    if ig.IsItemDeactivated(ctx) and mod_down('alt') then st.latched = true      -- (waits for the key)
    elseif ig.IsItemDeactivated(ctx) then                          -- let go: an axis that goes back to its default does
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
  if X.live and Y.live and pm.color == nil and X.pm.tr ~= Y.pm.tr and ig.DrawList_AddRectFilledMultiColor then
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
  if pm.show_name then
    local function label(A)
      return (A.pm.caption and A.pm.caption ~= '') and A.pm.caption
             or (A.live and A.pm.pname) or (A.pm.tr and 'Parameter missing' or 'No parameter')
    end
    local ncol = grey | 0x70
    -- (the value, when asked for, is under the name)
    local ty = fit_text(label(Y), side - 12)
    ig.DrawList_AddText(dl, px + 6, py + 5, ncol, ty)
    if pm.show_value and Y.live then ig.DrawList_AddText(dl, px + 6, py + 5 + lh, ncol, fit_text(Y.vtxt, side - 12)) end
    local tx = fit_text(label(X), side - 12)
    local xy0 = py + side - 5 - lh * ((pm.show_value and X.live) and 2 or 1)
    ig.DrawList_AddText(dl, px + side - 6 - ig.CalcTextSize(ctx, tx), xy0, ncol, tx)
    if pm.show_value and X.live then
      local vt = fit_text(X.vtxt, side - 12)
      ig.DrawList_AddText(dl, px + side - 6 - ig.CalcTextSize(ctx, vt), xy0 + lh, ncol, vt)
    end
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
    if S.daylight then
      ig.DrawList_AddCircleFilled(dl, vx, vy, 2.6 * s + 0.6, ENC_POS_COL_DAY, 0)
      ig.DrawList_AddCircle(dl, vx, vy, 2.6 * s + 0.6, ENC_POS_EDGE_DAY, 0, 1)
    else
      ig.DrawList_AddCircleFilled(dl, vx, vy, 2.6 * s + 0.6, ENC_POS_COL, 0)
    end
  end

  -- the tracks
  perf_xy_track(c, Y, true, ytr, cly, s)
  perf_xy_track(c, X, false, xtr, clx, s)
end

PERF_DRAW.xy = perf_xy

---------------------------------------------------------------- inspector

PERF_XY_KINDS = { { nil, 'Automatic' }, { 'knob', 'Encoder' }, { 'band', 'Width band' }, { 'qband', 'Q band' }, { 'pan', 'Pan' } }
CINSP_PX, CINSP_PY = {}, {}

-- the two parameters, at the top of the inspector: a square (the pad) with the Y parameter's chain centered on its left and
-- the X parameter's centered below it (a chain that is hooked unlinks, one that is apart chooses a parameter); the names sit
-- in the square the way they sit on the pad
function perf_xy_params_box(c)
  local W = ig.GetContentRegionAvail(ctx)
  local sz = math.floor(ig.GetFrameHeight(ctx))
  local bw = sz + 4
  local sq = clamp(math.floor(W - bw - 12), 80, 150)
  local x0, y0 = ig.GetCursorScreenPos(ctx)
  local sx = x0 + bw + 4
  local dl = ig.GetWindowDrawList(ctx)
  local lh = ig.GetTextLineHeight(ctx)
  local ink = ig.GetStyleColor(ctx, ig.Col_Text())
  ig.DrawList_AddRect(dl, sx, y0, sx + sq, y0 + sq, (ink & 0xFFFFFF00) | 0x60, 4, 0, 1)
  local function name_of(ax)
    local p = ax.params
    if p.tr and not perf_link_text(p) then return (p.pname or '?') .. ' (gone)', 0xFF6060FF end
    if p.tr then return (p.caption and p.caption ~= '' and p.caption) or p.pname or '?', (ink & 0xFFFFFF00) | 0xB0 end
    return 'none yet', (ink & 0xFFFFFF00) | 0x60
  end
  local ay, ax_ = perf_axis(c, 'y'), perf_axis(c, 'x')
  local ny, cy = name_of(ay)
  local nx, cx = name_of(ax_)
  ig.DrawList_PushClipRect(dl, sx + 2, y0 + 2, sx + sq - 2, y0 + sq - 2, true)
  ig.DrawList_AddText(dl, sx + 6, y0 + 5, cy, fit_text(ny, sq - 12))
  local tx = fit_text(nx, sq - 12)
  ig.DrawList_AddText(dl, sx + sq - 6 - ig.CalcTextSize(ctx, tx), y0 + sq - 5 - lh, cx, tx)
  ig.DrawList_PopClipRect(dl)
  local function link(ax, id, axis, px, py)
    local p = ax.params
    ig.SetCursorScreenPos(ctx, px, py)
    if chain_button('##' .. id, p.tr ~= nil, sz, p.tr and ('Unlink the %s parameter'):format(axis) or ('Choose the %s parameter...'):format(axis)) then
      if p.tr then
        p.tr, p.fx, p.idx, p.pname, p.row = nil, nil, nil, nil, nil
        perf_save('Unlink a control')
      else perf_open_cpick(ax) end
    end
  end
  link(ay, 'xylink', 'Y', x0 + 2, y0 + sq / 2 - sz / 2)
  link(ax_, 'xylinkx', 'X', sx + sq / 2 - sz / 2, y0 + sq + 4)
  ig.SetCursorScreenPos(ctx, x0, y0)
  ig.Dummy(ctx, W, sq + 4 + sz + 2)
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
  elseif not pm.tr then
    ig.TextDisabled(ctx, 'No parameter linked yet (use its button above).')
  end
  frame_begin('Name and control')
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, 'Name')
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, -1)
  local rvc, cap = ig.InputTextWithHint(ctx, '##xycap', 'the parameter\'s name when empty', pm.caption or '')
  if rvc then pm.caption = (cap ~= '') and cap or nil; perf_save('Change a control') end
  if txt then
    ig.AlignTextToFramePadding(ctx)
    ig.Text(ctx, 'Control')
    ig.SameLine(ctx)
    ig.SetNextItemWidth(ctx, -1)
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
      draw_param_row_settings(a == 'x' and CINSP_PX or CINSP_PY, tr, fxi, { guid = pm.fx, idx = pm.idx, name = pm.pname }, row, k,
                              { update = pm.upd, find = function() return pm.row end, control = true, level = 2, flat = true,
                                before_default = function()
                                  local _, v = reaper.TrackFX_GetFormattedParamValue(tr, fxi, pm.idx)
                                  ig.TextDisabled(ctx, ('Value now: %s'):format(v or ''))
                                end,
                                after_default = function()
                                  if row.def ~= nil then
                                    local rv, v = ig.Checkbox(ctx, 'Center the default on the pad (stretches each half)', pm.cen == true)
                                    if rv then pm.cen = v; perf_save('Change a control') end
                                    rv, v = ig.Checkbox(ctx, 'Go back to the default when released', pm.ret == true)
                                    if rv then pm.ret = v; perf_save('Change a control') end
                                  else
                                    ig.TextDisabled(ctx, 'Set a default value to get the options that center it and go back to it.')
                                  end
                                end })
    end
  end
  ig.PopID(ctx)
end

-- design mode, right-click: the current value of an axis (or both) becomes its default. Returns true when it did.
function perf_xy_set_default(c, a)
  local ax = perf_axis(c, a)
  local pm = ax.params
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
PERF_XY_PADS = { { 'basic', 'Basic' } }          -- the kinds of pad (more to come)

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
    if section_header('X axis (horizontal)', true, true) then perf_xy_axis_options(c, 'x') end
    if section_header('Y axis (vertical)', true, true) then perf_xy_axis_options(c, 'y') end
    section_close()
  end
end
