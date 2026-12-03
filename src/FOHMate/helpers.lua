-- FOHMate/helpers.lua: helpers.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT

---------------------------------------------------------------- helpers

WHITE, BLACK = 0xFFFFFFFF, 0x000000FF

function amp_to_db(a)
  if a <= 0.0000001 then return -150.0 end
  return 20.0 * math.log(a, 10)
end

function meter_frac(db)
  return clamp((db - METER_MIN) / (METER_MAX - METER_MIN), 0, 1)
end

function valid(tr)
  return reaper.ValidatePtr2(0, tr, 'MediaTrack*')
end

function track_name(tr)
  local _, name = reaper.GetSetMediaTrackInfo_String(tr, 'P_NAME', '', false)
  return name
end

function is_rack_name(name)
  return name:sub(1, #PREFIX):upper() == PREFIX:upper()
end

function raw_name(tr)
  local n = track_name(tr)
  if is_rack_name(n) then n = n:sub(#PREFIX + 1) end
  return (n:match('^%s*(.-)%s*$'))
end

-- colors are 0xRRGGBBAA everywhere in the panel
function mix(a, b, t)
  local function ch(c, s) return (c >> s) & 255 end
  local r = math.floor(ch(a, 24) + (ch(b, 24) - ch(a, 24)) * t + 0.5)
  local g = math.floor(ch(a, 16) + (ch(b, 16) - ch(a, 16)) * t + 0.5)
  local bl = math.floor(ch(a, 8) + (ch(b, 8) - ch(a, 8)) * t + 0.5)
  return (r << 24) | (g << 16) | (bl << 8) | 0xFF
end

function darken(rgba, f)
  return mix(rgba, BLACK, 1 - f)
end

function lum(rgba)
  return (0.2126 * ((rgba >> 24) & 255) + 0.7152 * ((rgba >> 16) & 255)
        + 0.0722 * ((rgba >> 8) & 255)) / 255
end

-- readable text on top of `bg`, keeping a hint of `tint`
function contrast_text(bg, tint)
  if lum(bg) < 0.5 then return mix(tint, WHITE, 0.85) end
  return mix(tint, BLACK, 0.85)
end

function track_rgb(tr)
  local c = reaper.GetTrackColor(tr)
  if c == 0 then return nil end
  return reaper.ColorFromNative(c & 0xFFFFFF)
end

function track_color(tr)
  local r, g, b = track_rgb(tr)
  if not r then return 0xB0B0B0FF end
  return (r << 24) | (g << 16) | (b << 8) | 0xFF
end

function set_track_rgb(tr, r, g, b)
  reaper.SetMediaTrackInfo_Value(tr, 'I_CUSTOMCOLOR',
    reaper.ColorToNative(math.floor(r), math.floor(g), math.floor(b)) | 0x1000000)
end

function clean_fx_name(name)
  name = name:gsub('^[%w_%-]+:%s*', '')
  name = name:gsub('%s*%b()$', '')
  return name
end

function fit_text(s, w)
  if ig.CalcTextSize(ctx, s) <= w then return s end
  while #s > 1 and ig.CalcTextSize(ctx, s .. '...') > w do
    s = s:sub(1, (utf8.offset(s, -1) or #s) - 1)
  end
  return s .. '...'
end

UNDO_DEPTH, UNDO_PENDING, UNDO_T = 0, nil, 0
function with_undo(label, fn)
  reaper.Undo_BeginBlock2(0)
  UNDO_DEPTH = UNDO_DEPTH + 1
  fn()
  UNDO_DEPTH = UNDO_DEPTH - 1
  reaper.Undo_EndBlock2(0, label, -1)
end

-- An edit made outside a with_undo block (the Inspector's limits, curve, list values...) gets its own
-- undo point once it has been still for half a second (so a drag or a run of wheel notches is one point,
-- not one per frame). undo_mark notes the change; undo_commit (every frame, and before an Undo) writes the point.
function undo_mark(label)
  if UNDO_DEPTH > 0 then return end
  UNDO_PENDING, UNDO_T = label, reaper.time_precise()
end

function undo_commit(force)
  if not UNDO_PENDING then return end
  if force or reaper.time_precise() - UNDO_T > 0.5 then
    reaper.Undo_OnStateChangeEx2(0, UNDO_PENDING, 1, -1)      -- 1: the track configuration (where the rows are kept)
    UNDO_PENDING = nil
  end
end

function has_mod(name)
  local mods = ig.GetKeyMods(ctx)
  local flag
  if name == 'shift' then flag = ig.Mod_Shift()
  elseif name == 'alt' then flag = ig.Mod_Alt()
  else flag = ig.Mod_Ctrl() end
  return (mods & flag) ~= 0
end

-- a modifier held now, also when the FOH-Mate window under the mouse doesn't have the keyboard focus (ImGui
-- only knows the keys of the focused window): asked of the system through js_ReaScriptAPI when it is
-- installed. For the wheel over a control, which then works without a click in the window first.
function mod_down(name)
  if has_mod(name) then return true end
  if not reaper.JS_Mouse_GetState then return false end
  local bit = (name == 'shift' and 8) or (name == 'alt' and 16) or 4      -- 4: Cmd on a Mac, Ctrl elsewhere
  return (reaper.JS_Mouse_GetState(bit) & bit) ~= 0
end

-- Cmd/Ctrl+Z and Cmd/Ctrl+Shift+Z pressed in a FOH-Mate window go to REAPER's Undo and Redo (ImGui keeps
-- the keys, so REAPER wouldn't see them). Not while typing in a box: the box has its own undo.
function pass_undo_keys()
  if not ig.IsWindowFocused(ctx, ig.FocusedFlags_AnyWindow()) or ig.IsAnyItemActive(ctx) then return end
  if has_mod('ctrl') and ig.IsKeyPressed(ctx, ig.Key_Z(), false) then
    undo_commit(true)                                        -- an edit still waiting for its point is one too
    reaper.Main_OnCommand(has_mod('shift') and 40030 or 40029, 0)     -- Edit: Redo / Edit: Undo
  end
end

-- the name of a modifier key as printed on this system's keyboard
function mod_label(name)
  if name == 'shift' then return 'Shift' end
  if name == 'alt' then return IS_MAC and 'Opt' or 'Alt' end
  return IS_MAC and 'Cmd' or 'Ctrl'
end

-- the grey help line at the bottom of the window: what the mouse can do with the
-- thing under it (or with what is being dragged). Set while drawing, shown at the end.
HINT = nil
function hint_hovered(text)
  if ig.IsItemHovered(ctx) then HINT = text end
end

-- the mouse cursor for a handle that can be grabbed and dragged (call it every frame the pointer is over the handle or drags it):
-- 'h' horizontal drag, 'v' vertical drag, 'all' free drag, 'end' the end of a line (ImGui has no crosshair: the hand, for now)
function set_drag_cursor(kind)
  local c = (kind == 'h' and ig.MouseCursor_ResizeEW) or (kind == 'v' and ig.MouseCursor_ResizeNS)
            or (kind == 'all' and ig.MouseCursor_ResizeAll) or ig.MouseCursor_Hand
  ig.SetMouseCursor(ctx, c())
end

function mouse_in(x1, y1, x2, y2)
  local mx, my = ig.GetMousePos(ctx)
  return mx >= x1 and mx <= x2 and my >= y1 and my <= y2
end

-- what is being dragged right now (a rack's guid / "guid|fxindex"); the "prev" values
-- are last frame's, so every rack can react to a drag that started in another one
drag_now_rack, drag_now_fx, drag_prev_rack, drag_prev_fx = nil, nil, nil, nil
drag_now_row, drag_prev_row = nil, nil   -- a Performance row being dragged: "rack guid|row number"
lat_over_racks = 0      -- racks over the latency limit, counted while drawing
SHOWOFF_MSG = nil       -- "N FX taken offline" after switching to Show
hover_now_rack, hover_prev_rack = nil, nil   -- rack under the pointer (guid), same idea
hot_now_fx, hot_prev_fx = nil, nil           -- FX whose name is under the pointer (guid): its Performance rows glow
row_hot_now, row_hot_prev = nil, nil         -- FX of the Performance row under the pointer (guid): it glows in its rack
row_hot_col_now, row_hot_col_prev = nil, nil -- ... in the color of that row (0xRRGGBBAA)

-- will dropping what is being dragged make a copy?
-- FX: copy key held, or dropped on another rack without the move key. Racks: copy key held.
function drag_copies()
  if drag_prev_rack then return has_mod(COPY_MOD) end
  if drag_prev_fx then
    if has_mod(COPY_MOD) then return true end
    if has_mod(MOVE_MOD) then return false end
    local src = drag_prev_fx:match('^(.-)|')
    return hover_prev_rack ~= nil and hover_prev_rack ~= src
  end
  return false
end

-- a green "+" in a circle, next to the pointer, while a drag would copy
function draw_copy_badge()
  if not drag_copies() then return end
  local fdl = ig.GetForegroundDrawList and ig.GetForegroundDrawList(ctx)
  if not fdl then return end
  local mx, my = ig.GetMousePos(ctx)
  local r = 8
  local cx, cy = mx + 14, my + 14
  ig.DrawList_AddCircleFilled(fdl, cx, cy, r + 1.5, 0x000000A0, 0)
  ig.DrawList_AddCircleFilled(fdl, cx, cy, r, COPY_BADGE, 0)
  ig.DrawList_AddLine(fdl, cx - r * 0.55, cy, cx + r * 0.55, cy, WHITE, 2)
  ig.DrawList_AddLine(fdl, cx, cy - r * 0.55, cx, cy + r * 0.55, WHITE, 2)
end

-- the drag preview of an FX: a button-shaped bar that follows the cursor
function draw_fx_ghost(name, hint, w, h)
  local x, y = ig.GetCursorScreenPos(ctx)
  local gdl = ig.GetWindowDrawList(ctx)
  ig.DrawList_AddRectFilled(gdl, x, y, x + w, y + h, (T.native[1] & 0xFFFFFF00) | 0xE6, ROUNDING)
  ig.DrawList_AddRect(gdl, x, y, x + w, y + h, T.glow, ROUNDING, 0, 2)
  local label = fit_text(name .. hint, w - 12)
  local tw = ig.CalcTextSize(ctx, label)
  ig.DrawList_AddText(gdl, x + (w - tw) / 2, y + (h - ig.GetTextLineHeight(ctx)) / 2, T.gauge_text, label)
  ig.Dummy(ctx, w, h)
end

function rack_by_guid(g)
  for _, tr in ipairs(racks) do
    if valid(tr) and reaper.GetTrackGUID(tr) == g then return tr end
  end
  return nil
end

function rack_index(tr)
  for i, t in ipairs(racks) do
    if t == tr then return i end
  end
  return nil
end

-- the window being drawn ('latlist', 'settings'; nil = Racks). A confirmation opens over the
-- window that asked for it: opened over Racks it can hide behind the other window and block
-- every FOH-Mate window until answered.
CONFIRM_HOST = nil
MAIN_CENTER, MAIN_DOCKED = nil, false   -- the Racks window, as of its last frame

-- the Racks window docked: the floating FOH-Mate windows stay in front of it and would hide its
-- boxes. Returns the open one used last (its id), or nil.
function floating_host()
  if not MAIN_DOCKED then return nil end
  local best, at = nil, -1
  for _, id in ipairs({ 'latlist', 'settings' }) do
    local st = WINSZ[id]
    if st and st.last >= FRAME - 1 and (st.focused or 0) > at then best, at = id, st.focused or 0 end
  end
  return best
end

-- How a field reads, everywhere: its caption first, then the field (the value), then its unit.
-- field_caption draws the caption and puts the field col pixels from where the caption starts (fields
-- of a group line up when they share col); tip shows over the caption too. field_unit writes the unit.
function field_caption(caption, col, tip)
  local x0 = ig.GetCursorPosX(ctx)
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, caption)
  if tip and ig.IsItemHovered(ctx) then ig.SetTooltip(ctx, tip) end
  ig.SameLine(ctx, x0 + col)
end

function field_unit(unit)
  if not unit or unit == '' then return end
  ig.SameLine(ctx, 0, 4)
  ig.AlignTextToFramePadding(ctx)
  ig.Text(ctx, unit)
end

-- a slider's format split in the number and its unit ('%d px' > '%d', 'px')
function fmt_unit(fmt)
  if not fmt then return nil, '' end
  local f, unit = fmt:match('^(%%[^%s]+)%s+(.+)$')
  if f then return f, (unit:gsub('%%%%', '%%')) end
  return fmt, ''
end

-- A section that folds, the way every one in FOH-Mate looks: its title bold and a little bigger
-- than the text (SECT_FONT_SIZE). open: unfolded at first. Returns true while it is unfolded.
-- box: while unfolded, what is under the title is lightly indented, tinted a little and framed by a very slim outline
-- (inspectors, Settings...). level: 1 for a section on its own, 2 for one inside another one's box (its title is
-- then indented and shifted in color too); a section closes every box of its own level or deeper, so sections
-- of one level are side by side. A box ends at the next section_header or at section_close(level) (closes that
-- level and the deeper ones; none given: all).
SECT_STACK = {}
function section_close(level)
  while #SECT_STACK > 0 and SECT_STACK[#SECT_STACK].level >= (level or 1) do
    local b = table.remove(SECT_STACK)
    ig.Unindent(ctx, b.ind)
    local _, y2 = ig.GetCursorScreenPos(ctx)
    y2 = y2 - 2
    if y2 > b.y then
      local dl = ig.GetWindowDrawList(ctx)
      local dark = not S.daylight
      ig.DrawList_AddRectFilled(dl, b.x, b.y, b.x + b.w, y2, dark and 0xFFFFFF0E or 0x0000000B, 4)
      ig.DrawList_AddRect(dl, b.x + 0.5, b.y + 0.5, b.x + b.w - 0.5, y2 - 0.5, dark and 0xFFFFFF2A or 0x00000034, 4, 0, 1)
    end
  end
end

function section_header(title, open, box, level)
  level = level or 1
  section_close(level)
  local pushed = push_bold(sect_font, SECT_FONT_SIZE)
  local shifted = 0
  if level > 1 then                          -- inside another box: the title's color is shifted too
    local target = S.daylight and BLACK or WHITE
    for _, id in ipairs({ ig.Col_Header(), ig.Col_HeaderHovered(), ig.Col_HeaderActive() }) do
      local c = ig.GetStyleColor(ctx, id)
      ig.PushStyleColor(ctx, id, (mix(c, target, 0.14) & 0xFFFFFF00) | (c & 0xFF))
      shifted = shifted + 1
    end
  end
  local shown = ig.CollapsingHeader(ctx, title, nil, open and ig.TreeNodeFlags_DefaultOpen() or 0)
  if shifted > 0 then ig.PopStyleColor(ctx, shifted) end
  if pushed then ig.PopFont(ctx) end
  if shown and box then
    local x, y = ig.GetCursorScreenPos(ctx)
    local ind = 8
    SECT_STACK[#SECT_STACK + 1] = { x = x, y = y + 1, w = (ig.GetContentRegionAvail(ctx)) - (level > 1 and 3 or 0), ind = ind, level = level }
    ig.Spacing(ctx)
    ig.Indent(ctx, ind)
  end
  return shown
end

-- A framed group of related items: frame_begin(title) ... frame_end(). A small grey title, the items lightly indented, a
-- very slim outline around them (the same look as the boxes of the folding sections).
FRAME_STK = {}
function frame_begin(title)
  local x, y = ig.GetCursorScreenPos(ctx)
  FRAME_STK[#FRAME_STK + 1] = { x = x, y = y, w = (ig.GetContentRegionAvail(ctx)) }
  if title then ig.TextDisabled(ctx, title) end
  ig.BeginGroup(ctx)
  ig.Indent(ctx, 6)
end

function frame_end()
  local b = table.remove(FRAME_STK)
  if not b then return end
  ig.Unindent(ctx, 6)
  ig.EndGroup(ctx)
  local _, y2 = ig.GetItemRectMax(ctx)
  local dl = ig.GetWindowDrawList(ctx)
  local dark = not S.daylight
  ig.DrawList_AddRect(dl, b.x + 0.5, b.y - 1.5, b.x + b.w - 0.5, y2 + 2.5, dark and 0xFFFFFF26 or 0x00000030, 4, 0, 1)
  ig.Dummy(ctx, 0, 3)
end

-- the room kept at the right of a box or a frame (the inspector's folding sections and framed groups): fields that stretch to
-- the edge stop this far short of it, so they never touch the outline
function box_pad() return (#SECT_STACK > 0 or #FRAME_STK > 0) and 8 or 0 end
function field_right() return -math.max(1, box_pad()) end      -- (the width for SetNextItemWidth: to the edge, less the room)

-- id: only for popups that are not critical. The box then has a "Don't show this
-- again" checkbox; once hidden, the popup is answered "yes" without showing.
-- alt: a second answer, { label = ..., fn = ... }, as a button between the first one and Cancel.
function request_confirm(text, yes, label, id, alt)
  if id and popup_hidden(id) then
    later[#later + 1] = function() yes(); last_scan = -math.huge end
    return
  end
  local host, over_main = CONFIRM_HOST, false
  if not host then
    -- asked by the Racks window: opened from a floating window when one would hide it, still centered
    -- on the Racks window
    host = floating_host() or 'main'
    over_main = host ~= 'main'
  end
  confirm = { text = text, yes = yes, label = label or 'Yes', host = host, over_main = over_main,
              id = id, dont_show = false, alt = alt }
  confirm_open = true
end

-- popups hidden with "Don't show this again" (Settings > Reset warning popups brings them back)
function popup_hidden(id)
  return S.hidden_popups[id] ~= nil
end

function hide_popup(id)
  if id == 'new_fx' then              -- that one already has its own switch: Latency > Ask to scan new FX
    S.ask_scan = false
    save_setting('askscan', '0')
    return
  end
  S.hidden_popups[id] = true
  save_hidden_popups()
end

-- returns how many came back
function reset_popups()
  local n = 0
  for _ in pairs(S.hidden_popups) do n = n + 1 end
  S.hidden_popups = {}
  save_hidden_popups()
  return n
end

