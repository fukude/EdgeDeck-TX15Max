-- BAT screen (D24, D47): the open pack so far (voltage trace with start,
-- lowest and current V/cell, then the counters), its pack number and note
-- (D15), and a hold-to-confirm END PACK for when a battery swap was not
-- detected.
--
-- Pack number: a slider 0-30 (0 = none). With the wheel: turn to focus it,
-- ENTER, turn to change, ENTER. By touch: drag. Notes: one tap sets, a
-- second tap on the same note clears it. Changes are saved with the next
-- checkpoint, 3 s after the last change.

local K = ...
local C = K.C
local S = {}

local W = K.W
local NOTES = { "OK", "crash", "test", "bad pack" }
local NOTE_TEXT = { OK = "OK", crash = "CRASH", test = "TEST", ["bad pack"] = "BAD PACK" }
local HINT_CS = 300
local TR_X, TR_Y, TR_W, TR_H = 20, 28, 196, 26     -- voltage trace

-- One value under its small grey name.
local function stat(t, key, label, x, y)
  t[#t + 1] = K.label(nil, x, y, 112, 16, label, C.dim, SMLSIZE)
  t[#t + 1] = K.label(key, x, y + 13, 112, 22, "")
end

function S.build(ctx)
  local st = ctx.st
  local t = { K.label("state", 16, 0, W - 32, 20, "", C.dim, SMLSIZE) }
  t[#t + 1] = K.panel(nil, 8, 21, W - 16, 40)
  t[#t + 1] = K.label("noTrace", 18, 32, 200, 18, "Voltage trace: after arming", C.dim, SMLSIZE)
  local tm = ctx.app.traceMod
  if tm then
    st.pts, st.rev = st.pts or tm.points(TR_X, K.TOP + TR_Y + TR_H), nil
    t[#t + 1] = K.line("trace", st.pts, C.text, 2)
  end
  stat(t, "b_v1", "V/CELL START", 232, 24)
  stat(t, "b_v2", "LOWEST", 340, 24)
  stat(t, "b_v3", "NOW", 412, 24)
  local y1, y2 = 62, 96
  stat(t, "b_t", "ARMED", 16, y1)
  stat(t, "b_n", "ARMS", 132, y1)
  stat(t, "b_mah", "USED", 248, y1)
  stat(t, "b_cells", "CELLS", 364, y1)
  stat(t, "b_lq", "LQ MIN", 16, y2)
  stat(t, "b_mg", "MARGIN MIN", 132, y2)
  stat(t, "b_dr", "LINK DROPS", 248, y2)
  stat(t, "b_fs", "FAILSAFES", 364, y2)

  -- pack number
  t[#t + 1] = K.label(nil, 16, 148, 50, 18, "PACK", C.dim, SMLSIZE)
  t[#t + 1] = { type = "slider", name = "slider", x = 62, y = 146, w = 200, min = 0, max = 30,
                color = C.dim,
                get = function() return st.packNo or 0 end,
                set = function(v) st.packNo = v; st.pending = "pack" end }
  t[#t + 1] = K.label("packNo", 272, 142, 80, 28, "", C.text, BOLD)
  t[#t + 1] = K.button("endPack", 360, 134, 112, 44, "END PACK", function() st.pending = "endHint" end,
                       { longpress = function() st.pending = "end" end, textColor = C.dim })
  -- notes
  for i, n in ipairs(NOTES) do
    t[#t + 1] = K.button("note" .. i, 8 + (i - 1) * 116, 182, 112, 46, NOTE_TEXT[n],
                         function() st.pending = "note"; st.pendingArg = n end)
  end
  return t
end

local function stateText(ctx)
  local s, st, now = ctx.app.session, ctx.st, ctx.now
  if st.hint and now < st.hintUntil then return st.hint, C.text end
  local pk = s.pk
  if not pk then
    if s.lastRow then
      local time, model = string.match(s.lastRow, "^[^,]*,[^,]*,([^,]*),([^,]*),")
      return "No pack connected. Last logged: " .. (time or "") .. "  " .. (model or ""), C.dim
    end
    return "No pack connected", C.dim
  end
  if not s.linkUp and s.downSince then
    local left = (ctx.app.sessionMod.LINK_END_CS - (now - s.downSince)) // 100
    if left < 0 then left = 0 end
    return string.format("No link: this pack is logged in %d s unless the quad reconnects", left), C.warn
  end
  if pk.armed then return "In flight", C.text end
  if pk.everArmed then return "Landed. Set the pack number and a note, then unplug.", C.dim end
  return "Connected, not flown yet", C.dim
end

local KEYS = { "b_t", "b_n", "b_mah", "b_cells", "b_v1", "b_v2", "b_v3", "b_lq", "b_mg", "b_dr", "b_fs" }

local function updateTrace(ctx, v, crit)
  local tr, st = ctx.app.trace, ctx.st
  local on = tr ~= nil and tr.n > 1 and tr.pk == ctx.app.session.pk
  K.show(v, "trace", on); K.show(v, "noTrace", not on)
  if not on or st.rev == tr.rev then return end
  st.rev = tr.rev
  tr.draw(st.pts, TR_X, K.TOP + TR_Y, TR_W, TR_H, crit, K.CELL_FULL)
  local r = v.refs.trace
  if r then r:set({ pts = st.pts }) end
end

function S.update(ctx)
  local v, s, now = ctx.view, ctx.app.session, ctx.now
  local pk = s.pk
  -- a new pack starts without number and note
  if pk ~= ctx.st.packRef then
    ctx.st.packRef = pk
    ctx.st.packNo = pk and pk.pack or 0
  end
  local txt, col = stateText(ctx)
  K.text(v, "state", txt); K.color(v, "state", col)
  local warn, crit = ctx.app.pack.thresholds(pk and pk.cells, ctx.opts.CellWarn, ctx.opts.CellCrit)
  updateTrace(ctx, v, crit)
  if pk then
    K.text(v, "b_t", K.mmss(s.armedS(now)))
    K.text(v, "b_n", tostring(pk.arms))
    local mah = s.mah()
    K.text(v, "b_mah", K.num(mah) and (K.i0(mah) .. " mAh") or "-")
    K.text(v, "b_cells", pk.cells and (pk.cells .. "S") or "-")
    K.text(v, "b_v1", K.f2(pk.vStart))
    K.text(v, "b_v2", K.f2(pk.vMin)); K.color(v, "b_v2", K.lowColor(pk.vMin, warn, crit))
    K.text(v, "b_v3", K.f2(s.vcell)); K.color(v, "b_v3", K.lowColor(s.vcell, warn, crit))
    K.text(v, "b_lq", K.num(pk.lqMin) and (K.i0(pk.lqMin) .. " %") or "-")
    K.text(v, "b_mg", K.num(pk.marginMin) and (K.i0(pk.marginMin) .. " dB") or "-")
    K.text(v, "b_dr", tostring(pk.drops))
    K.text(v, "b_fs", pk.hasFM and tostring(pk.failsafes) or "-")
  else
    for _, k in ipairs(KEYS) do K.text(v, k, "-") end
  end
  local n = ctx.st.packNo or 0
  K.text(v, "packNo", (n > 0) and ("No. " .. n) or "none")
  K.color(v, "packNo", (n > 0) and C.text or C.dim)
  for i, note in ipairs(NOTES) do
    K.color(v, "note" .. i, (pk and pk.note == note) and K.ACCENT or C.panel)
  end
  K.color(v, "endPack", (pk and not pk.armed) and C.panel or C.bg)
end

local function hint(ctx, text)
  ctx.st.hint, ctx.st.hintUntil = text, ctx.now + HINT_CS
end

-- Pending actions recorded by the buttons and the slider.
function S.action(ctx, kind, arg)
  local s, now = ctx.app.session, ctx.now
  local pk = s.pk
  if kind == "pack" then
    if pk then s.setLabel(ctx.st.packNo or 0, nil, now) end
  elseif kind == "note" then
    if pk then s.setLabel(nil, (pk.note == arg) and "" or arg, now) end
  elseif kind == "endHint" then
    if not pk then hint(ctx, "No pack to end")
    elseif pk.armed then hint(ctx, "Land and disarm first")
    else hint(ctx, "Hold END PACK to log this pack now and start a new one") end
  elseif kind == "end" then
    if not pk then hint(ctx, "No pack to end")
    elseif pk.armed then hint(ctx, "Land and disarm first")
    else
      local row = s.endPack("manual", now)
      hint(ctx, row and "Pack logged. A new pack starts now." or "Pack ended (never armed, not logged)")
    end
  end
  return false
end

return S
