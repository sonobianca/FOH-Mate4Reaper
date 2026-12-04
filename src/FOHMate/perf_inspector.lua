-- FOHMate/perf_inspector.lua: the control inspector of the Performance panel (design mode) and the window
-- that picks the parameter a control is linked to.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT

---------------------------------------------------------------- the parameter picker

-- the state of the picking tree (param_tree.lua), apart from the Parameters window's: its own selection, its own
-- open racks. win: the window is open; for_id: the control the parameter is for.
CPICK = { filter = '', sel = {}, order = {}, open = {}, win = false, for_id = nil }

-- the tree set up to pick ONE parameter, across every rack (draw_tree's `single` option)
PERF_TREE_ONE = {
  single = true,
  in_label = '',
  add_label = 'Use this parameter',
  add_tip = 'Link the control to the selected parameter.',
  have = function() return {} end,
  apply = function() end,
  extra_button = function()                                   -- next to 'Use this parameter': take the link away
    local c = perf_find(CPICK.for_id)
    local pm = c and c.params
    if not pm or not (pm.tr or pm.msrc or pm.psrc or pm.macro) then return end
    ig.SameLine(ctx)
    if ig.Button(ctx, 'Unlink') then
      pm.tr, pm.fx, pm.idx, pm.pname, pm.row, pm.msrc, pm.mkey, pm.psrc, pm.pkey, pm.macro = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
      perf_save('Unlink a control')
      CPICK.win = false
    end
    if ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, 'Take the link away: the control is linked to nothing.') end
  end,
  extra = function(X) perf_macro_tree_rows(X); perf_meter_tree_rows(X) end,
  pick_key = function(key) return perf_macro_pick_key(key) or perf_meter_pick_key(key) end,
  on_assign = function(t)
    local c = perf_find(CPICK.for_id)
    if c then perf_assign(c, t) end
    CPICK.win = false
  end,
}

-- opens the picker for control c, on its parameter when it has one
function perf_open_cpick(c)
  CPICK.for_id, CPICK.win, CPICK.cache = c.id, true, nil
  CPICK.sel, CPICK.anchor = {}, nil
  local pm = c.params
  if pm.tr then
    CPICK.open['R:' .. pm.tr] = true
    local key = 'p:' .. pm.fx .. ':' .. pm.idx
    CPICK.sel, CPICK.anchor = { [key] = true }, key
    CPICK.reveal = { guid = pm.fx, idx = pm.idx }
  end
  -- linked to a macro, a property of an XY pad or a meter reading: its branch opens and its row is selected and scrolled to
  local key
  if pm.macro then
    CPICK.open['MAC'] = true
    key = 'MC:' .. pm.macro
  elseif pm.psrc or pm.msrc then
    local src = perf_find(pm.psrc or pm.msrc)
    if src then
      CPICK.open['FM'], CPICK.open['FM:ctl'] = true, true
      CPICK.open['FM:pg:' .. src.page] = true
      CPICK.open[(pm.psrc and 'FM:x:' or 'FM:m:') .. src.id] = true
      key = (pm.psrc and ('X:%s:%s'):format(src.id, pm.pkey)) or ('M:%s:%s'):format(src.id, pm.mkey)
    end
  end
  if key then CPICK.sel, CPICK.anchor, CPICK.scroll_key = { [key] = true }, key, key end
  raise_window('perf_cpick')
end

function draw_perf_cpick()
  if not CPICK.win then return end
  if not S.design then CPICK.win = false; return end
  local vis, open = begin_window('perf_cpick', 'Choose a parameter', 480, 560, true)
  if vis then
    local c = perf_find(CPICK.for_id)
    ig.TextDisabled(ctx, c and ('For the control %s. Pick one parameter, in any rack.'):format(c.id) or 'That control is gone.')
    if c then draw_tree(CPICK, param_pick_data(CPICK), PERF_TREE_ONE) end
    ig.End(ctx)
  end
  if not open then CPICK.win = false end
end

---------------------------------------------------------------- the control inspector

CINSP_P = {}      -- scratch for the settings section (typed values...)

function perf_open_cinsp()
  S.cinsp_open = true
  raise_window('perf_cinsp')
end

-- "Rack > FX > Parameter" for what a control is linked to, nil when it is not linked or it is not there any more
function perf_link_text(pm)
  local tr = pm.tr and perf_track(pm.tr)
  local fxi = tr and fx_guid_map(tr)[pm.fx]
  if not fxi or pm.idx == nil then return nil end
  local _, fxname = reaper.TrackFX_GetFXName(tr, fxi, '')
  return ('%s  >  %s  >  %s'):format(raw_name(tr), clean_fx_name(fxname), pm.pname), tr, fxi
end

-- A button's off or on value (pm[key], a place in the parameter's range): typed with the parameter's own unit, or
-- taken from where the parameter is now
BTN_EDIT = {}
function perf_button_value(c, tr, fxi, key, caption, dflt)
  local pm = c.params
  local v = pm[key] or dflt
  local num, unit, isnum = param_text_split(param_text_at(tr, fxi, pm.idx, v))
  local st = BTN_EDIT[key]
  if not st then st = {}; BTN_EDIT[key] = st end
  local k = ('%s:%s:%d:%.6f'):format(c.id, tostring(pm.fx), pm.idx or -1, v)
  if st.k ~= k and not st.act then st.k, st.t = k, num end
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, caption)
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, 110)
  local rv, typed = ig.InputTextWithHint(ctx, '##b' .. key, '', st.t or '',
                                         isnum and ig.InputTextFlags_AutoSelectAll() or ig.InputTextFlags_ReadOnly())
  if rv then st.t = typed end
  st.act = ig.IsItemActive(ctx)
  field_unit(unit)
  if isnum and ig.IsItemDeactivatedAfterEdit(ctx) then
    local t = (st.t or ''):gsub(',', '.')
    local tn, tu, tis = param_text_split(t)
    local nv = tis and param_find_value(tr, fxi, pm.idx, tn, tu ~= '' and tu or unit)
    if nv then pm[key] = nv; perf_save('Change a control') end
  end
  ig.SameLine(ctx)
  if ig.SmallButton(ctx, 'Use current value##' .. key) then
    pm[key] = reaper.TrackFX_GetParamNormalized(tr, fxi, pm.idx)
    perf_save('Change a control')
  end
end

-- the options of a label: its text, one line or several, where it sits in its box, its color, size and font
PERF_FONTS = { { nil, 'Default' }, { 'bold', 'Bold' }, { 'serif', 'Serif' }, { 'mono', 'Monospace' } }
function perf_label_options(c, several)
  local pm = c.params
  local rv, v
  if several then
    ig.TextDisabled(ctx, 'Each label keeps its own text.')
  else
  ig.Text(ctx, 'Text')
  if pm.multi then
    rv, v = ig.InputTextMultiline(ctx, '##ltext', pm.text or '', -1, 90)
  else
    ig.SetNextItemWidth(ctx, field_right())
    rv, v = ig.InputText(ctx, '##ltext', pm.text or '')
  end
  if rv then pm.text = v end
  if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('Change a control') end
  end      -- (not with several selected)
  rv, v = ig.Checkbox(ctx, 'Several lines (single line by default)', pm.multi == true)
  if rv then
    pm.multi = v
    if not v then pm.text = (pm.text or ''):gsub('[\r\n]+', ' ') end
    perf_save('Change a control')
  end
  ig.Text(ctx, 'Horizontal')
  for i, nm in ipairs({ 'Left', 'Center', 'Right' }) do
    ig.SameLine(ctx)
    if ig.RadioButton(ctx, nm .. '##lha', (pm.ha or 0) == i - 1) then pm.ha = i - 1; perf_save('Change a control') end
  end
  ig.Text(ctx, 'Vertical')
  for i, nm in ipairs({ 'Top', 'Middle', 'Bottom' }) do
    ig.SameLine(ctx)
    if ig.RadioButton(ctx, nm .. '##lva', (pm.va or 1) == i - 1) then pm.va = i - 1; perf_save('Change a control') end
  end
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, 'Font')
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, 140)
  local cur = 'Default'
  for _, o in ipairs(PERF_FONTS) do if o[1] == pm.font then cur = o[2] end end
  if ig.BeginCombo(ctx, '##lfont', cur) then
    for _, o in ipairs(PERF_FONTS) do
      if ig.Selectable(ctx, o[2], o[1] == pm.font) then pm.font = o[1]; perf_save('Change a control') end
    end
    ig.EndCombo(ctx)
  end
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, 'Size')
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, 90)
  local rvs, sz = ig.InputInt(ctx, '##lsize', math.floor(pm.size or ig.GetFontSize(ctx) + 0.5), 1, 4)
  if rvs then pm.size = clamp(sz, 6, 120); perf_save('Change a control') end
  field_unit('px')
  if pm.size then
    ig.SameLine(ctx)
    if ig.SmallButton(ctx, 'Default size') then pm.size = nil; perf_save('Change a control') end
  end
  if not new_font_api then ig.TextDisabled(ctx, 'The size needs a newer ReaImGui (0.10 or later).') end
  rv, v = ig.Checkbox(ctx, 'Color', pm.color ~= nil)
  if rv then if v then pm.color = 0xFFFFFF else pm.color = nil end; perf_save('Change a control') end
  if pm.color then
    ig.SameLine(ctx)
    local rvk, col = ig.ColorEdit3(ctx, '##lcol', pm.color, ig.ColorEditFlags_NoInputs())
    if rvk then pm.color = col; perf_save('Change a control') end
  end
  rv, v = ig.Checkbox(ctx, 'Frame', pm.frame == true)
  if rv then pm.frame = v; perf_save('Change a control') end
end

-- the options of a line: the shape at each end, the pattern, thickness and color
function perf_line_options(c)
  local pm = c.params
  local function combo(caption, id, list, cur, key)
    ig.AlignTextToFramePadding(ctx)
    ig.Text(ctx, caption)
    ig.SameLine(ctx)
    ig.SetNextItemWidth(ctx, 140)
    local nm = cur
    for _, o in ipairs(list) do if o[1] == cur then nm = o[2] end end
    if ig.BeginCombo(ctx, id, nm) then
      for _, o in ipairs(list) do
        if ig.Selectable(ctx, o[2], o[1] == cur) then pm[key] = o[1]; perf_save('Change a control') end
      end
      ig.EndCombo(ctx)
    end
  end
  combo('Start', '##lend1', PERF_ENDS, pm.end1 or 'none', 'end1')
  combo('End', '##lend2', PERF_ENDS, pm.end2 or 'none', 'end2')
  combo('Pattern', '##lpat', PERF_PATTERNS, pm.pattern or 'solid', 'pattern')
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, 'Thickness')
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, 90)
  local rv, th = ig.InputInt(ctx, '##lthick', pm.thick or 3, 1, 2)
  if rv then pm.thick = clamp(th, 1, 20); perf_save('Change a control') end
  field_unit('px')
  if pm.color and not pm.col then pm.col, pm.color = ('rgb:%06X'):format(pm.color), nil end     -- (a color picked before the list existed)
  perf_color_field('Color', '##lncol', pm, 'col', 'Panel text', perf_ink(), false)
end

-- the options of a frame: a title (none by default), at the top or the bottom
function perf_frame_options(c, several)
  local pm = c.params
  if several then
    ig.TextDisabled(ctx, 'Each frame keeps its own title.')
  else
    ig.Text(ctx, 'Title (none when empty)')
    ig.SetNextItemWidth(ctx, field_right())
    local rv, v = ig.InputText(ctx, '##ftitle', pm.title or '')
    if rv then pm.title = v end
    if ig.IsItemDeactivatedAfterEdit(ctx) then perf_save('Change a control') end
  end
  local has = several or (pm.title and pm.title ~= '')
  if not has and ig.BeginDisabled then ig.BeginDisabled(ctx, true) end
  ig.Text(ctx, 'Title at')
  ig.SameLine(ctx)
  if ig.RadioButton(ctx, 'Top##ftp', pm.title_bottom ~= true) then pm.title_bottom = false; perf_save('Change a control') end
  ig.SameLine(ctx)
  if ig.RadioButton(ctx, 'Bottom##ftp', pm.title_bottom == true) then pm.title_bottom = true; perf_save('Change a control') end
  ig.Text(ctx, 'Title is')
  ig.SameLine(ctx)
  if ig.RadioButton(ctx, 'Outside##fti', pm.title_in ~= true) then pm.title_in = false; perf_save('Change a control') end
  ig.SameLine(ctx)
  if ig.RadioButton(ctx, 'Inside##fti', pm.title_in == true) then pm.title_in = true; perf_save('Change a control') end
  ig.Text(ctx, 'Align')
  for i, nm in ipairs({ 'Left', 'Center', 'Right' }) do
    ig.SameLine(ctx)
    if ig.RadioButton(ctx, nm .. '##fta', (pm.title_ha or 0) == i - 1) then pm.title_ha = i - 1; perf_save('Change a control') end
  end
  local rvb, vb = ig.Checkbox(ctx, 'Frame around the title', pm.title_box == true)
  if rvb then pm.title_box = vb; perf_save('Change a control') end
  if not has and ig.EndDisabled then ig.EndDisabled(ctx) end
  perf_color_field('Border', '##fcol', pm, 'col', 'Panel text', (perf_ink() & 0xFFFFFF00) | 0x90, false)
  perf_color_field('Title color', '##ftcol', pm, 'tcol', 'Panel text', perf_ink(), false)
  perf_color_field('Background', '##fbg', pm, 'bg', 'None', (perf_ink() & 0xFFFFFF00) | 0x20, true)
  local n = #perf_members(c)
  ig.TextDisabled(ctx, n == 0 and 'Controls dropped inside this frame belong to it: they move with it.'
                              or ('It holds %d control%s: they move with it.'):format(n, n == 1 and '' or 's'))
end

-- A color picked from FOH-Mate's own colors (PERF_THEME) or a custom one (the color picker). The color is pm[key]: nothing
-- (default_name), "theme:key" or "rgb:..."; alpha: the custom color can be see-through.
function perf_color_field(caption, id, pm, key, default_name, default_rgba, alpha)
  local spec = pm[key]
  local cur = default_name
  if spec and spec:match('^theme:') then
    local k = spec:sub(7)
    for _, t in ipairs(PERF_THEME) do if t[1] == k then cur = t[2] end end
  elseif spec and spec:match('^rgb:') then cur = 'Custom...' end
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, caption)
  ig.SameLine(ctx)
  ig.SetNextItemWidth(ctx, 150)
  if ig.BeginCombo(ctx, id, cur) then
    if ig.Selectable(ctx, default_name .. '##def', spec == nil) then pm[key] = nil; perf_save('Change a control') end
    for _, t in ipairs(PERF_THEME) do
      if ig.Selectable(ctx, t[2] .. '##th' .. t[1], spec == 'theme:' .. t[1]) then pm[key] = 'theme:' .. t[1]; perf_save('Change a control') end
    end
    if ig.Selectable(ctx, 'Custom...', spec ~= nil and spec:match('^rgb:') ~= nil) then
      pm[key] = ('rgb:%08X'):format(perf_spec_rgba(spec, default_rgba or 0xFFFFFFFF))
      perf_save('Change a control')
    end
    ig.EndCombo(ctx)
  end
  -- the color it is now, next to the list (the picker for a custom one)
  ig.SameLine(ctx)
  local now = perf_spec_rgba(spec, default_rgba or 0xFFFFFFFF)
  if spec and spec:match('^rgb:') then
    local rv, c2
    if alpha then rv, c2 = ig.ColorEdit4(ctx, id .. 'pick', now, ig.ColorEditFlags_NoInputs())
    else rv, c2 = ig.ColorEdit3(ctx, id .. 'pick', now >> 8, ig.ColorEditFlags_NoInputs()) end
    if rv then
      pm[key] = alpha and ('rgb:%08X'):format(c2) or ('rgb:%06X'):format(c2)
      perf_save('Change a control')
    end
  else
    ig.ColorButton(ctx, id .. 'sw', now, ig.ColorEditFlags_NoTooltip() | ig.ColorEditFlags_NoAlpha(), 18, 18)
  end
end

-- what is not copied to the other selected controls when one is changed (each has its own)
PERF_NO_SYNC = { text = true, title = true, caption = true, tr = true, fx = true, idx = true, pname = true, row = true,
                 kind = true, upd = true, off_val = true, on_val = true, label = true, vertical = true }

-- several controls of one kind selected: what was changed in the first one's options goes to the others too
function perf_sync(c, snap, selection)
  local pm, changed = c.params, false
  local function put(k, v)
    for _, o in ipairs(selection) do if o ~= c then o.params[k] = v end end
    changed = true
  end
  for k, v in pairs(pm) do if not PERF_NO_SYNC[k] and v ~= snap[k] then put(k, v) end end
  for k in pairs(snap) do if pm[k] == nil and not PERF_NO_SYNC[k] then put(k, nil) end end
  if c.type == 'slider' and pm.vertical ~= snap.vertical then
    for _, o in ipairs(selection) do if o ~= c then perf_set_orientation(o, pm.vertical == true) end end
    changed = true
  end
  if changed then perf_save('Change controls') end
end

-- the note at the top of the inspector when several controls are selected: impossible to miss
function perf_multi_banner(n)
  local x, y = ig.GetCursorScreenPos(ctx)
  local w = ig.GetContentRegionAvail(ctx)
  local pushed = push_bold(sect_font, SECT_FONT_SIZE)
  local lh = ig.GetTextLineHeight(ctx)
  local h = lh + 10
  local dl = ig.GetWindowDrawList(ctx)
  ig.DrawList_AddRectFilled(dl, x, y, x + w, y + h, 0xE08A00FF, 5)
  ig.DrawList_AddText(dl, x + 8, y + 5, 0x000000FF, ('%d CONTROLS SELECTED'):format(n))
  if pushed then ig.PopFont(ctx) end
  ig.Dummy(ctx, w, h + 2)
  ig.TextDisabled(ctx, 'Changes apply to all of them; only shared options are shown.')
end

function draw_perf_cinsp()
  if not S.cinsp_open then return end
  if not S.design then S.cinsp_open = false; return end
  local vis, open = begin_window('perf_cinsp', 'Control inspector', 360, 560, true)
  if vis then
    CONFIRM_HOST = 'cinsp'                    -- a question asked here opens here
    local c = perf_find(PERF_SEL)
    local selection = perf_selection()
    local multi = #selection > 1
    local snap
    if not c then
      ig.TextDisabled(ctx, 'Select a control on the Performance panel.')
    else
      local pm = c.params
      if multi then
        perf_multi_banner(#selection)
        snap = {}
        for k, v in pairs(pm) do snap[k] = v end
      else
        local pushed = push_bold(head_font, HEAD_FONT_SIZE)
        ig.Text(ctx, ('%s  %s'):format(CTL_TYPES[c.type].name, c.id))
        if pushed then ig.PopFont(ctx) end
      end
      if perf_single(c) and not multi then
        -- the caption, shown under the control instead of the parameter's name
        ig.SetNextItemWidth(ctx, field_right())
        local rvc, cap = ig.InputTextWithHint(ctx, '##capt', 'Caption (the parameter\'s name when empty)', pm.caption or '')
        if rvc then pm.caption = (cap ~= '') and cap or nil; perf_save('Change a control') end
      end
      local pg = perf_page(c.page)
      ig.AlignTextToFramePadding(ctx)
      ig.TextDisabled(ctx, multi and 'All on the page' or (pg and ('On the page "%s"'):format(pg.name) or ''))
      -- a button to move it to another page
      ig.SameLine(ctx)
      if ig.SmallButton(ctx, 'Move to page...') then ig.OpenPopup(ctx, 'perf_move_page') end
      if ig.BeginPopup(ctx, 'perf_move_page') then
        for _, p2 in ipairs(PERF_PAGES) do
          if ig.MenuItem(ctx, p2.name .. '##mp' .. p2.id, nil, false, p2.id ~= c.page) then
            for _, k in ipairs(multi and selection or { c }) do
              k.page, k.owner = p2.id, nil
              if k.type == 'frame' then for _, m in ipairs(perf_members(k)) do m.page = p2.id end end    -- (what it holds goes along)
            end
            PERF_SEL, PERF_RS, PERF_MV = nil, nil, nil          -- it is not on the page shown any more
            perf_save('Move a control to another page')
          end
        end
        ig.EndPopup(ctx)
      end
      ig.Separator(ctx)
      local same = true
      for _, k in ipairs(selection) do if k.type ~= c.type then same = false end end
      if multi and not same then
        ig.TextWrapped(ctx, 'These are different kinds of controls: select controls of one kind to change their options together.')
      elseif c.type == 'label' then
        perf_label_options(c, multi)
      elseif c.type == 'frame' then
        perf_frame_options(c, multi)
      elseif c.type == 'line' then
        perf_line_options(c)
      elseif c.type == 'xy' then
        perf_xy_options(c, multi)
      elseif c.type == 'meter' then
        perf_meter_options(c, multi)
      elseif not perf_single(c) then
        ig.TextWrapped(ctx, 'This kind of control has no options yet.')
      else
        local txt, tr, fxi = nil, nil, nil
        if not multi then                                  -- (each control has its own parameter)
        ig.Text(ctx, 'Parameter')
        if pm.tr then txt, tr, fxi = perf_link_text(pm) end
        if pm.psrc then
          local pad = perf_find(pm.psrc)
          local info = pm.pkey and perf_prop_info(pm.pkey)
          ig.TextWrapped(ctx, (pad and pad.type == 'xy' and info) and ('FOH-Mate  >  XY pad %s  >  %s'):format(pad.id, info[2]) or 'The XY pad is gone.')
          ig.TextDisabled(ctx, c.type == 'valuebox' and 'A display: it only shows the value.' or 'Turning it in Show mode is for now only: the panel keeps the values set in design mode (hold Alt in design mode to change those).')
        elseif pm.macro then
          local mac = perf_macro_find(pm.macro)
          if mac then ig.PushStyleColor(ctx, ig.Col_Text(), perf_macro_rgba(mac)) end
          ig.TextWrapped(ctx, mac and ('FOH-Mate  >  Macro  >  %s  (%d parameter%s)'):format(mac.name, #mac.lanes, #mac.lanes == 1 and '' or 's') or 'The macro is gone.')
          if mac then ig.PopStyleColor(ctx) end
          if mac and ig.SmallButton(ctx, 'Edit the macro...##mac') then perf_macro_open(mac) end
        elseif pm.msrc then
          ig.TextWrapped(ctx, perf_meter_link_text(pm) or 'The meter is gone (or it reads a point that is not on a rack).')
          ig.TextDisabled(ctx, 'A display: it only shows the reading.')
        elseif txt then
          ig.TextWrapped(ctx, txt)
          local _, v = reaper.TrackFX_GetFormattedParamValue(tr, fxi, pm.idx)
          ig.TextDisabled(ctx, ('Value now: %s'):format(v or ''))
        elseif pm.tr then
          ig.TextColored(ctx, 0xFF6060FF, ('%s: not there any more (the FX or the rack was removed or changed).'):format(pm.pname or ''))
        else
          ig.TextDisabled(ctx, 'No parameter linked yet.')
        end
        if chain_button('##lnk', pm.tr ~= nil or pm.msrc ~= nil or pm.psrc ~= nil or pm.macro ~= nil, math.floor(ig.GetFrameHeight(ctx)), 'Choose the parameter...') then
          perf_open_cpick(c)            -- (the window has the Unlink button)
        end
        ig.Separator(ctx)
        end      -- (not with several selected)

        if c.type == 'button' then
          -- a button: toggle or momentary, and the two values it puts the parameter at
          ig.Text(ctx, 'Mode')
          ig.SameLine(ctx)
          if ig.RadioButton(ctx, 'Toggle##bmode', pm.mode ~= 'momentary') then pm.mode = 'toggle'; perf_save('Change a control') end
          ig.SameLine(ctx)
          if ig.RadioButton(ctx, 'Momentary##bmode', pm.mode == 'momentary') then pm.mode = 'momentary'; perf_save('Change a control') end
          ig.TextDisabled(ctx, pm.mode == 'momentary' and 'On while the mouse button is held, back to the off value when let go.'
                                                       or 'Each click switches between the off and the on value.')
          if multi then
            ig.TextDisabled(ctx, 'The off and on values are each button\'s own.')
          elseif txt then
            perf_button_value(c, tr, fxi, 'off_val', 'Off value', 0)
            perf_button_value(c, tr, fxi, 'on_val', 'On value', 1)
          else
            ig.TextDisabled(ctx, 'Link a parameter to set the off and on values.')
          end
        end

        -- which control it is: Automatic follows the parameter (an encoder, a pan, a drop-down, a toggle...)
        if perf_dial(c) and not multi then
        ig.Text(ctx, 'Control')
        ig.SameLine(ctx)
        ig.SetNextItemWidth(ctx, field_right())
        local cur = 'Automatic'
        for _, o in ipairs(PARAM_CONTROL_OPTS) do if o[1] == pm.kind then cur = o[2] end end
        if ig.BeginCombo(ctx, '##ckind', cur) then
          for _, o in ipairs(PARAM_CONTROL_OPTS) do
            if ig.Selectable(ctx, o[2], o[1] == pm.kind) then pm.kind = o[1]; perf_save('Change a control') end
          end
          ig.EndCombo(ctx)
        end
        end      -- (not for a button)

        -- a slider: which way it lies
        if c.type == 'slider' then
          ig.Text(ctx, 'Orientation')
          ig.SameLine(ctx)
          if ig.RadioButton(ctx, 'Horizontal##orient', pm.vertical ~= true) then perf_set_orientation(c, false) end
          ig.SameLine(ctx)
          if ig.RadioButton(ctx, 'Vertical##orient', pm.vertical == true) then perf_set_orientation(c, true) end
        end

        -- what is shown, and how
        local rv, v = ig.Checkbox(ctx, 'Show the name', pm.show_name == true)
        if rv then pm.show_name = v; perf_save('Change a control') end
        rv, v = ig.Checkbox(ctx, 'Show the value', pm.show_value == true)
        if rv then pm.show_value = v; perf_save('Change a control') end
        if c.type == 'valuebox' then
          rv, v = ig.Checkbox(ctx, 'Editable (double-click the box to type a value)', pm.editable == true)
          if rv then pm.editable = v; perf_save('Change a control') end
        end
        if perf_dial(c) then
          rv, v = ig.Checkbox(ctx, 'Frame', pm.frame == true)
          if rv then pm.frame = v; perf_save('Change a control') end
        end
        rv, v = ig.Checkbox(ctx, 'Color of the rack', pm.color == nil)
        if rv then
          if v then pm.color = nil else pm.color = 0x6FB4FF end
          perf_save('Change a control')
        end
        if pm.color then
          ig.SameLine(ctx)
          local rvk, col = ig.ColorEdit3(ctx, '##ccol', pm.color, ig.ColorEditFlags_NoInputs())
          if rvk then pm.color = col; perf_save('Change a control') end
        end
        if perf_dial(c) then ig.TextDisabled(ctx, 'A 1 x 1 control shows no text.') end
        -- direction, default, limits and curve: the control's own (not the parameter's)
        if txt and pm.tr and pm.idx ~= nil and perf_dial(c) then
          ig.Separator(ctx)
          local row = perf_row(c)
          local k = param_kind(tr, fxi, row)
          draw_param_row_settings(CINSP_P, tr, fxi, { guid = pm.fx, idx = pm.idx, name = pm.pname }, row, k,
                                  { update = pm.upd, find = function() return pm.row end, control = true })
        end
        if not multi and perf_midi_can(c) then perf_midi_options(c) end
      end
    end
    if c and multi then
      local same = true
      for _, k in ipairs(selection) do if k.type ~= c.type then same = false end end
      if same then perf_sync(c, snap, selection) end
    end
    draw_confirm('cinsp')
    CONFIRM_HOST = nil
    ig.End(ctx)
  end
  if confirm and confirm.host == 'cinsp' and not (vis and open) then confirm = nil end   -- closed while asking: Cancel
  if not open then S.cinsp_open = false end
end
