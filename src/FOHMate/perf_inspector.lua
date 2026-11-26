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

function perf_open_cinsp()
  S.cinsp_open = true
  raise_window('perf_cinsp')
end

-- "Rack > FX > Parameter" for what a control is linked to, nil when it is not linked or it is not there any more
function perf_link_text(pm)
  local tr = pm.tr and perf_track(pm.tr)
  local fxi = tr and fx_guid_map(tr)[pm.fx]
  if not fxi then return nil end
  local _, fxname = reaper.TrackFX_GetFXName(tr, fxi, '')
  return ('%s  >  %s  >  %s'):format(raw_name(tr), clean_fx_name(fxname), pm.pname), tr, fxi
end

function draw_perf_cinsp()
  if not S.cinsp_open then return end
  if not S.design then S.cinsp_open = false; return end
  local vis, open = begin_window('perf_cinsp', 'Control inspector', 340, 300, true)
  if vis then
    local c = perf_find(PERF_SEL)
    if not c then
      ig.TextDisabled(ctx, 'Select a control on the Performance panel.')
    else
      local pm = c.params
      local pushed = push_bold(head_font, HEAD_FONT_SIZE)
      ig.Text(ctx, ('%s  %s'):format(CTL_TYPES[c.type].name, c.id))
      if pushed then ig.PopFont(ctx) end
      local pg = perf_page(c.page)
      ig.TextDisabled(ctx, pg and ('On the page "%s"'):format(pg.name) or '')
      ig.Separator(ctx)
      if c.type ~= 'encoder' then
        ig.TextWrapped(ctx, 'This kind of control can not be linked to a parameter yet. For now only the encoder can.')
      else
        ig.Text(ctx, 'Parameter')
        local txt, tr, fxi = nil, nil, nil
        if pm.tr then txt, tr, fxi = perf_link_text(pm) end
        if txt then
          ig.TextWrapped(ctx, txt)
          local _, v = reaper.TrackFX_GetFormattedParamValue(tr, fxi, pm.idx)
          ig.TextDisabled(ctx, ('Value now: %s'):format(v or ''))
        elseif pm.tr then
          ig.TextColored(ctx, 0xFF6060FF, ('%s: not there any more (the FX or the rack was removed or changed).'):format(pm.pname or ''))
        else
          ig.TextDisabled(ctx, 'No parameter linked yet.')
        end
        if ig.Button(ctx, 'Choose parameter...') then perf_open_cpick(c) end
        ig.SameLine(ctx)
        local unlinked = not pm.tr
        if unlinked and ig.BeginDisabled then ig.BeginDisabled(ctx, true) end
        if ig.Button(ctx, 'Unlink') then
          pm.tr, pm.fx, pm.idx, pm.pname = nil, nil, nil, nil
          perf_save()
        end
        if unlinked and ig.EndDisabled then ig.EndDisabled(ctx) end
      end
    end
    ig.End(ctx)
  end
  if not open then S.cinsp_open = false end
end
