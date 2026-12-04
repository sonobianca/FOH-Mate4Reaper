-- FOHMate/window.lua: the Racks window and Settings window.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT

---------------------------------------------------------------- window

-- carries out the drag and drop requests collected while drawing
function apply_pending()
  if #pending_ops > 0 then
    local ops = pending_ops
    pending_ops = {}
    with_undo('Rack: move/copy FX', function()
      for _, op in ipairs(ops) do
        local g, s = op.payload:match('^(.-)|(%d+)$')
        local src_tr = g and rack_by_guid(g)
        local src = tonumber(s)
        if src_tr and src and valid(op.dst_tr) then
          local moved_guid = reaper.TrackFX_GetFXGUID(src_tr, src)
          local landed
          if src_tr == op.dst_tr then
            if has_mod(COPY_MOD) then
              reaper.TrackFX_CopyToTrack(src_tr, src, op.dst_tr, op.dst, false)
              landed = reaper.TrackFX_GetFXGUID(op.dst_tr, op.dst)
            else
              move_fx(src_tr, src, op.dst)
              landed = moved_guid
            end
          elseif has_mod(MOVE_MOD) then
            reaper.TrackFX_CopyToTrack(src_tr, src, op.dst_tr, op.dst, true)
            landed = reaper.TrackFX_GetFXGUID(op.dst_tr, op.dst)
          else
            reaper.TrackFX_CopyToTrack(src_tr, src, op.dst_tr, op.dst, false)
            landed = reaper.TrackFX_GetFXGUID(op.dst_tr, op.dst)
          end
          -- the FX takes the width of its new place (mono/stereo version)
          if landed then
            fit_new_fx(op.dst_tr, landed)
            params_relink(op.dst_tr, landed)   -- a new instance takes back the rows of a deleted one
          end
        end
      end
    end)
  end

  if #pending_racks > 0 then
    local rr = pending_racks
    pending_racks = {}
    for _, r in ipairs(rr) do
      local src = rack_by_guid(r.src)
      if src and valid(r.dst) then
        if r.copy then
          -- duplicate, then put the copy where it was dropped (right after the original when dropped on itself)
          with_undo('Rack: duplicate by drag', function()
            local new = duplicate_rack(src)
            if new and r.dst ~= src then reorder_rack(new, r.dst) end
          end)
        else
          reorder_rack(src, r.dst)
        end
      end
    end
  end
end

-- the color picker and the confirmation dialog
function draw_dialogs()
  if picker.open then
    ig.OpenPopup(ctx, 'Color##picker')
    picker.open = false
  end
  if ig.BeginPopup(ctx, 'Color##picker') then
    if picker.kind == 'default' then
      ig.Text(ctx, 'Default rack color')
    elseif picker.kind == 'param' or picker.kind == 'fx' then
      ig.Text(ctx, picker.title or 'Parameter color')
    elseif picker.trs and #picker.trs > 1 then
      ig.Text(ctx, ('Color for the %d selected racks'):format(#picker.trs))
    else
      ig.Text(ctx, 'Rack color')
    end
    local rv, new = ig.ColorPicker3(ctx, '##cp', picker.rgb)
    if rv then
      picker.rgb = new
      local r, g, b = (new >> 16) & 255, (new >> 8) & 255, new & 255
      if picker.kind == 'rack' then
        for _, t in ipairs(picker.trs or {}) do
          if valid(t) then set_track_rgb(t, r, g, b) end
        end
      elseif picker.kind == 'param' then
        if valid(picker.tr) then params_set_color(picker.tr, picker.rows, new) end
      elseif picker.kind == 'fx' then
        if valid(picker.tr) then fxcol_set(picker.tr, picker.guid, new) end
      else
        S.default_rgb = new
        save_setting('defcolor', new)
      end
    end
    if picker.kind == 'param' then                       -- back to the FX's color (shifted for a group)
      if ig.Button(ctx, 'Automatic', 80, 0) and valid(picker.tr) then params_set_color(picker.tr, picker.rows, nil) end
      hint_hovered('The FX\'s color again (a group of parameters, like an EQ band, gets it slightly shifted)')
      ig.SameLine(ctx)
    elseif picker.kind == 'fx' then                      -- back to the rack's color
      if ig.Button(ctx, 'Automatic', 80, 0) and valid(picker.tr) then
        fxcol_set(picker.tr, picker.guid, nil)
        picker.rgb = track_color(picker.tr) >> 8
      end
      hint_hovered('The rack\'s color again')
      ig.SameLine(ctx)
    end
    if ig.Button(ctx, 'Close', 80, 0) then ig.CloseCurrentPopup(ctx) end
    ig.EndPopup(ctx)
  end

  local wx, wy = ig.GetWindowPos(ctx)
  local ww, wh = ig.GetWindowSize(ctx)
  MAIN_CENTER, MAIN_DOCKED = { wx + ww / 2, wy + wh / 2 }, ig.IsWindowDocked(ctx)
  draw_confirm('main')
end

-- the "Please confirm" box, drawn inside the window that asked for it (host)
function draw_confirm(host)
  if confirm and confirm.host == host then
    if confirm_open then
      ig.OpenPopup(ctx, 'Please confirm')
      confirm_open = false
    end
    local cx, cy
    if confirm.over_main and MAIN_CENTER then
      cx, cy = MAIN_CENTER[1], MAIN_CENTER[2]
    else
      local wx, wy = ig.GetWindowPos(ctx)
      local ww, wh = ig.GetWindowSize(ctx)
      cx, cy = wx + ww / 2, wy + wh / 2
    end
    ig.SetNextWindowPos(ctx, cx, cy, ig.Cond_Appearing(), 0.5, 0.5)
    local shown = ig.BeginPopupModal(ctx, 'Please confirm', nil, ig.WindowFlags_AlwaysAutoResize())
    if shown then
      type_text(confirm.text)
      if confirm.id then
        local label = (confirm.id == 'new_fx') and "Don't ask again (Latency > Ask to scan new FX)"
                      or "Don't show this again"
        local _, v = ig.Checkbox(ctx, label, confirm.dont_show)
        confirm.dont_show = v
        if ig.IsItemHovered(ctx) then
          ig.SetTooltip(ctx, 'From now on this is answered "' .. confirm.label .. '" without asking.\n'
                          .. 'Settings > Reset warning popups brings it back.')
        end
      end
      ig.Separator(ctx)
      local alts = confirm.alt and (confirm.alt.label and { confirm.alt } or confirm.alt) or {}   -- one other answer, or a list of them
      local bw = #alts > 0 and 150 or 110
      local yes = ig.Button(ctx, confirm.label, bw, 0)
      local alt
      for k, al in ipairs(alts) do
        ig.SameLine(ctx)
        if ig.Button(ctx, al.label .. '##calt' .. k, bw, 0) then alt = al end
      end
      ig.SameLine(ctx)
      local no = ig.Button(ctx, 'Cancel', bw, 0)
      if yes or alt then
        local f = alt and alt.fn or confirm.yes
        if confirm.dont_show then hide_popup(confirm.id) end
        confirm = nil
        ig.CloseCurrentPopup(ctx)
        later[#later + 1] = function() f(); last_scan = -math.huge end   -- after the frame
      elseif no then
        confirm = nil
        ig.CloseCurrentPopup(ctx)
      end
      ig.EndPopup(ctx)
    elseif not confirm_open then
      confirm = nil      -- closed some other way (Escape): treat as Cancel
    end
  end
end

-- a horizontal gauge with a label on it; frac = nil means "not available"
function draw_gauge(dl, id, x, y, w, h, frac, label, tip)
  ig.DrawList_AddRectFilled(dl, x, y, x + w, y + h, T.meter_bg, ROUNDING)
  if frac and frac > 0 then
    local col = (frac < 0.6) and 0x40C060FF or ((frac < 0.85) and 0xE0C040FF or 0xE04040FF)
    ig.DrawList_AddRectFilled(dl, x, y, x + math.max(2, w * frac), y + h, col, ROUNDING)
  end
  ig.DrawList_AddRect(dl, x, y, x + w, y + h, T.bar_border, ROUNDING, 0, 1)
  local tw = ig.CalcTextSize(ctx, label)
  local lh = ig.GetTextLineHeight(ctx)
  ig.DrawList_AddText(dl, x + (w - tw) / 2, y + (h - lh) / 2, T.gauge_text, label)
  ig.SetCursorScreenPos(ctx, x, y)
  ig.InvisibleButton(ctx, id, w, h)
  if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, tip) end
end

-- status bar: same size, border and color as the top bar
function draw_status_bar(dl, x, y, w, h, M, nracks, nfx, nparams)
  ig.DrawList_AddRect(dl, x, y, x + w, y + h, T.bar_border, ROUNDING, 0, 1)
  local gw = 140
  local gy = y + (h - M.fh) / 2
  local gx = x + 8
  draw_midi_leds(dl, gx, y + 3, 10, h - 6)               -- the MIDI activity LEDs: in (green), out (orange)
  gx = gx + 10 + 8

  local cpu_label = STATS.cpu and ('CPU %d%%'):format(math.floor(STATS.cpu + 0.5)) or 'CPU n/a'
  draw_gauge(dl, 'g_cpu', gx, gy, gw, M.fh, STATS.cpu and STATS.cpu / 100 or nil, cpu_label,
    STATS.cpu and 'REAPER process CPU, as a share of all cores'
              or 'Not available on this system')
  gx = gx + gw + 10

  local ram_label = STATS.ram_pct and ('RAM %d%%'):format(math.floor(STATS.ram_pct + 0.5)) or 'RAM n/a'
  local ram_tip = 'Not available on this system'
  if STATS.ram_mb then
    ram_tip = ('REAPER memory: %d MB'):format(math.floor(STATS.ram_mb + 0.5))
    if STATS.memtotal then ram_tip = ram_tip .. ('\nof %.1f GB installed'):format(STATS.memtotal / 1073741824) end
  end
  draw_gauge(dl, 'g_ram', gx, gy, gw, M.fh, STATS.ram_pct and STATS.ram_pct / 100 or nil, ram_label, ram_tip)
  gx = gx + gw + 14

  -- latency: "Latency: in [33] ms  -  out [11] ms", the numbers in gauge-style boxes
  local ty = y + (h - M.tlh) / 2
  local function label(s)
    ig.SetCursorScreenPos(ctx, gx, ty)
    ig.Text(ctx, s)
    gx = gx + ig.CalcTextSize(ctx, s) + 6
  end
  if STATS.lat_in and STATS.lat_out then
    local bw = ig.CalcTextSize(ctx, '0000') + 16
    label('Latency: in')
    draw_gauge(dl, 'g_lat_in', gx, gy, bw, M.fh, nil, ('%i'):format(STATS.lat_in), STATS.latency_tip)
    gx = gx + bw + 6
    label('ms  -  out')
    draw_gauge(dl, 'g_lat_out', gx, gy, bw, M.fh, nil, ('%i'):format(STATS.lat_out), STATS.latency_tip)
    gx = gx + bw + 6
    label('ms')
  else
    label('Latency: n/a')
  end


  -- latency watchdog
  gx = gx + 10
  local la, left = alerts_state()
  local wtxt, wcol
  if la == 'on' and lat_over_racks > 0 then
    if flash_on(reaper.time_precise()) then
      wtxt, wcol = ('!! %d rack(s) over the latency limit'):format(lat_over_racks), ALERT_RED
    else
      wtxt = ''
    end
  elseif la == 'silenced' then
    wtxt = ('Latency alerts silenced (%d min)'):format(math.ceil(left / 60))
  elseif la == 'off' then
    wtxt = 'Latency alerts off'
  end
  local nowp = reaper.time_precise()
  if SCAN.last and nowp - SCAN.last_t < 8 then
    wtxt, wcol = SCAN.last, nil
  elseif SHOWOFF_MSG and nowp - SHOWOFF_MSG.t < 8 then
    wtxt, wcol = SHOWOFF_MSG.text, nil
  end
  local ww = 0
  if wtxt then
    local full = ('!! %d rack(s) over the latency limit'):format(math.max(lat_over_racks, 1))
    ww = math.max(ig.CalcTextSize(ctx, wtxt), la == 'on' and ig.CalcTextSize(ctx, full) or 0)
    if wtxt ~= '' then
      if wcol then
        ig.DrawList_AddText(dl, gx, ty, wcol, wtxt)
      else
        ig.SetCursorScreenPos(ctx, gx, ty)
        ig.TextDisabled(ctx, wtxt)
      end
    end
    if mouse_in(gx, y, gx + ww, y + h) and ig.IsWindowHovered(ctx, ig.HoveredFlags_ChildWindows()) then
      ig.SetTooltip(ctx, ('Latency limit: %d samples (Options > Settings...)\nSilence or switch alerts off in the Options menu.'):format(LAT_LIMIT))
    end
    gx = gx + ww
  end

  -- rack and FX counts, bottom right
  local counts = ('%d rack(s)  |  %d FX'):format(nracks or 0, nfx or 0)
  if nparams then counts = counts .. '  |  ' .. nparams end
  local cw = ig.CalcTextSize(ctx, counts)
  local cx = x + w - cw - 10
  if cx > gx + 12 then
    ig.SetCursorScreenPos(ctx, cx, ty)
    ig.TextDisabled(ctx, counts)
  end
end

-- The one gap between racks (sideways and down) and between the top bar and the
-- first row: the room the latency alert tag needs (it is centered on a rack's top
-- edge, so its top half sits in the gap above) plus Settings > Space between racks.
function rack_gap()
  return RACK_SPACE + math.max(GLOW_M, math.ceil((ig.GetTextLineHeight(ctx) + 2) / 2) + 1)
end

-- empty space: a click deselects the racks, a double-click offers a new rack
function empty_space_click(rects, limit)
  if ig.IsWindowHovered(ctx) then
    local mx, my = ig.GetMousePos(ctx)
    local over_rack = false
    for _, r in ipairs(rects) do
      if mx >= r[1] and mx <= r[3] and my >= r[2] and my <= r[4] then over_rack = true; break end
    end
    if not over_rack and mx < limit then
      if ig.IsMouseClicked(ctx, 0) then deselect_racks() end
      if ig.IsMouseDoubleClicked(ctx, 0) and not is_locked() then
        request_confirm('Create a new rack?', create_rack, 'Create', 'new_rack')
      end
    end
  end
end

-- the scrolling part: every rack, tiled
function draw_rack_area(infos, M, dt, now, avail)
  local x_left, y_top = ig.GetCursorScreenPos(ctx)
  local limit = x_left + avail                       -- the scrollbar starts here
  local wx = x_left + GLOW_M                         -- room around the racks for the selection glow
  local gap = rack_gap()
  local y = y_top + gap                              -- the area starts right under the top bar
  local rects = {}
  local grid_x, last_row_y, last_row_h, grid_cols_n = wx, y, 0, 1

  if #infos == 0 then
    ig.SetCursorScreenPos(ctx, wx, y)
    ig.Text(ctx, ('No tracks named "%s ..." found. Double-click here or use + to create a rack.'):format(PREFIX))
  else
    -- each row is as tall as its tallest rack
    local cols = math.max(1, math.floor((avail - 2 * GLOW_M + gap) / (RACK_W + gap)))
    local i = 1
    while i <= #infos do
      local row_h = 0
      for c = 0, cols - 1 do
        local inf = infos[i + c]
        if inf then row_h = math.max(row_h, inf.nat) end
      end
      -- the grid is centered as a whole: every row starts at the same left edge,
      -- so a shorter last row stays aligned with the row above it
      local grid_cols = math.min(cols, #infos)
      local grid_w = grid_cols * RACK_W + (grid_cols - 1) * gap
      local row_x = math.max(wx, x_left + math.floor((avail - grid_w) / 2))
      grid_x, last_row_y, last_row_h, grid_cols_n = row_x, y, row_h, cols
      for c = 0, cols - 1 do
        local inf = infos[i + c]
        if inf then
          local x = row_x + c * (RACK_W + gap)
          draw_rack(inf, x, y, row_h, M, dt, now)
          rects[#rects + 1] = { x, y, x + RACK_W, y + row_h }
        end
      end
      y = y + row_h + gap
      i = i + cols
    end
    y = y - gap
  end

  empty_space_click(rects, limit)

  -- a rack dropped in the empty space around or below the racks goes to the last position
  if drag_prev_rack and not is_locked() and #infos > 0 then
    local last = infos[#infos].tr
    local src = rack_by_guid(drag_prev_rack)
    local area_x, area_y = ig.GetWindowPos(ctx)
    local _, area_h = ig.GetWindowSize(ctx)
    local mx, my = ig.GetMousePos(ctx)
    local in_area = mx >= area_x and mx < limit and my >= area_y and my <= area_y + area_h
    local over_rack = false
    for _, r in ipairs(rects) do
      if mx >= r[1] and mx <= r[3] and my >= r[2] and my <= r[4] then over_rack = true; break end
    end
    local copying = has_mod(COPY_MOD)
    if src and (src ~= last or copying) and in_area and not over_rack then
      -- show the free cell the rack would land in
      local used = (#infos - 1) % grid_cols_n + 1
      local sx, sy
      if used < grid_cols_n then
        sx, sy = grid_x + used * (RACK_W + gap), last_row_y
      else
        sx, sy = grid_x, last_row_y + last_row_h + gap
      end
      local gdl = ig.GetWindowDrawList(ctx)
      ig.DrawList_AddRectFilled(gdl, sx, sy, sx + RACK_W, sy + last_row_h, (T.glow & 0xFFFFFF00) | 0x28, ROUNDING + 2)
      ig.DrawList_AddRect(gdl, sx, sy, sx + RACK_W, sy + last_row_h, (T.glow & 0xFFFFFF00) | 0xC0, ROUNDING + 2, 0, 3)
      if ig.IsMouseReleased(ctx, 0) then
        pending_racks[#pending_racks + 1] = { src = drag_prev_rack, dst = last, copy = copying }
      end
    end
  end

  -- extend the scrollable area to the bottom of the last row
  ig.SetCursorScreenPos(ctx, wx, y)
  ig.Dummy(ctx, 1, GLOW_M + 2)
end

-- Quick access mode: a column under a rack, scrolling on its own. The rows will be the
-- rack's parameters; for now it holds the "+" row and, for testing, placeholder rows.
-- Where you are in the column shows twice: the rows fade out at an edge while there is
-- more beyond it, and a slim bar marks the position.
-- The band at the top widens the column over its neighbours (e = how far, 0 .. 1): the rows
-- then flow in several columns, top to bottom, that scroll sideways. Folded again, it is one
-- column that scrolls up and down, showing the row that was touched last.
function draw_perf_column(inf, x, y, w, h, M, ps, e)
  local tr = inf.tr
  local guid = reaper.GetTrackGUID(tr)
  -- the parameter window (inspector) just selected a parameter: when it is a row of this rack and the
  -- rack is out of view, the window scrolls sideways to bring the rack into view (once)
  local focus = PARAM_PICK and PARAM_PICK.focus
  local focus_k
  if focus then
    for k, r in ipairs(params_read(tr)) do
      if r.guid == focus.guid and r.idx == focus.idx then focus_k = k; break end
    end
    if focus_k and not focus.hdone then
      focus.hdone = true
      local wxp = ig.GetWindowPos(ctx)
      local wwp = ig.GetWindowSize(ctx)
      if x < wxp or x + w > wxp + wwp then ig.SetScrollX(ctx, ig.GetScrollX(ctx) + (x - wxp) - (wwp - w) / 2) end
    end
  end
  local c = rack_colors(track_color(tr), inf.bypassed)
  -- a widened column sits over its neighbours, so it is drawn inside a window of its own with an
  -- opaque background: drawn straight on the area it would lie underneath their windows
  local outer = false
  if e > 0 then
    ig.SetCursorScreenPos(ctx, x, y)
    ig.PushStyleColor(ctx, ig.Col_ChildBg(), c.bg)
    ig.PushStyleVar(ctx, ig.StyleVar_ChildRounding(), ROUNDING + 2)
    outer = true
    begin_child('wide' .. guid, w, h, ig.WindowFlags_NoScrollbar() | ig.WindowFlags_NoScrollWithMouse())
    ig.PopStyleVar(ctx)
    ig.PopStyleColor(ctx)
  end
  local pdl = ig.GetWindowDrawList(ctx)
  local ins = outer and 1 or 0                             -- the border stays inside that window
  ig.DrawList_AddRectFilled(pdl, x, y, x + w, y + h, c.bg, ROUNDING + 2)
  ig.DrawList_AddRect(pdl, x + ins, y + ins, x + w - ins, y + h - ins, c.border, ROUNDING + 2, 0, 2)

  -- the band at the top, like the handle under the FX section: two small triangles, back to
  -- back to widen, face to face to fold back. The whole width is the button.
  local bh = HANDLE_H + PAD
  ig.PushID(ctx, guid)
  local menu_w = is_locked() and 0 or 18                 -- Edit mode: the "..." menu takes the right corner
  ig.SetCursorScreenPos(ctx, x + 2, y + 2)
  if not ps.open then ps.pin = false end                 -- a pin only holds a widened section
  if ig.InvisibleButton(ctx, 'widen', w - 4 - menu_w, bh - 2) then
    ps.open = not ps.open
    ps.pin = false                                       -- clicked: the pin is gone
    PERF_ACT = reaper.time_precise()
    if ps.open then
      for g, o in pairs(PERF_PARAMS) do if g ~= guid then o.open = false end end   -- one at a time
      for _, f in pairs(PERF_FOLD) do f.open = false end                            -- FX sections fold first
    end
  end
  local pinned = ps.open and ps.pin
  if ig.IsItemClicked(ctx, 1) then                       -- right-click: pin it widened, or take the pin off
    PERF_ACT = reaper.time_precise()
    if pinned then
      ps.pin = false
    else
      if not ps.open then
        ps.open = true
        for g, o in pairs(PERF_PARAMS) do if g ~= guid then o.open = false end end
        for _, f in pairs(PERF_FOLD) do f.open = false end
      end
      ps.pin = true
    end
  end
  pinned = ps.open and ps.pin
  local band_hov = ig.IsItemHovered(ctx)
  if band_hov then
    ig.SetTooltip(ctx, pinned and 'Pinned open: click to fold it back' or (ps.open and 'Fold the parameters back' or 'Widen the parameters'))
  end
  -- whether an unpinned section folds by itself here, said as it is in this mode
  local auto
  if CFG.perf_fold_auto == 0 then
    auto = 'they do not fold back by themselves: Display > Fold automatically is off'
  elseif not is_locked() and CFG.perf_fold_edit == 0 then
    auto = 'in Edit mode they do not fold back by themselves (Settings > Rack row > Also fold them by themselves in Edit mode)'
  else
    auto = ('they fold back by themselves after %d s without activity'):format(CFG.perf_fold_after)
  end
  hint_hovered(pinned
    and 'Pinned open: it stays widened until you click the band (which folds it)  \194\183  right-click: take the pin off (' .. auto .. ')'
    or (ps.open
      and 'Click: fold the parameters back  \194\183  right-click: pin them widened (a push pin: they stay until you click the band)  \194\183  ' .. auto
      or 'Click: widen the parameters over the other columns  \194\183  right-click: widen them pinned  \194\183  ' .. auto))
  -- the "..." in the right corner, above the position bar (Edit mode): clean up the parameters
  if menu_w > 0 then
    ig.SetCursorScreenPos(ctx, x + w - 2 - menu_w, y + 2)
    if ig.InvisibleButton(ctx, 'pmenu', menu_w, bh - 2) then
      PARAM_UNLINKED = params_unlinked(tr)                 -- found once, when the menu opens
      ig.OpenPopup(ctx, 'plus_menu')
    end
    local mhov = ig.IsItemHovered(ctx)
    if mhov then ig.SetTooltip(ctx, 'Parameter menu') end
    hint_hovered('Click: remove the parameters not linked any more, or all of them')
    local dcol = (c.ink & 0xFFFFFF00) | (mhov and 0xFF or 0xA0)
    local rx, dy = x + w - PAD - 1, math.floor(y + bh / 2) + 1   -- the dots end where the position bar ends
    for i = 0, 2 do ig.DrawList_AddCircleFilled(pdl, rx - 1.5 - i * 4, dy, 1.5, dcol) end
    if ig.BeginPopup(ctx, 'plus_menu') then draw_param_menu(tr); ig.EndPopup(ctx) end
  end
  ig.PopID(ctx)
  do
    local bx, by = math.floor(x + w / 2), math.floor(y + bh / 2) + 1
    local bcol = (c.ink & 0xFFFFFF00) | (band_hov and 0xFF or 0xA0)
    local tw, th, tg = 7, 4.5, 2.5
    -- both triangles are listed the same way round (tip, then the base from the same side), so they
    -- are filled and smoothed alike
    local function tri(base, tip)
      local flip = tip < base and -1 or 1
      ig.DrawList_AddTriangleFilled(pdl, tip, by, base, by + th * flip, base, by - th * flip, bcol)
    end
    if pinned then        -- a push pin in a contrasting color
      draw_pin(pdl, bx, by, contrast_glow(tr))
    elseif ps.open then   -- face to face: tips toward the middle
      tri(bx - tg - tw, bx - tg)
      tri(bx + tg + tw, bx + tg)
    else                  -- back to back: tips away from the middle
      tri(bx - tg, bx - tg - tw)
      tri(bx + tg, bx + tg + tw)
    end
  end

  ig.SetCursorScreenPos(ctx, x + PAD, y + bh)
  local no_bar = ig.WindowFlags_NoScrollbar()
  -- the wheel over a control turns it: the column doesn't scroll then (CTL_HOVER, from the frame before)
  local wheel_ctl = CTL_HOVER_PREV['col' .. guid]
  if begin_child('col' .. guid, w - 2 * PAD, h - bh - PAD, no_bar | (wheel_ctl and ig.WindowFlags_NoScrollWithMouse() or 0)) then
    local dl = ig.GetWindowDrawList(ctx)
    local cx, cy = ig.GetWindowPos(ctx)
    local cw, ch = ig.GetWindowSize(ctx)
    local grid = e > 0                                     -- widened (or moving): rows flow in columns
    -- width of a column of rows: the column as wide as the rack (also when widened: the rows then just
    -- grow), less the position bar (4 px, 1 px from the edge) and a 2 px gap when the rows don't all fit
    -- (the rows' height doesn't depend on it, so it can't flicker)
    local col0 = RACK_W - 2 * PAD
    local colw = (grid or ig.GetScrollMaxY(ctx) > 1) and (col0 - 7) or col0
    local f = 1 + 0.5 * e                                  -- widened, every row is 1.5 times as wide and tall, with bigger text and controls
    local pad = 12 * e                                     -- and room around each row, to let it breathe
    local rw = colw * f
    local pushed = push_bold(name_font, NAME_FONT_SIZE)
    local blh0 = ig.GetTextLineHeight(ctx)                 -- bold line height: a name may take two lines
    if pushed then ig.PopFont(ctx) end
    local blh = blh0 * f
    local rh0 = math.floor(2 * blh0 + 12)
    local rh = math.floor(rh0 * f)
    local gy = select(2, ig.GetStyleVar(ctx, ig.StyleVar_ItemSpacing()))
    local pitch = rh + gy + pad                                  -- from one row to the next (the gap is the same stacked or in columns)
    -- the rows are the rack's saved parameter rows (picked in the "+" window, Edit mode)
    local now_t = reaper.time_precise()
    local rows = params_read(tr)
    local gmap = fx_guid_map(tr)
    local rack_col = track_color(tr)
    local n = #rows
    -- the rows shown, by their place in the list (Display > Hide disabled parameters leaves out
    -- the rows not linked any more); the layout counts only those
    local vis = {}
    for k, r in ipairs(rows) do
      if not (S.hide_dead and param_row_memo(tr, r, gmap[r.guid]).missing) then vis[#vis + 1] = k end
    end
    local nv = #vis
    local show_plus = not is_locked()                      -- the + row is only there in Edit mode
    local slots = nv + (show_plus and 1 or 0)
    local mx_in = ig.IsWindowHovered(ctx)
    -- a row of this column being dragged (Edit mode): where it comes from, and where it is dropped
    local row_drag = not is_locked() and drag_prev_row ~= nil and drag_prev_row:match('^(.-)|') == guid
    local row_from = row_drag and tonumber(drag_prev_row:match('|(%d+)$'))
    local in_col = row_drag and mouse_in(cx, cy, cx + cw, cy + ch)
    local row_drop
    ig.Dummy(ctx, 1, 3)                                    -- room for the glow of the first row
    local ox, oy = ig.GetCursorScreenPos(ctx)
    local step_x = rw + 4 + 2 * pad                                -- widened: from one column of rows to the next
    local rpc = math.max(1, math.floor((ch - 3 - 8 - 12) / (math.floor(rh0 * 1.5) + gy + 12))) -- rows per column when widened, as it fits at full size (rows 1.5 times as tall, 12 px of room) (8: the sideways bar)
    if grid then
      if ig.GetScrollY(ctx) ~= 0 then ig.SetScrollY(ctx, 0) end
      if mx_in and not wheel_ctl then                      -- the wheel moves sideways here too
        local wv, wh = ig.GetMouseWheel(ctx)
        if wv ~= 0 and wh == 0 then ig.SetScrollX(ctx, ig.GetScrollX(ctx) - wv * 60) end
      end
    else
      if ig.GetScrollX(ctx) ~= 0 then ig.SetScrollX(ctx, 0) end
      if ps.reveal > 0 then                                -- just folded back: show the row touched last
        local j = ps.last
        if j and nv < n then for i, k in ipairs(vis) do if k <= ps.last then j = i end end end
        if j then ig.SetScrollY(ctx, math.max(0, 3 + (j - 1) * pitch - (ch - rh) / 2)) end
        ps.reveal = ps.reveal - 1
      end
    end
    if focus_k then                                        -- ... and the column scrolls to the row, when it is out of view
      for jf, kf in ipairs(vis) do
        if kf == focus_k then
          if grid then
            local cxr = pad + math.floor((jf - 1) / rpc) * step_x
            local sx = ig.GetScrollX(ctx)
            if cxr < sx or cxr + rw > sx + cw then ig.SetScrollX(ctx, math.max(0, cxr - (cw - rw) / 2)) end
          else
            local top, sy = 3 + (jf - 1) * pitch, ig.GetScrollY(ctx)
            if top < sy or top + rh > sy + ch then ig.SetScrollY(ctx, math.max(0, top - (ch - rh) / 2)) end
          end
          PARAM_PICK.focus = nil
          break
        end
      end
    end
    for j = 1, nv do
      local k = vis[j]                                     -- j: its place in the column, k: in the rack's list
      local rx, ry
      if grid then
        rx, ry = ox + pad + math.floor((j - 1) / rpc) * step_x, oy + pad + ((j - 1) % rpc) * pitch
      else
        rx, ry = ig.GetCursorScreenPos(ctx)
      end
      if rx + rw > cx and rx < cx + cw and ry + rh > cy - 4 and ry < cy + ch + 4 then   -- rows outside the column's view aren't drawn (or asked about)
        local rx0 = rx
        rx = rx + 3; local rw2 = rw - 6                      -- a little room for the hover glow
        -- what this row shows: the real parameter (fxi = where its FX is now)
        local r = rows[k]
        local rname, vtxt, norm, fxi, missing, kind = param_label(r), '?', 0, gmap[r.guid], false, nil
        -- what the FX said is kept per row (ROW_MEMO): the name check is done again every 30
        -- frames (half a second) or when the FX moved, the value's text when the value moved or every
        -- 30 frames (an FX may print it differently after another parameter changed)
        local mm = param_row_memo(tr, r, fxi)
        missing = mm.missing
        if not missing then
          norm = reaper.TrackFX_GetParamNormalized(tr, fxi, r.idx)
          if norm ~= mm.norm or FRAME - (mm.f_txt or -99) >= 30 then
            local _, txt = reaper.TrackFX_GetFormattedParamValue(tr, fxi, r.idx)
            mm.vtxt, mm.norm, mm.f_txt = param_vtext(txt, norm, r.pname, tr, fxi), norm, FRAME
          end
          vtxt = mm.vtxt
          kind = param_kind(tr, fxi, r)
        end
        local cd = rh - 8 * f                                    -- the control, outside the name box
        local kw = cd + 9 * f                                    -- its area: a little wider, for the arc of its limits
        -- the value box between control and name, a little closer to the name (gap vn) than to the control (vc)
        local vw, vn, vc = 22 * f, 2.5 * f, 5.5 * f
        local valmode = CFG.emphasis == 'value'              -- the value in the name box instead (no vertical box)
        if valmode then vw, vn = 0, 0 end
        local box_w = rw2 - kw - vw - vn - vc
        -- the name on the left (the control on the right), or the other way: the panel's control position
        -- (panel_ctl_side, params.lua); alternating: odd rows have the name on the left
        local side = panel_ctl_side(tr)
        local left = side == 'right' or (side == 'alt' and j % 2 == 1)
        local bx = left and rx or (rx + rw2 - box_w)
        local kx = left and (rx + rw2 - kw) or rx
        local vx = left and (bx + box_w + vn) or (kx + kw + vc)
        -- hover: the whole row (name box and control) glows; the rows of an FX whose name is
        -- pointed at in the rack glow in another color
        local over = mx_in and mouse_in(rx, ry, rx + rw2, ry + rh)
        local hot = hot_prev_fx ~= nil and hot_prev_fx == r.guid
        -- a row being dragged over this column: the row under the pointer shows the place it would take
        -- (the window doesn't count as hovered while the drag is on, so the pointer is checked directly)
        local row_key = guid .. '|' .. k
        local drop_here = row_drag and in_col and mouse_in(rx, ry, rx + rw2, ry + rh) and drag_prev_row ~= row_key
        if row_drag then
          if drop_here and ig.IsMouseReleased(ctx, 0) then row_drop = k end
          over, hot = false, false
        end
        if over then row_hot_now = r.guid end                -- its FX glows in the rack
        -- (the MIDI badge of an assigned row is a button of its own: a click on it is not a click on the row)
        local bsz = math.max(9, math.floor(11 * f))
        local bgx = left and (bx + 2) or (bx + box_w - bsz - 2)
        local on_badge = r.mk ~= nil and not is_locked() and not S.midi_learn and mouse_in(bgx, ry + 2, bgx + bsz, ry + 2 + bsz)
        if on_badge then over = false end
        if S.midi_learn and S.view == 'quick' and over and ig.IsMouseClicked(ctx, 0) then     -- MIDI learn: a click selects the row
          perf_midi_pick_row(tr, r, has_mod('ctrl') or has_mod('shift'))
        end
        if over and ig.IsMouseClicked(ctx, 0) then
          ps.last = k                                        -- the row touched last
          if fxi then param_pick_select(tr, r) end          -- the parameter window, if open, selects it
        end
        -- where the value is (a double-click there types a value, further down) and where the name is:
        -- with the emphasis on the value, the value takes the name box under its one-line name
        local name_h = 22 * f                                -- (the name line, draw_row_value_emph)
        local vbx1, vby1, vbx2 = vx, ry, vx + vw
        local nby2 = ry + rh
        if valmode then vbx1, vby1, vbx2, nby2 = bx, ry + name_h, bx + box_w, ry + name_h end
        -- double-click its name (not the control: there it goes back to the default mark): the parameter
        -- window opens on it (Edit mode; it is the same window as the + opens)
        if fxi and over and not is_locked() and ig.IsMouseDoubleClicked(ctx, 0)
           and mouse_in(bx, ry, bx + box_w, nby2) then
          param_picker_open(tr, nil, 'insp')
          param_pick_select(tr, r)
        end
        if over and ig.IsMouseClicked(ctx, 1) and not is_locked() then      -- Edit mode: the row's menu
          PARAM_MENU_ROW = k
          ig.OpenPopup(ctx, 'prm_menu')
        end
        -- the parameter window's selection glows like the pointed row (the white glow)
        local picked = PARAM_PICK and PARAM_PICK.hl and PARAM_PICK.hl[r.guid .. ':' .. r.idx]
        -- brought back inside its limits when moved from outside: a red glow, always (the pointer's glow over it)
        local snapout = param_snapout_on(r)
        if snapout then
          local base = PARAM_SNAPOUT_COL & 0xFFFFFF00
          for i = 1, 3 do
            local a = math.floor(200 * (1 - (i - 1) / 3) ^ 1.5)
            ig.DrawList_AddRect(dl, rx - i, ry - i, rx + rw2 + i, ry + rh + i, base | a, ROUNDING + i, 0, i == 1 and 2 or 1.5)
          end
        end
        if over or (picked and not row_drag) then
          local base = T.glow & 0xFFFFFF00
          for i = 1, 3 do
            local a = math.floor(170 * (1 - (i - 1) / 3) ^ 2)
            ig.DrawList_AddRect(dl, rx - i, ry - i, rx + rw2 + i, ry + rh + i, base | a, ROUNDING + i, 0, 1)
          end
        elseif hot and not snapout then                      -- its FX is pointed at: it glows in the FX's color
          draw_link_glow(dl, rx, ry, rx + rw2, ry + rh, fx_color(tr, r.guid, rack_col), ROUNDING)
        end
        -- the row's colors: its own (Recolor parameters), or the rack's, shifted a little for a group of
        -- parameters such as an EQ band (param_row_color); worked out again only when one of them changes
        local rcol = param_row_color(fx_color(tr, r.guid, rack_col), r)
        if over then row_hot_col_now = rcol end              -- its FX glows in this color
        local ckey = rcol .. '|' .. tostring(inf.bypassed) .. '|' .. tostring(S.daylight)
        if mm.ckey ~= ckey then mm.ckey, mm.rc = ckey, rack_colors(rcol, inf.bypassed) end
        local rc = mm.rc
        ig.DrawList_AddRectFilled(dl, bx, ry, bx + box_w, ry + rh, rc.name_bg, ROUNDING)
        ig.DrawList_AddRect(dl, bx, ry, bx + box_w, ry + rh, rc.sec_bd, ROUNDING, 0, 1)
        -- the name: bold, up to two lines (emphasis on the value: drawn with the value, further down)
        local pb = not valmode and push_bold(name_font, NAME_FONT_SIZE * f)
        if not valmode then
          -- the two lines and their widths are kept until the name, the box or the size change
          -- (with the lock, the text keeps clear of it on both sides, so it stays centered)
          local lockw = snapout and 14 * f or 0
          local tw_max = box_w - 8 - 2 * lockw
          local wkey = rname .. '|' .. box_w .. '|' .. f .. '|' .. lockw
          if mm.wkey ~= wkey then
            local l1, l2 = rname, nil
            if ig.CalcTextSize(ctx, l1) > tw_max then
              local cut = l1
              while #cut > 1 and ig.CalcTextSize(ctx, cut) > tw_max do
                cut = cut:match('^(.*)%s+%S*$') or cut:sub(1, #cut - 1)
              end
              l2 = fit_text((l1:sub(#cut + 1):gsub('^%s+', '')), tw_max)
              l1 = cut
            end
            mm.wkey, mm.l1, mm.l2 = wkey, l1, l2
            mm.w1, mm.w2 = ig.CalcTextSize(ctx, l1), l2 and ig.CalcTextSize(ctx, l2)
          end
          local l1, l2 = mm.l1, mm.l2
          local ty = ry + (rh - blh * (l2 and 2 or 1)) / 2
          if snapout then                                      -- the lock: at the end of the name box away from the control
            local lx = left and (bx + 4 + lockw / 2) or (bx + box_w - 4 - lockw / 2)
            draw_lock(dl, lx, ry + rh / 2, 11 * f, PARAM_SNAPOUT_COL)
            if mouse_in(lx - lockw / 2, ry + rh / 2 - 8 * f, lx + lockw / 2, ry + rh / 2 + 8 * f)
               and ig.IsWindowHovered(ctx, ig.HoveredFlags_ChildWindows()) then
              ig.SetTooltip(ctx, PARAM_SNAPOUT_TIP)
            end
          end
          ig.DrawList_AddText(dl, bx + (box_w - mm.w1) / 2, ty, rc.name_txt, l1)
          if l2 then ig.DrawList_AddText(dl, bx + (box_w - mm.w2) / 2, ty + blh, rc.name_txt, l2) end
        end
        if pb then ig.PopFont(ctx) end
        -- Edit mode: the name box is the handle to drag the row to another place in its column
        local typing = ROW_EDIT and ROW_EDIT.key == row_key
        if not is_locked() and not typing and not S.midi_learn and not on_badge then       -- (not over the MIDI badge: the first button under the pointer gets the click)
          ig.SetCursorScreenPos(ctx, bx, ry)
          ig.InvisibleButton(ctx, '##prow' .. k, box_w, rh)
          hint_hovered('Drag: reorder  \194\183  right-click: control for this parameter, remove it')
          if ig.BeginDragDropSource(ctx) then
            ig.SetDragDropPayload(ctx, 'PERFROW', row_key)
            drag_now_row = row_key
            draw_fx_ghost(rname, '', box_w, M.fh)
            ig.EndDragDropSource(ctx)
          end
        end
        -- every control (encoder, band, pan, drop-down, toggle) in the middle of its area, which is wide
        -- enough for its marks and the arc of its limits to stay inside the row (and its glow)
        local kcx = kx + kw / 2
        local kcy, kr = ry + rh / 2, cd / 2 - 6 * f
        local dead = missing or not fxi
        local newv
        -- a Pan/Width that follows a stereo placement: a pan, a width, or switched off, as it says now
        local ekind, off = kind and kind.kind, false
        if kind and kind.dual and not dead then
          if FRAME - (mm.f_mode or -99) >= 15 then             -- asked again every quarter second
            mm.mode, mm.f_mode = param_dual_mode(tr, fxi, kind), FRAME
          end
          local m = mm.mode
          if m == 'off' then off = true elseif m then ekind = m end
          -- some FX keep printing L / R in MS: there it reads M / S
          -- ("100L", "L100", "-50 L", "Left 30"...: an L or R on its own, or the words Left / Right)
          if m == 'band' then
            vtxt = vtxt:gsub('%f[%a][Ll][Ee][Ff][Tt]%f[%A]', 'M'):gsub('%f[%a][Rr][Ii][Gg][Hh][Tt]%f[%A]', 'S')
                       :gsub('%f[%a][Ll]%f[%A]', 'M'):gsub('%f[%a][Rr]%f[%A]', 'S')
          end
        end
        -- the value, a quarter turn: counterclockwise when the control is on the left, clockwise on the right
        if valmode then
          if ry + rh > cy and ry < cy + ch then
            draw_row_value_emph(dl, mm, rname, vtxt, bx, ry, box_w, rh, f, rc, left, snapout)
          end
        elseif ry + rh > cy and ry < cy + ch then
          ig.DrawList_AddRectFilled(dl, vx, ry, vx + vw, ry + rh, rc.sec_bg, ROUNDING)
          ig.DrawList_AddRect(dl, vx, ry, vx + vw, ry + rh, rc.sec_bd, ROUNDING, 0, 1)
          draw_vtext(dl, vtxt, vx, ry, vw, rh, contrast_text(rc.sec_bg, rcol), not left, f, mm)
        end
        if off then
          draw_encoder('k' .. k, kcx, kcy, kr, norm, { body = rc.sec_bg, col = rc.border, ptr = T.dim, s = f, static = true,
                       style = 'pan' })
          if over then ig.SetTooltip(ctx, 'Not used with this stereo placement') end
        elseif dead then
          draw_encoder('k' .. k, kcx, kcy, kr, 0, { body = rc.sec_bg, col = rc.border, ptr = T.dim, s = f, static = true })
          ig.DrawList_AddRectFilled(dl, rx, ry, rx + rw2, ry + rh, (c.bg & 0xFFFFFF00) | 0xB0, ROUNDING)
          if over then ig.SetTooltip(ctx, 'This parameter is not there any more (the FX was removed or changed).') end
        else
          newv = draw_param_ctl('k' .. k, tr, fxi, r, kind, ekind, mm, norm, kcx, kcy, kr, f,
                                { body = rc.sec_bg, col = rc.border, ptr = T.dots }, 'col' .. guid, S.midi_learn and S.view == 'quick')
        end
        -- MIDI learn: the row is outlined; otherwise a small MIDI badge sits on its top corner, on the side opposite the control
        if S.midi_learn and S.view == 'quick' then
          perf_midi_row_outline(dl, rx, ry, rx + rw2, ry + rh, tr, r)
        elseif r.mk and not is_locked() and ry + rh > cy and ry < cy + ch then
          local bs = math.max(9, math.floor(11 * f))
          local bx2 = left and (bx + 2) or (bx + box_w - bs - 2)
          local _, hit = perf_midi_badge(dl, bx2, ry + 2, bs, perf_midi_text(perf_midi_of_row(r)), '##mb' .. k)
          if hit then perf_midi_show('r:' .. PERF_MIDI.rowkey(tr, r)) end
        end
        if drag_prev_row == row_key then
          -- the row being dragged stays behind, faded
          ig.DrawList_AddRectFilled(dl, rx, ry, rx + rw2, ry + rh, S.daylight and 0xFFFFFF99 or 0x00000099, ROUNDING)
        elseif drop_here then
          -- the place the dragged row would take
          ig.DrawList_AddRect(dl, rx - 1, ry - 1, rx + rw2 + 1, ry + rh + 1, T.glow, ROUNDING, 0, 2)
        end
        -- double-click the value: a field to type one (not a toggle or a drop-down), on top of everything in the
        -- row, the value it has now selected; Enter or a click elsewhere sets it, Escape leaves it (as REAPER's
        -- fields). With the emphasis on the value, it takes the number's place, in its size, the unit still shown
        -- after it (only the number is typed there); on the name, it lies across the vertical value.
        if fxi and over and not off and not dead and ig.IsMouseDoubleClicked(ctx, 0)
           and mouse_in(vbx1, vby1, vbx2, ry + rh) and param_typable(r, kind) then
          local _, cur = reaper.TrackFX_GetFormattedParamValue(tr, fxi, r.idx)
          cur = cur or ''
          if valmode and mm.vv_unit and mm.vv_unit ~= '' then
            local n_, _, isn = param_text_split(cur)
            if isn then cur = n_ end
          end
          ROW_EDIT = { key = row_key, text = cur, seen = FRAME }
          typing = true
        end
        if typing and fxi then
          ROW_EDIT.seen = FRAME
          -- where, and in what size: on the value's number (draw_row_value_emph keeps where it drew it), from the
          -- left of the box to its unit; or across the vertical value (a quarter of the row's length, centered
          -- on it, kept inside the row)
          local big = valmode and mm.vv_size and mm.vv_size > 2
          local pf = big and push_bold(name_font, mm.vv_size)
          local fh = ig.GetFrameHeight(ctx)
          local fw, fx0, fy0
          if big then
            fx0 = bx + 4 * f
            fw = math.max(40 * f, (mm.vv_ux or (bx + box_w - 4 * f)) - 3 * f - fx0)
            fy0 = (mm.vv_y or ry) + mm.vv_size / 2 - fh / 2
          else
            fw = rw2 / 4
            fx0 = math.max(rx, math.min(rx + rw2 - fw, vx + vw / 2 - fw / 2))
            fy0 = ry + (rh - fh) / 2
          end
          ig.SetCursorScreenPos(ctx, fx0, fy0)
          ig.SetNextItemWidth(ctx, fw)
          -- a solid background (the row's own color under the field's tint), so nothing shows through
          local fb = ig.GetStyleColor(ctx, ig.Col_FrameBg())
          local solid = mix(rc.name_bg | 0xFF, fb | 0xFF, (fb & 0xFF) / 255)
          -- the keyboard goes to it once the mouse button is up (a click still held elsewhere would take
          -- it away again), and until it has it
          if not ROW_EDIT.live and not ig.IsMouseDown(ctx, 0) then ig.SetKeyboardFocusHere(ctx) end
          ig.PushStyleVar(ctx, ig.StyleVar_FrameBorderSize(), 1.5)      -- an outline: it is meant to be there
          ig.PushStyleColor(ctx, ig.Col_Border(), T.link)
          ig.PushStyleColor(ctx, ig.Col_FrameBg(), solid)
          local enter, t = ig.InputText(ctx, '##rowedit' .. k, ROW_EDIT.text,
                                        ig.InputTextFlags_AutoSelectAll() | ig.InputTextFlags_EnterReturnsTrue())
          ig.PopStyleColor(ctx, 2)
          ig.PopStyleVar(ctx)
          if pf then ig.PopFont(ctx) end
          ROW_EDIT.text = t
          if ig.IsItemActive(ctx) then ROW_EDIT.live = true end
          hint_hovered('Type a value (its unit optional)  \194\183  Enter or a click elsewhere: set it  \194\183  Escape: leave it')
          if ig.IsKeyPressed(ctx, ig.Key_Escape()) then
            ROW_EDIT = nil
          elseif enter or (ROW_EDIT.live and ig.IsItemDeactivated(ctx)) then
            local v = param_typed_value(tr, fxi, r, kind, t)
            if v then reaper.TrackFX_SetParamNormalized(tr, fxi, r.idx, v) end
            ROW_EDIT = nil
          end
        end
        if newv then
          reaper.TrackFX_SetParamNormalized(tr, fxi, r.idx, newv)
          ps.last = k
          PERF_ACT = now_t
        end
        ig.SetCursorScreenPos(ctx, rx0, ry)
      end
      if not grid then ig.Dummy(ctx, rw, rh) end
    end
    -- widened: a divider between the columns of rows, fading in with the widening
    if grid then
      local dcol = (c.border & 0xFFFFFF00) | math.floor(0x90 * e)
      for col = 0, math.ceil(slots / rpc) - 2 do
        local dx = ox + pad + col * step_x + rw + 2 + pad
        if dx > cx - 2 and dx < cx + cw + 2 then
          ig.DrawList_AddLine(dl, dx, oy + pad, dx, oy + pad + rpc * pitch - gy, dcol, 2)
        end
      end
    end
    -- the empty row at the end, Edit mode only: a "+" in a circle as tall as a row, in a color that
    -- stands out from the column (dark in Daylight mode). It opens the parameter window. Only the circle and the + light up.
    if show_plus then
      local px, py
      if grid then
        px, py = ox + pad + math.floor(nv / rpc) * step_x, oy + pad + (nv % rpc) * pitch
      else
        px, py = ig.GetCursorScreenPos(ctx)
      end
      ig.SetCursorScreenPos(ctx, px + (rw - rh) / 2, py)
      if ig.InvisibleButton(ctx, '##addparam', rh, rh) then param_picker_open(tr) end
      local hov = ig.IsItemHovered(ctx)
      local pcx, pcy, pr = px + rw / 2, py + rh / 2, rh / 2 - 2
      -- a dragged row dropped here goes to the end
      if row_drag and in_col and mouse_in(px + 3, py, px + rw - 3, py + rh) and row_from ~= n then
        ig.DrawList_AddRect(dl, px + 2, py - 1, px + rw - 2, py + rh + 1, T.glow, ROUNDING, 0, 2)
        if ig.IsMouseReleased(ctx, 0) then row_drop = n + 1 end
      end
      local pcol = (c.ink & 0xFFFFFF00) | (hov and 0xFF or 0xB0)
      if hov then ig.DrawList_AddCircleFilled(dl, pcx, pcy, pr, (c.ink & 0xFFFFFF00) | 0x38, 0) end
      ig.DrawList_AddCircle(dl, pcx, pcy, pr, pcol, 0, hov and 3 or 2)
      local pl = pr * 0.45
      ig.DrawList_AddLine(dl, pcx - pl, pcy, pcx + pl, pcy, pcol, hov and 3 or 2)
      ig.DrawList_AddLine(dl, pcx, pcy - pl, pcx, pcy + pl, pcol, hov and 3 or 2)
      if hov then ig.SetTooltip(ctx, 'Add or remove parameters') end
      hint_hovered('Click: add or remove parameters')
    end
    if row_drop and row_from then                          -- the rows are rewritten once the frame is drawn
      local to = row_drop
      later[#later + 1] = function() if valid(tr) then params_move(tr, row_from, to) end end
      ps.last = math.min(to, n)
    end
    if ig.BeginPopup(ctx, 'prm_menu') then                  -- right-click on a row (Edit mode): its control, or remove it
      local mr = rows[PARAM_MENU_ROW or 0]
      local mfx = mr and gmap[mr.guid]
      if mr and mfx and ig.BeginMenu(ctx, 'Control') then
        local mk = param_kind(tr, mfx, mr)
        for _, o in ipairs(PARAM_CONTROL_OPTS) do
          local on = (o[1] == nil and not mk.overridden) or (o[1] ~= nil and mk.overridden and mk.kind == o[1])
          local label = o[2] .. ((o[1] == nil) and (' (now: ' .. PARAM_KIND_LABEL[mk.guess] .. ')') or '')
          if ig.MenuItem(ctx, label, nil, on) then param_set_override(tr, mfx, mr, o[1]) end
        end
        ig.EndMenu(ctx)
      end
      if mr then
        ig.Separator(ctx)
        if ig.MenuItem(ctx, 'Nickname parameter...') then param_prompt_nick(tr, mr.guid, mr.idx) end
        if ig.BeginMenu(ctx, 'Recolor parameters') then
          local one = { { guid = mr.guid, idx = mr.idx } }
          if ig.MenuItem(ctx, 'This parameter...') then param_open_picker(tr, one, 'Color of this parameter') end
          -- the rows of the same group (Band 1...) of the same FX, and every row of the FX
          local gnum, glabel = param_group(mr.pname)
          local same_g, same_fx = {}, {}
          for _, rr in ipairs(rows) do
            if rr.guid == mr.guid then
              same_fx[#same_fx + 1] = { guid = rr.guid, idx = rr.idx }
              if gnum and param_group(rr.pname) == gnum then same_g[#same_g + 1] = { guid = rr.guid, idx = rr.idx } end
            end
          end
          if #same_g > 1 and #same_g < #same_fx then
            local t = ('Every "%s" parameter (%d)...'):format(glabel, #same_g)
            if ig.MenuItem(ctx, t) then param_open_picker(tr, same_g, ('Color of the "%s" parameters'):format(glabel)) end
          end
          if #same_fx > 1 then
            local fxn = mfx and clean_fx_name(select(2, reaper.TrackFX_GetFXName(tr, mfx, ''))) or 'this FX'
            if ig.MenuItem(ctx, ('Every parameter of %s (%d)...'):format(fxn, #same_fx)) then
              param_open_picker(tr, same_fx, 'Color of the parameters of ' .. fxn)
            end
          end
          ig.EndMenu(ctx)
        end
        if mfx and ig.MenuItem(ctx, 'Inspect parameter...') then
          param_picker_open(tr, 'p:' .. mr.guid .. ':' .. mr.idx, 'insp')
        end
        if mfx and mr.lim then                              -- (only with limits)
          if ig.MenuItem(ctx, 'Bring it back inside the limits when moved from outside', nil, mr.snapout == true) then
            params_update(tr, mr.guid, mr.idx, { snapout = not mr.snapout })
          end
        end
        if mfx then                                         -- copy / paste its limits and curve (params.lua)
          ig.Separator(ctx)
          param_clip_menu(tr, mfx, mr, { { tr = tr, guid = mr.guid, idx = mr.idx, name = mr.pname } }, gmap)
        end
        ig.Separator(ctx)
      end
      if ig.MenuItem(ctx, 'Remove this parameter') and rows[PARAM_MENU_ROW or 0] then
        local mrow = rows[PARAM_MENU_ROW]
        params_apply(tr, { { guid = mrow.guid, idx = mrow.idx, name = mrow.pname } }, false)
      end
      ig.EndPopup(ctx)
    end
    if grid then                                           -- the area the columns take, for the sideways scroll
      ig.SetCursorScreenPos(ctx, ox, oy)
      ig.Dummy(ctx, math.ceil(slots / rpc) * step_x + pad, rpc * pitch + pad)
    else
      ig.Dummy(ctx, 1, 3)
    end

    -- a bypassed rack: its parameters are greyed out too (still usable)
    if inf.bypassed then
      ig.DrawList_AddRectFilled(dl, cx, cy, cx + cw, cy + ch, (c.bg & 0xFFFFFF00) | 0x99, 0)
    end

    -- fade at the edges and the position bar
    local sy, smax = ig.GetScrollY(ctx), ig.GetScrollMaxY(ctx)
    if grid then
      local sx, smx = ig.GetScrollX(ctx), ig.GetScrollMaxX(ctx)
      if smx > 1 then
        local fw = math.min(M.fh * 1.8, cw / 3)
        local solid, clear = c.bg, c.bg & 0xFFFFFF00
        if sx > 1 then
          ig.DrawList_AddRectFilledMultiColor(dl, cx, cy, cx + fw, cy + ch, solid, clear, clear, solid)
        end
        if sx < smx - 1 then
          ig.DrawList_AddRectFilledMultiColor(dl, cx + cw - fw, cy, cx + cw, cy + ch, clear, solid, solid, clear)
        end
        local by = cy + ch - 5
        local thumb = math.max(16, cw * cw / (cw + smx))
        local tx = cx + (cw - thumb) * (sx / smx)
        ig.DrawList_AddRectFilled(dl, cx, by, cx + cw, by + 4, (T.dim & 0xFFFFFF00) | 0x40, 2)
        ig.DrawList_AddRectFilled(dl, tx, by, tx + thumb, by + 4, (T.dim & 0xFFFFFF00) | 0xE0, 2)
      end
    elseif smax > 1 then
      local fh_ = math.min(M.fh * 1.8, ch / 3)
      local solid, clear = c.bg, c.bg & 0xFFFFFF00
      if sy > 1 then
        ig.DrawList_AddRectFilledMultiColor(dl, cx, cy, cx + cw, cy + fh_, solid, solid, clear, clear)
      end
      if sy < smax - 1 then
        ig.DrawList_AddRectFilledMultiColor(dl, cx, cy + ch - fh_, cx + cw, cy + ch, clear, clear, solid, solid)
      end
      local bx = cx + cw - 5
      local thumb = math.max(16, ch * ch / (ch + smax))
      local ty = cy + (ch - thumb) * (sy / smax)
      ig.DrawList_AddRectFilled(dl, bx, cy, bx + 4, cy + ch, (T.dim & 0xFFFFFF00) | 0x40, 2)
      ig.DrawList_AddRectFilled(dl, bx, ty, bx + 4, ty + thumb, (T.dim & 0xFFFFFF00) | 0xE0, 2)
    end
    ig.EndChild(ctx)
  end
  if outer then ig.EndChild(ctx) end
end

-- the "..." menu of a rack's parameters (Edit mode)
function draw_param_menu(tr)
  local n = #params_read(tr)

  -- where its controls sit: Default follows Settings > Quick access mode > Control position
  if ig.BeginMenu(ctx, 'Control position') then
    local own = panel_ctl_side_own(tr)
    for _, o in ipairs(PANEL_SIDES) do
      local label = o[2]
      if not o[1] then
        for _, d in ipairs(PANEL_SIDES) do
          if d[1] and d[1] == (CFG.ctl_side or 'right') then label = ('Default (now: %s)'):format(d[2]) end
        end
      end
      if ig.MenuItem(ctx, label, nil, own == o[1]) and own ~= o[1] then panel_set_ctl_side(tr, o[1]) end
    end
    ig.EndMenu(ctx)
  end
  ig.Separator(ctx)

  local nu = PARAM_UNLINKED and #PARAM_UNLINKED or 0
  local label = nu > 0 and ('Remove the %d parameter%s not linked any more'):format(nu, nu == 1 and '' or 's')
                        or 'Every parameter is linked: nothing to remove'
  if ig.MenuItem(ctx, label, nil, false, nu > 0) then params_apply(tr, PARAM_UNLINKED, false) end
  ig.Separator(ctx)
  if ig.MenuItem(ctx, 'Clear all', nil, false, n > 0) then
    request_confirm(('Remove all %d parameter%s of this rack from the quick access panel?\n(Ctrl+Z brings them back.)')
                    :format(n, n == 1 and '' or 's'),
      function()
        if valid(tr) then with_undo('Clear the quick access panel', function() params_drop_fx(tr, nil) end) end
      end, 'Clear all')
  end
end

ROW_EDIT = nil   -- the row whose value is being typed: { key, text, live (the field had the keyboard), seen (the frame it was drawn) }

-- A row of a quick access panel with the emphasis on the value (Settings > Quick access mode > Emphasis):
-- in the name box, the name small and bold on one line at the top, with the lock at the end away from the
-- control; under it the value, horizontal and centered, as big
-- as fits, its unit a little smaller after it (always shown). The size is kept per row and only gets
-- smaller when a wider text comes, so it doesn't jump while the control turns. Widths are measured once at
-- the name font's own size and scaled (text widths grow with the size).
VAL_NAME_SIZE = 11                 -- the name's size (about the vertical value's)
VAL_UNIT_RATIO = 0.65              -- the unit, against the number
function draw_row_value_emph(dl, mm, rname, vtxt, bx, ry, box_w, rh, f, rc, left, snapout)
  local B = NAME_FONT_SIZE
  local pad = 5 * f
  local ns = VAL_NAME_SIZE * f
  local lockw = snapout and 13 * f or 0
  local pb = push_bold(name_font, B)
  -- the name line (cut with ... when too long)
  local nkey = rname .. '|' .. box_w .. '|' .. f .. '|' .. lockw
  if mm.vn_key ~= nkey then
    local t = fit_text(rname, (box_w - 2 * pad - 10 * f - 2 * lockw) * B / ns)
    mm.vn_key, mm.vn_txt, mm.vn_w = nkey, t, ig.CalcTextSize(ctx, t) * ns / B
  end
  -- the value: its number and unit, measured when it changes; the size fitted to the room left
  local geo = box_w .. '|' .. rh .. '|' .. f
  if mm.vv_geo ~= geo then mm.vv_geo, mm.vv_size, mm.vv_txt = geo, nil, nil end
  if mm.vv_txt ~= vtxt then
    local num, unit, isnum = param_text_split(vtxt)
    if not isnum then num, unit = vtxt, '' end
    mm.vv_txt, mm.vv_num, mm.vv_unit = vtxt, num, unit
    mm.vv_wn, mm.vv_wu = ig.CalcTextSize(ctx, num), unit ~= '' and ig.CalcTextSize(ctx, unit) or 0
    local gap = unit ~= '' and 3 * f or 0
    local top = pad + ns + 6 * f                       -- under the name line
    local ah = rh - top - pad
    local aw = box_w - 2 * pad
    local s = math.min(ah, (aw - gap) * B / (mm.vv_wn + mm.vv_wu * VAL_UNIT_RATIO))
    mm.vv_size = math.min(mm.vv_size or s, s)
  end
  if pb then ig.PopFont(ctx) end
  -- the name, centered
  local th = ns + 4 * f
  local cx = bx + box_w / 2
  local ty = ry + pad - 1 * f
  ig.DrawList_AddTextEx(dl, name_font, ns, cx - mm.vn_w / 2, ty + 2 * f, rc.name_txt, mm.vn_txt)
  if snapout then                                      -- the lock, in the name line, away from the control
    local lx = left and (bx + pad + lockw / 2) or (bx + box_w - pad - lockw / 2)
    local ly = ty + th / 2
    draw_lock(dl, lx, ly, 10 * f, PARAM_SNAPOUT_COL)
    if mouse_in(lx - lockw / 2, ly - 7 * f, lx + lockw / 2, ly + 7 * f)
       and ig.IsWindowHovered(ctx, ig.HoveredFlags_ChildWindows()) then
      ig.SetTooltip(ctx, PARAM_SNAPOUT_TIP)
    end
  end
  -- the value, brighter than the name, its unit smaller and sitting on the same line
  local s = mm.vv_size
  if not s or s <= 2 then return end
  local us = s * VAL_UNIT_RATIO
  local gap = mm.vv_unit ~= '' and 3 * f or 0
  local wn, wu = mm.vv_wn * s / B, mm.vv_wu * us / B
  local top = ry + pad + ns + 6 * f
  local vy = top + (ry + rh - pad - top - s) / 2
  local x = cx - (wn + gap + wu) / 2
  local col = mix(rc.name_txt, S.daylight and BLACK or WHITE, 0.25)
  mm.vv_y, mm.vv_ux = vy, x + wn + gap               -- (where the typed-value field goes)
  ig.DrawList_AddTextEx(dl, name_font, s, x, vy, col, mm.vv_num)
  if mm.vv_unit ~= '' then
    ig.DrawList_AddTextEx(dl, name_font, us, x + wn + gap, vy + (s - us) * 0.82, col, mm.vv_unit)
  end
end

-- The control of a parameter of the quick access panel (a row of a rack's column, and the Inspector's
-- preview, which can be turned too): draw_control (controls.lua) given the row's limits, list of values
-- and curve. id: the control's id; r: the row ({ guid, idx, pname } for a parameter that is not in the
-- quick access panel); ekind: the kind it is drawn as (a Pan/Width follows its stereo placement); mm: the
-- row's memo (param_row_memo); kcx, kcy, kr: where, how big; f: the scale; cl: { body, col, ptr }; wkey:
-- the window it is in (it doesn't scroll under the control). Returns the new value when it was changed.
-- Here, Ctrl (Cmd on a Mac) + the wheel changes the current range (the one the value is in: Range, List
-- of ranges): up / down moves it (it stops when an end reaches the value, or the gap before another
-- range), sideways makes it wider or narrower.
function draw_param_ctl(id, tr, fxi, r, kind, ekind, mm, norm, kcx, kcy, kr, f, cl, wkey, static, slider)
  if kind.kind == 'steps' and r.guid then param_limits_to_steps(tr, r, kind.steps) end
  local ranged = r.guid and param_wheel_range_ok(r, kind.kind)
  if ranged and not PARAM_CTRL_HINT then
    local cm = mod_label('ctrl')
    PARAM_CTRL_HINT = '  \194\183  ' .. cm .. '+scroll up / down: move the current range (the one the value is in; it stops at the value or before another range)'
                   .. '  \194\183  ' .. cm .. '+scroll sideways: make the current range wider or narrower'
  end
  return draw_control(id, norm, { limits = r, kind = kind, ekind = ekind, memo = mm, cx = kcx, cy = kcy, r = kr, s = f,
    colors = cl, wkey = wkey, static = static, slider = slider, list = param_list_view(tr, fxi, r, kind.kind, mm, norm, kind),
    ctrl_wheel = ranged and function(wv, wh) param_wheel_range(tr, fxi, r, kind.kind, wv, wh, norm) end or nil,
    ctrl_hint = ranged and PARAM_CTRL_HINT or nil })
end

-- Quick access mode, Show mode: each rack folds its FX section under the name. The state per
-- rack: open (what was asked) and t (0 folded .. 1 open, moving toward it so it animates).
PERF_FOLD, PERF_ACT, PERF_MX, PERF_MY, PERF_FRAME, PERF_FOLD_SECS = {}, 0, 0, 0, 0, 0.2

-- the same for a rack's parameter column: open = widened (asked for), t = how far it is,
-- last = the row touched last, reveal = frames left to scroll to it after folding back
PERF_PARAMS = {}

function perf_param_state(guid)
  local st = PERF_PARAMS[guid]
  if not st then st = { open = false, t = 0, last = nil, reveal = 0 }; PERF_PARAMS[guid] = st end
  return st
end

function perf_fold_state(guid)
  local st = PERF_FOLD[guid]
  if not st then st = { open = false, t = 0 }; PERF_FOLD[guid] = st end
  return st
end

-- every key ReaImGui knows (but not the mouse and the modifier flags), for the idle timer
function perf_keys()
  if not PERF_KEYS then
    PERF_KEYS = {}
    for name, fn in pairs(reaper) do
      if type(name) == 'string' and name:find('^ImGui_Key_')
         and not (name:find('Mouse') or name:find('Mod') or name:find('Reserved') or name:find('None')
                  or name:find('Gamepad') or name:find('KeysData') or name:find('COUNT')) then
        local ok, v = pcall(fn)
        if ok and type(v) == 'number' then PERF_KEYS[#PERF_KEYS + 1] = v end
      end
    end
  end
  return PERF_KEYS
end

-- the last time the user was active in the Racks window: moved the mouse over it, clicked
-- or dragged, scrolled, or pressed a key while it has the focus. Nothing outside the window
-- counts. Keys are only looked at while a section is open, and every third frame.
function perf_activity(now, any_open)
  local mx, my = ig.GetMousePos(ctx)
  if ig.IsWindowHovered(ctx, ig.HoveredFlags_ChildWindows()) then
    local wv, wh = ig.GetMouseWheel(ctx)
    if mx ~= PERF_MX or my ~= PERF_MY or wv ~= 0 or wh ~= 0
       or ig.IsMouseDown(ctx, 0) or ig.IsMouseDown(ctx, 1) then
      PERF_ACT = now
    end
  end
  PERF_MX, PERF_MY = mx, my
  PERF_FRAME = PERF_FRAME + 1
  if any_open and PERF_FRAME % 3 == 0 then
    for _, k in ipairs(perf_keys()) do
      if ig.IsKeyDown(ctx, k) then PERF_ACT = now; break end
    end
  end
end

-- Quick access mode: every rack in one row (it scrolls sideways), a column under each.
-- In Show mode a rack is just its name until its handle is clicked; its column moves with it.
function draw_perf_area(infos, M, dt, now)
  if PERF_SET_X then ig.SetScrollX(ctx, PERF_SET_X); PERF_SET_X = nil end   -- the bar above was dragged
  local x_left, y_top = ig.GetCursorScreenPos(ctx)
  local gap = rack_gap()
  local wx = x_left + GLOW_M
  local y = y_top + (S.view == 'perf' and PERF_BAR_GAP or gap)   -- Performance view: right under the bar above
  local rects = {}

  if #infos == 0 then
    ig.SetCursorScreenPos(ctx, wx, y)
    ig.Text(ctx, ('No tracks named "%s ..." found. Double-click here or use + to create a rack.'):format(PREFIX))
    empty_space_click(rects, math.huge)
    return
  end

  local compact = perf_compact()
  local any_open = false
  if compact then
    for _, inf in ipairs(infos) do
      if perf_fold_state(reaper.GetTrackGUID(inf.tr)).open then any_open = true; break end
    end
  end
  for _, ps in pairs(PERF_PARAMS) do if ps.open then any_open = true; break end end
  perf_activity(now, any_open)
  -- no activity for a while: the FX sections and parameter sections fold back, except the ones pinned
  -- open (right-click the handle). Show mode, as set in Display > Fold automatically (Settings >
  -- Quick access mode); Edit mode only when Settings says so.
  local after = CFG.perf_fold_after
  if any_open and CFG.perf_fold_auto ~= 0 and (is_locked() or CFG.perf_fold_edit ~= 0)
     and after > 0 and now - PERF_ACT >= after then
    for _, st in pairs(PERF_FOLD) do if not st.pin then st.open = false end end
    for _, ps in pairs(PERF_PARAMS) do if not ps.pin then ps.open = false end end
  end

  local row_h = 0                                  -- Edit mode: full racks, all as tall as the tallest
  for _, inf in ipairs(infos) do row_h = math.max(row_h, inf.nat) end
  local total_w = 2 * GLOW_M + #infos * RACK_W + (#infos - 1) * gap
  local win_x, win_y = ig.GetWindowPos(ctx)
  local win_w, win_h = ig.GetWindowSize(ctx)
  local sbw = ig.GetStyleVar(ctx, ig.StyleVar_ScrollbarSize())
  local bottom = win_y + win_h - (total_w > win_w and sbw or 0) - 2     -- above the sideways scrollbar
  local folded = folded_height(M)
  local deepest = y
  local wide = {}                                  -- widened columns are drawn last, over the others
  local fx_folded = true                           -- parameters widen only once every FX section is folded
  for _, st in pairs(PERF_FOLD) do if st.t > 0 then fx_folded = false; break end end
  local vis_w = math.max(RACK_W, win_w - 2 * GLOW_M)

  for i, inf in ipairs(infos) do
    local x = wx + (i - 1) * (RACK_W + gap)
    local H, vh = row_h, row_h
    if compact then
      local st = perf_fold_state(reaper.GetTrackGUID(inf.tr))
      local target = st.open and 1 or 0
      local step = math.min(dt, 0.05) / PERF_FOLD_SECS
      if st.t < target then st.t = math.min(target, st.t + step) elseif st.t > target then st.t = math.max(target, st.t - step) end
      local e = st.t * st.t * (3 - 2 * st.t)           -- smoothstep: eases in and out
      H = inf.nat
      vh = folded + (H - folded) * e
    else
      perf_fold_state(reaper.GetTrackGUID(inf.tr)).open = false
      perf_fold_state(reaper.GetTrackGUID(inf.tr)).t = 0
    end
    draw_rack(inf, x, y, H, M, dt, now, vh)
    rects[#rects + 1] = { x, y, x + RACK_W, y + vh }
    local col_y = y + vh + gap                     -- the same gap as between racks
    local ps = perf_param_state(reaper.GetTrackGUID(inf.tr))
    if S.view ~= 'quick' then
      -- Performance mode: no quick access panels (they are hidden and off)
      ps.open, ps.t = false, 0
    elseif ps.open and not fx_folded then
      -- wait for the FX sections to finish folding
    elseif ps.open then
      ps.t = math.min(1, ps.t + math.min(dt, 0.05) / PERF_FOLD_SECS)
    elseif ps.t > 0 then
      ps.t = math.max(0, ps.t - math.min(dt, 0.05) / PERF_FOLD_SECS)
      if ps.t == 0 then ps.reveal = 2 end
    end
    local pe = ps.t * ps.t * (3 - 2 * ps.t)
    local col_h = math.max(60, bottom - col_y)
    if S.view ~= 'quick' then
      deepest = math.max(deepest, y + vh)
      goto next_rack
    elseif pe > 0 then
      wide[#wide + 1] = { inf, x, col_y, col_h, ps, pe }
    else
      draw_perf_column(inf, x, col_y, RACK_W, col_h, M, ps, 0)
    end
    deepest = math.max(deepest, col_y + col_h)
    ::next_rack::
  end
  for _, wd in ipairs(wide) do
    local inf, x, col_y, col_h, ps, pe = table.unpack(wd)
    local left = win_x + GLOW_M
    draw_perf_column(inf, x + (left - x) * pe, col_y, RACK_W + (vis_w - RACK_W) * pe, col_h, M, ps, pe)
  end

  empty_space_click(rects, math.huge)

  -- make the area as wide as the racks (the sideways scrollbar follows), as tall as the columns
  PERF_EXT = deepest - y_top
  PERF_SX, PERF_SMX = ig.GetScrollX(ctx), ig.GetScrollMaxX(ctx)
  ig.SetCursorScreenPos(ctx, x_left, deepest)
  ig.Dummy(ctx, total_w, 1)
end

PERF_BAR_GAP = 3      -- Performance view: how far the racks' window starts above the racks (room for the selection glow)

-- Performance view: the sideways bar of the row of racks, in a strip above them (the built-in one
-- would sit under the racks, over the panel). Click or drag to move the racks.
function draw_perf_scrollbar(dl, x, y, w, h)
  local smx, sx = PERF_SMX or 0, PERF_SX or 0
  if smx <= 1 then return end
  local th = 6
  local ty = y + (h - th) / 2                           -- centered in the strip
  local thumb = math.max(24, w * w / (w + smx))
  local tx = x + (w - thumb) * (sx / smx)
  ig.SetCursorScreenPos(ctx, x, y)
  ig.InvisibleButton(ctx, 'perf_sbar', w, h)
  local act, hov = ig.IsItemActive(ctx), ig.IsItemHovered(ctx)
  if act then
    local mx = ig.GetMousePos(ctx)
    PERF_SET_X = clamp((mx - x - thumb / 2) / math.max(1, w - thumb), 0, 1) * smx
  end
  -- ImGui's own scrollbar colors, so it looks like the other scrollbars (Daylight included)
  local grab = act and ig.Col_ScrollbarGrabActive() or (hov and ig.Col_ScrollbarGrabHovered() or ig.Col_ScrollbarGrab())
  ig.DrawList_AddRectFilled(dl, x, ty, x + w, ty + th, ig.GetStyleColor(ctx, ig.Col_ScrollbarBg()), th / 2)
  ig.DrawList_AddRectFilled(dl, tx, ty, tx + thumb, ty + th, ig.GetStyleColor(ctx, grab), th / 2)
  hint_hovered('Drag: move the racks sideways')
end

-- the grey help line: what the mouse can do with what is under it, or with what is being dragged
function draw_hint(dl, x, y, w)
  local copy, move = mod_label(COPY_MOD), mod_label(MOVE_MOD)
  if drag_prev_row then
    HINT = 'Moving the parameter: drop it on the parameter whose place it takes, or on the + to put it at the end'
  elseif drag_prev_rack then
    if has_mod(COPY_MOD) then
      HINT = ('Duplicating the rack: drop it where the copy should go  \194\183  let go of %s to move it instead'):format(copy)
    else
      HINT = ('Moving the rack: drop it on another rack, or after the last one  \194\183  hold %s to duplicate it instead'):format(copy)
    end
  elseif drag_prev_fx then
    local src = drag_prev_fx:match('^(.-)|')
    local other = hover_prev_rack ~= nil and hover_prev_rack ~= src
    if other then
      if drag_copies() then
        HINT = ('Copying the FX to this rack: drop it on an FX or on empty space  \194\183  hold %s to move it here instead'):format(move)
      else
        HINT = ('Moving the FX to this rack  \194\183  let go of %s to copy it instead'):format(move)
      end
    elseif drag_copies() then
      HINT = ('Copying the FX: drop it where the copy should go  \194\183  let go of %s to move it instead'):format(copy)
    else
      HINT = ('Moving the FX: drop it on the FX whose place it takes  \194\183  hold %s to copy it  \194\183  drop on another rack: copy (%s: move)')
             :format(copy, move)
    end
  end
  local txt = HINT
  if not txt then
    txt = is_locked() and 'Show mode: level, mute, bypass and FX on/off work; everything else is locked'
                      or 'Point at anything to see what the mouse can do with it  \194\183  double-click empty space: new rack'
  end
  ig.DrawList_AddText(dl, x, y, ig.GetStyleColor(ctx, ig.Col_TextDisabled()), fit_text(txt, w))
end

-- BeginChild takes a number (child flags) in recent ReaImGui and a boolean
-- (border) in older ones; try the number first and remember what works.
child_old_api = false
function begin_child(id, w, h, wflags)
  if not child_old_api then
    local ok, vis = pcall(ig.BeginChild, ctx, id, w, h, 0, wflags or 0)
    if ok then return vis end
    child_old_api = true
  end
  return ig.BeginChild(ctx, id, w, h, false, wflags or 0)
end

function draw(dt, now)
  CTL_HOVER_PREV, CTL_HOVER_NOW = CTL_HOVER_NOW, {}
  if ROW_EDIT and FRAME - ROW_EDIT.seen > 1 then ROW_EDIT = nil end   -- its row isn't drawn any more
  drag_prev_rack, drag_prev_fx = drag_now_rack, drag_now_fx
  drag_now_rack, drag_now_fx = nil, nil
  drag_prev_row, drag_now_row = drag_now_row, nil
  hover_prev_rack, hover_now_rack = hover_now_rack, nil
  hot_prev_fx, hot_now_fx = hot_now_fx, nil
  row_hot_prev, row_hot_now = row_hot_now, nil
  row_hot_col_prev, row_hot_col_now = row_hot_col_now, nil
  lat_over_racks = 0
  HINT = nil

  local M  = metrics()
  local dl = ig.GetWindowDrawList(ctx)
  local padx, pady = ig.GetStyleVar(ctx, ig.StyleVar_WindowPadding())
  local sbw = ig.GetStyleVar(ctx, ig.StyleVar_ScrollbarSize())
  local ww, wh = ig.GetWindowSize(ctx)
  local win_x, win_y = ig.GetWindowPos(ctx)
  local wx, wy = ig.GetCursorScreenPos(ctx)
  local bar_w = ww - 2 * padx

  -- gather racks
  local infos, nfx, nsel, nparams = {}, 0, 0, nil
  for i, tr in ipairs(racks) do
    if valid(tr) then
      local info = chain_info(tr)
      info.tr = tr
      info.slot = i - 1
      info.bypassed = is_bypassed(tr, info.list)
      info.box = latbox_on(S.lat_box == 'auto' and rack_latency(tr, reaper.GetTrackGUID(tr), info.list, now).total or 0)
      info.nat = natural_height(#info.list, M, info.box, perf_compact())
      nfx = nfx + #info.list
      if S.view == 'quick' and rack_selected(tr) then nsel = nsel + 1; nparams = (nparams or 0) + params_count(tr) end
      infos[#infos + 1] = info
    end
  end

  ------------------------------------------------ top bar (stays put): Racks, centered | + Options
  local tb_h = math.max(M.fh + 8, title_font and (TITLE_FONT_SIZE + 12) or 0)   -- one row

  -- Layout: cue light on the left, + and the menus on the right, the title
  -- centered in the space between. When the window is too narrow, the title
  -- keeps the first row (centered right of the cue light) and the buttons wrap
  -- onto as many rows as needed below it, right-aligned.
  local cue_w = ig.CalcTextSize(ctx, 'SHOW') + 36
  local cue_x = wx + 6
  -- the view switch next to it: Rack | Quick access | Performance
  local VIEWS = {
    { 'rack', 'Rack', 'Full racks, one under the other.' },
    { 'quick', 'Quick access', 'One row of racks that scrolls sideways, with a quick access panel of parameters under each rack.\nShow mode: each rack is just its name until you open its FX section with the handle.' },
    { 'perf', 'Performance', 'The row of racks with the Performance panel at the bottom of the window (the quick access panels are hidden).\nShow mode: the FX sections open above the Performance panel.' },
  }
  local sw_x = cue_x + cue_w + 10
  local sw_w = 0
  for _, v in ipairs(VIEWS) do v.w = ig.CalcTextSize(ctx, v[2]) + 2 * M.fpx + 6; sw_w = sw_w + v.w end
  local function menu_button(label, id, pop)
    return { w = ig.CalcTextSize(ctx, label) + 2 * M.fpx + 10, label = label .. '##' .. id, pop = pop, text = label }
  end
  local buttons = {
    { w = M.fh, plus = true },
    menu_button('Display', 'm_disp', 'disp_pop'),
    menu_button('FX', 'm_fx', 'fx_pop'),
    menu_button('Latency', 'm_lat', 'lat_pop'),
    menu_button('Options', 'm_opt', 'opts_pop'),
  }

  local tpushed = push_bold(title_font, TITLE_FONT_SIZE)
  local ttw = ig.CalcTextSize(ctx, 'Racks')
  local tlh = ig.GetTextLineHeight(ctx)
  if tpushed then ig.PopFont(ctx) end
  local vtxt = 'v' .. VERSION
  local vw = ig.CalcTextSize(ctx, vtxt)
  local title_w = ttw + 6 + vw

  local midi_on = S.view ~= 'rack' and not is_locked()       -- the MIDI buttons: Edit mode, quick access and Performance views
  local midi_w = midi_on and (2 * M.fh + 4 + 8) or 0
  local left, right = sw_x + sw_w + 12 + midi_w, wx + bar_w - 4
  local menus_w = -M.spx
  for _, bt in ipairs(buttons) do menus_w = menus_w + bt.w + M.spx end

  local rows, title_r
  if left + title_w + 24 + menus_w <= right then
    rows = { { items = buttons, w = menus_w, row = 1 } }          -- everything on one row
    title_r = right - menus_w - 12
  else
    rows = {}
    local cur = { items = {}, w = -M.spx, row = 2 }
    local avail = right - (wx + 4)
    for _, bt in ipairs(buttons) do
      if #cur.items > 0 and cur.w + M.spx + bt.w > avail then
        rows[#rows + 1] = cur
        cur = { items = {}, w = -M.spx, row = cur.row + 1 }
      end
      cur.items[#cur.items + 1] = bt
      cur.w = cur.w + M.spx + bt.w
    end
    rows[#rows + 1] = cur
    title_r = right
  end
  local top_h = tb_h * rows[#rows].row
  ig.DrawList_AddRect(dl, wx, wy, wx + bar_w, wy + top_h, T.bar_border, ROUNDING, 0, 1)

  -- title and version, centered in the free space of the first row
  local title_x = left + math.max(0, (title_r - left - title_w) / 2)
  local title_y = wy + (tb_h - tlh) / 2
  tpushed = push_bold(title_font, TITLE_FONT_SIZE)
  ig.DrawList_AddText(dl, title_x, title_y, T.title, 'Racks')
  if tpushed then ig.PopFont(ctx) end
  -- the version, small, on the title's baseline
  ig.DrawList_AddText(dl, title_x + ttw + 6, title_y + tlh - M.tlh - 2, T.dim, vtxt)

  -- mode switch, like a cue light: green = Edit, red = Show
  local editing = S.mode == 'edit'
  local cue = editing and T.cue_edit or T.cue_show
  local cue_label = editing and 'EDIT' or 'SHOW'
  local cue_y = wy + (tb_h - M.fh) / 2
  local halo = cue & 0xFFFFFF00
  for i = 1, 4 do
    local a = math.floor(130 * (1 - (i - 1) / 4) ^ 2)
    ig.DrawList_AddRect(dl, cue_x - i, cue_y - i, cue_x + cue_w + i, cue_y + M.fh + i,
                        halo | a, ROUNDING + i, 0, 1)
  end
  ig.DrawList_AddRectFilled(dl, cue_x, cue_y, cue_x + cue_w, cue_y + M.fh, cue, ROUNDING)
  ig.DrawList_AddCircleFilled(dl, cue_x + 12, cue_y + M.fh / 2, 4, mix(cue, WHITE, 0.8), 0)
  local cue_tw = ig.CalcTextSize(ctx, cue_label)
  ig.DrawList_AddText(dl, cue_x + 22 + (cue_w - 22 - cue_tw) / 2, cue_y + (M.fh - M.tlh) / 2, WHITE, cue_label)
  ig.SetCursorScreenPos(ctx, cue_x, cue_y)
  if ig.InvisibleButton(ctx, 'mode_switch', cue_w, M.fh) then
    set_mode(editing and 'show' or 'edit')
  end
  hint_hovered(editing and 'Click: switch to Show mode (racks and FX locked; level, mute, bypass and FX on/off still work)'
                        or 'Click: switch to Edit mode (everything can be changed)')
  if ig.IsItemHovered(ctx) then
    ig.SetTooltip(ctx, editing
      and 'Edit mode: everything can be changed.\nClick to switch to Show mode.'
      or  'Show mode: racks and FX are locked.\nLevel, mute, bypass and FX on/off still work.\nClick to switch to Edit mode.')
  end

  -- the view switch: three segments, the current one lit
  do
    local sy = cue_y
    local x = sw_x
    ig.DrawList_AddRectFilled(dl, sw_x, sy, sw_x + sw_w, sy + M.fh, ig.GetStyleColor(ctx, ig.Col_Button()), ROUNDING)
    for _, v in ipairs(VIEWS) do
      local on = S.view == v[1]
      if on then
        ig.DrawList_AddRectFilled(dl, x, sy, x + v.w, sy + M.fh, ig.GetStyleColor(ctx, ig.Col_ButtonActive()), ROUNDING)
      end
      local tw = ig.CalcTextSize(ctx, v[2])
      local dim = not on and is_locked() and S.view == 'perf'            -- can't be picked now
      ig.DrawList_AddText(dl, x + (v.w - tw) / 2, sy + (M.fh - M.tlh) / 2,
                          ig.GetStyleColor(ctx, on and ig.Col_Text() or ig.Col_TextDisabled()) & (dim and 0xFFFFFF60 or 0xFFFFFFFF), v[2])
      ig.SetCursorScreenPos(ctx, x, sy)
      -- in Show mode, the Performance view can't be left (the racks and panels would change under the show)
      local stuck = is_locked() and S.view == 'perf' and not on
      if ig.InvisibleButton(ctx, 'view_' .. v[1], v.w, M.fh) and not on and not stuck then set_view(v[1]) end
      hint_hovered(stuck and 'Show mode: switch to Edit mode first to leave the Performance view' or (v[3]:gsub('\n.*', '')))
      if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, stuck and 'Switch to Edit mode first to leave the Performance view.' or v[3]) end
      x = x + v.w
    end
  end

  if is_locked() and S.midi_learn then S.midi_learn = false; perf_midi_forget() end       -- (Show mode: no MIDI learn)
  if midi_on then draw_midi_buttons(dl, sw_x + sw_w + 8, cue_y, M.fh, 4) end
  if S.midi_learn and S.view ~= 'rack' then                  -- (MIDI learn: the window is tinted)
    ig.DrawList_AddRectFilled(dl, wx - padx, wy - 2, wx + bar_w + padx, win_y + wh, 0x7A5AE02A)
  end

  -- a JSFX problem, if any, shows next to it
  if meter_error then
    local ex = sw_x + sw_w + 12 + midi_w
    ig.SetCursorScreenPos(ctx, ex, wy + (tb_h - M.tlh) / 2)
    ig.TextColored(ctx, 0xFF6060FF, fit_text(meter_error, math.max(40, title_x - ex - 8)))
  end

  -- top bar buttons: + | Display | FX | Latency | Options, placed by the layout above
  local la = alerts_state()
  for _, r in ipairs(rows) do
    local x = right - r.w
    local y = wy + (r.row - 1) * tb_h + (tb_h - M.fh) / 2
    for _, bt in ipairs(r.items) do
      ig.SetCursorScreenPos(ctx, x, y)
      if bt.plus then
        -- + : new rack (edit mode only)
        lock_begin(is_locked())
        ig.PushStyleVar(ctx, ig.StyleVar_FrameRounding(), M.fh / 2)
        if ig.Button(ctx, '+##newrack', M.fh, M.fh) then create_rack() end
        ig.PopStyleVar(ctx)
        if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'New empty rack') end
        hint_hovered('Click: new empty rack')
        lock_end(is_locked())
      else
        -- the Latency button turns red while alerts are silenced or off, as a reminder
        local red = bt.pop == 'lat_pop' and la ~= 'on'
        if red then ig.PushStyleColor(ctx, ig.Col_Text(), ALERT_RED) end
        if ig.Button(ctx, bt.label, bt.w, M.fh) then ig.OpenPopup(ctx, bt.pop) end
        if red then ig.PopStyleColor(ctx) end
        if red and ig.IsItemHovered(ctx) then
          ig.SetTooltip(ctx, la == 'off' and 'Latency alerts are off' or 'Latency alerts are silenced')
        end
      end
      x = x + bt.w + M.spx
    end
  end

  if ig.BeginPopup(ctx, 'disp_pop') then draw_display_menu(); ig.EndPopup(ctx) end
  if ig.BeginPopup(ctx, 'fx_pop') then draw_fx_menu(); ig.EndPopup(ctx) end
  if ig.BeginPopup(ctx, 'lat_pop') then draw_latency_menu(); ig.EndPopup(ctx) end
  if ig.BeginPopup(ctx, 'opts_pop') then draw_options_menu(); ig.EndPopup(ctx) end

  ------------------------------------------------ racks (the only part that scrolls)
  local top = wy + top_h                              -- the gap under the top bar is inside the area (rack_gap)
  local sb_y = win_y + wh - pady - tb_h               -- status bar top
  local hint_h = M.tlh + 4                            -- the help line, right above the status bar
  local child_h = math.max(40, sb_y - RACK_SPACE - hint_h - top)
  -- Performance mode: the panel fills the whole area from the bottom of the row of racks down to the
  -- help line. Its top stays where the folded racks end (Show mode) or the full racks end (Edit
  -- mode), so it never jumps; an unfolded FX section opens over it. The racks are drawn after the
  -- panel, in a window only as tall as they are, so the rest of the panel stays clickable.
  local area_h = child_h
  local perf_view = S.view == 'perf'
  local strip_h = perf_view and rack_gap() or 0   -- the sideways bar of the racks, centered in a strip above them as tall as the gap between the racks and the panel
  local racks_top = top + strip_h - (perf_view and PERF_BAR_GAP or 0)   -- Performance view: the window starts a little early, so the glow of a selected rack isn't cut
  if perf_view then
    local base_h = 0
    if perf_compact() then
      base_h = folded_height(M)
    else
      for _, inf in ipairs(infos) do base_h = math.max(base_h, inf.nat) end
    end
    local gap = rack_gap()
    local panel_top = strip_h + base_h + gap
    local ext = strip_h - PERF_BAR_GAP + (PERF_EXT or 0) + gap   -- what the racks need right now (last frame)
    child_h = math.min(area_h, math.max(panel_top, ext)) - (strip_h - PERF_BAR_GAP)
    ig.SetCursorScreenPos(ctx, wx, top + math.min(panel_top, area_h - 40))
    draw_perf_panel(bar_w, math.max(40, area_h - panel_top), M)
  end

  ig.SetCursorScreenPos(ctx, wx, racks_top)
  if S.perf then
    if perf_view then ig.PushStyleColor(ctx, ig.Col_ChildBg(), 0) end
    local wf = perf_view and (ig.WindowFlags_HorizontalScrollbar() | ig.WindowFlags_NoScrollbar())
               or ig.WindowFlags_HorizontalScrollbar()
    if begin_child('racks_perf', bar_w, child_h, wf) then
      draw_perf_area(infos, M, dt, now)
      ig.EndChild(ctx)
    end
    if perf_view then
      ig.PopStyleColor(ctx)
      draw_perf_scrollbar(dl, wx, top, bar_w, strip_h)
    end
  elseif begin_child('racks', bar_w, child_h) then
    draw_rack_area(infos, M, dt, now, bar_w - sbw)
    ig.EndChild(ctx)
  end
  child_h = area_h                                      -- the help line goes under the panel

  ------------------------------------------------ help line: what the mouse can do right now
  draw_hint(dl, wx + 6, top + child_h + (sb_y - top - child_h - M.tlh) / 2, bar_w - 12)

  ------------------------------------------------ status bar (stays put)
  local ptxt = S.view == 'quick' and (nsel > 0 and ('%d parameter(s) in the selected rack'):format(nparams) or 'no rack selected') or nil
  draw_status_bar(dl, wx, sb_y, bar_w, tb_h, M, #infos, nfx, ptxt)

  apply_pending()
  draw_dialogs()
  draw_copy_badge()
end

-- the settings window: edits SCHEMA values, saved as they change
function draw_settings()
  if not S.show_settings then return end
  local vis, open = begin_window('settings', 'FOH-Mate Settings', 440, 560, true)
  if vis then
    CONFIRM_HOST = 'settings'
    -- a search field: only the settings whose name has the text (or whose group does) are listed, the
    -- groups that have some are open
    ig.SetNextItemWidth(ctx, -1)
    local rvs, found = ig.InputTextWithHint(ctx, '##setfind', 'Search settings...', S.set_find or '')
    if rvs then S.set_find = found end
    local q = (S.set_find or ''):lower()
    local function entry_hit(e)
      if e.label:lower():find(q, 1, true) then return true end
      for _, o in ipairs(e.options or {}) do if o[2]:lower():find(q, 1, true) then return true end end
      return false
    end
    local group_hit, group_any = {}, {}
    if q ~= '' then
      for _, e in ipairs(SCHEMA) do
        if e.group:lower():find(q, 1, true) then group_hit[e.group], group_any[e.group] = true, true
        elseif entry_hit(e) then group_any[e.group] = true end
      end
      if next(group_any) == nil then ig.TextDisabled(ctx, 'No setting matches.') end
    end
    ig.Spacing(ctx)
    -- caption first, then the field, then its unit: the captions take a column (the widest, at most a
    -- bit more than half the window), the fields line up after it, the units after them
    local capw, unitw = 0, 0
    for _, e in ipairs(SCHEMA) do
      if e.kind ~= 'bool' then capw = math.max(capw, (ig.CalcTextSize(ctx, e.label))) end
      local _, u = fmt_unit(e.fmt)
      if u ~= '' then unitw = math.max(unitw, ig.CalcTextSize(ctx, u) + 4) end
    end
    local availw = select(1, ig.GetContentRegionAvail(ctx))
    capw = math.min(capw + 12, availw * 0.58)
    local fieldw = math.max(80, math.min(210, availw - capw - unitw))
    local group, group_open = nil, false
    for _, e in ipairs(SCHEMA) do
      if e.group ~= group then
        group, group_open = e.group, false
        if q == '' or group_any[group] then
          if q ~= '' or S.settings_focus == group then
            ig.SetNextItemOpen(ctx, true, ig.Cond_Always())
          end
          group_open = section_header(group, group == 'Colors', true)
          if S.settings_focus == group then
            ig.SetScrollHereY(ctx, 0)
            S.settings_focus = nil
          end
        end
      end
      if group_open and (q == '' or group_hit[group] or entry_hit(e)) then
        local label = e.label .. '##cfg_' .. e.key
        local id = '##cfg_' .. e.key
        if e.kind ~= 'bool' then
          local typ = e.kind == 'color' and e.key:match('^col_(.+)$')
          if typ then                     -- a type name in its own color (the picker stays plain)
            local x0 = ig.GetCursorPosX(ctx)
            ig.AlignTextToFramePadding(ctx)
            ig.TextColored(ctx, type_color(typ), e.label)
            if e.tip and ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, e.tip) end
            ig.SameLine(ctx, x0 + capw)
          else
            field_caption(e.label, capw, e.tip)
          end
          ig.SetNextItemWidth(ctx, fieldw)
        end
        if e.kind == 'color' then
          local rv, v = ig.ColorEdit3(ctx, id, CFG[e.key], ig.ColorEditFlags_NoInputs())
          if rv then
            CFG[e.key] = v
            save_cfg_value(e)
          end
        elseif e.kind == 'choice' then
          local cur = e.options[1][2]
          for _, o in ipairs(e.options) do if o[1] == CFG[e.key] then cur = o[2] end end
          if ig.BeginCombo(ctx, id, cur) then
            for _, o in ipairs(e.options) do
              if ig.Selectable(ctx, o[2], CFG[e.key] == o[1]) then
                CFG[e.key] = o[1]
                save_cfg_value(e)
              end
            end
            ig.EndCombo(ctx)
          end
        elseif e.kind == 'bool' then
          local rv, v = ig.Checkbox(ctx, label, CFG[e.key] ~= 0)
          if rv then
            CFG[e.key] = v and 1 or 0
            save_cfg_value(e)
          end
        elseif e.kind == 'mod' then
          if ig.BeginCombo(ctx, id, CFG[e.key]) then
            for _, name in ipairs({ 'ctrl', 'shift', 'alt' }) do
              if ig.Selectable(ctx, name, CFG[e.key] == name) then
                CFG[e.key] = name
                save_cfg_value(e)
              end
            end
            ig.EndCombo(ctx)
          end
        else
          local rv, v
          local f, unit = fmt_unit(e.fmt)
          if e.kind == 'i' then
            rv, v = ig.SliderInt(ctx, id, CFG[e.key], e.min, e.max, f)
          else
            rv, v = ig.SliderDouble(ctx, id, CFG[e.key], e.min, e.max, f)
          end
          local slider_tip = e.tip and ig.IsItemHovered(ctx)
          local done = ig.IsItemDeactivatedAfterEdit(ctx)     -- (read before the unit: it is an item too)
          field_unit(unit)
          if slider_tip then ig.SetTooltip(ctx, e.tip) end
          if rv then CFG[e.key] = v end
          if done then
            save_cfg_value(e)
            if e.key == 'lat_limit' or e.key == 'lat_rack_limit' then recheck_show_offline() end
          end
        end
        if e.tip and ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, e.tip) end
      end
    end
    section_close()
    ig.Separator(ctx)
    ig.TextDisabled(ctx, (IS_MAC and 'Cmd' or 'Ctrl') .. '+click a slider to type a value.')
    if ig.Button(ctx, 'Reset to defaults', 150, 0) then
      request_confirm('Reset every setting in this window to its default?', reset_cfg, 'Reset')
    end
    ig.SameLine(ctx)
    local n_hidden = 0
    for _ in pairs(S.hidden_popups) do n_hidden = n_hidden + 1 end
    if ig.Button(ctx, 'Reset warning popups', 170, 0) then
      local n = reset_popups()
      popups_reset_msg = n == 0 and 'No popup was hidden.'
                         or ('%d popup%s will show again.'):format(n, n == 1 and '' or 's')
    end
    if ig.IsItemHovered(ctx) then
      ig.SetTooltip(ctx, ('Shows again every popup hidden with "Don\'t show this again" (%d hidden now).'):format(n_hidden))
    end
    if popups_reset_msg then ig.TextDisabled(ctx, popups_reset_msg) end
    draw_confirm('settings')
    CONFIRM_HOST = nil
    ig.End(ctx)
  end
  if not open then
    S.show_settings = false
    popups_reset_msg = nil
    if confirm and confirm.host == 'settings' then confirm = nil end   -- closed while asking: Cancel
  end
end

---------------------------------------------------------------- the state of the interface, kept for the next start

-- Design mode, which windows are open (the toolbox, the control inspector, the macro editor and its macro, the MIDI assignments,
-- the FX list, Settings) and the macro editor's zoom and scroll are kept (ExtState 'ui_state') and put back when the script
-- starts again. The view and the mode (Edit / Show), the Parameters and Inspector windows, the sizes and the docks have their own.
UI_STATE = { last = nil, t = 0, restored = false }

local function ui_state_text()
  return ('design=%d;lib=%d;cinsp=%d;settings=%d;midi=%d;fxlist=%d;macro=%s;zx=%.3f;zy=%.3f;off=%.4f'):format(
    S.design and 1 or 0, S.lib_open and 1 or 0, S.cinsp_open and 1 or 0, S.show_settings and 1 or 0, S.midi_list and 1 or 0,
    LATWIN.open and 1 or 0, (PMAC.win and PMAC.id) or '', PMAC.zx, PMAC.zy, PMAC.off)
end

function ui_state_restore()
  if UI_STATE.restored then return end
  UI_STATE.restored = true
  local raw = reaper.GetExtState(EXT_SECTION, 'ui_state')
  if raw == '' then return end
  local v = {}
  for k, x in raw:gmatch('([%w_]+)=([^;]*)') do v[k] = x end
  PMAC.zx, PMAC.zy, PMAC.off = clamp(tonumber(v.zx) or 1, 1, 40), clamp(tonumber(v.zy) or 1, 0.3, 4), clamp(tonumber(v.off) or 0, 0, 1)
  perf_macros_check()
  if v.design == '1' and S.view == 'perf' and not is_locked() then
    perf_load_if_needed()
    perf_set_design(true)
    S.lib_open, S.cinsp_open = v.lib == '1', v.cinsp == '1'
  end
  if v.settings == '1' then S.show_settings = true end
  if v.midi == '1' and not is_locked() then S.midi_list = true end
  if v.fxlist == '1' then LATWIN.open = true end
  if v.macro and v.macro ~= '' then
    local m = perf_macro_find(v.macro)
    if m then perf_macro_open(m) end
  end
  UI_STATE.last = ui_state_text()
end

function ui_state_save()
  if not UI_STATE.restored then return end
  local now = reaper.time_precise()
  if now - UI_STATE.t < 0.5 then return end
  UI_STATE.t = now
  local txt = ui_state_text()
  if txt ~= UI_STATE.last then
    UI_STATE.last = txt
    reaper.SetExtState(EXT_SECTION, 'ui_state', txt, true)
  end
end
