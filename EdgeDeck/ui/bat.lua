-- BAT screen (D24): the open pack so far, its pack number and note (D15),
-- and a hold-to-confirm END PACK for when a battery swap was not detected.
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

local function stat(t, key, label, x, y, w, kw)
  t[#t + 1] = K.label(nil, x, y + 3, kw or 96, 18, label, C.dim, SMLSIZE)
  t[#t + 1] = K.label(key, x + (kw or 96), y, w - (kw or 96), 22, "")
end

function S.build(ctx)
  local st = ctx.st
  local t = { K.label("state", 16, 0, W - 32, 20, "", C.dim, SMLSIZE) }
  local y0, dy = 22, 21
  stat(t, "b_t", "ARMED", 16, y0, 224)
  stat(t, "b_n", "ARMS", 248, y0, 216)
  stat(t, "b_mah", "USED", 16, y0 + dy, 224)
  stat(t, "b_cells", "CELLS", 248, y0 + dy, 216)
  stat(t, "b_vc", "V/CELL  start, lowest, now", 16, y0 + 2 * dy, W - 32, 232)
  stat(t, "b_lq", "LQ MIN", 16, y0 + 3 * dy, 224)
  stat(t, "b_mg", "MARGIN MIN", 248, y0 + 3 * dy, 216)
  stat(t, "b_dr", "LINK DROPS", 16, y0 + 4 * dy, 224)
  stat(t, "b_fs", "FAILSAFES", 248, y0 + 4 * dy, 216)

  -- pack number
  t[#t + 1] = K.label(nil, 16, 144, 50, 18, "PACK", C.dim, SMLSIZE)
  t[#t + 1] = { type = "slider", name = "slider", x = 62, y = 142, w = 200, min = 0, max = 30,
                color = C.dim,
                get = function() return st.packNo or 0 end,
                set = function(v) st.packNo = v; st.pending = "pack" end }
  t[#t + 1] = K.label("packNo", 272, 138, 80, 28, "", C.text, BOLD)
  t[#t + 1] = K.button("endPack", 360, 130, 112, 46, "END PACK", function() st.pending = "endHint" end,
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
  if pk then
    K.text(v, "b_t", K.mmss(s.armedS(now)))
    K.text(v, "b_n", tostring(pk.arms))
    local mah = s.mah()
    K.text(v, "b_mah", K.num(mah) and (K.i0(mah) .. " mAh") or "-")
    K.text(v, "b_cells", pk.cells and (pk.cells .. "S") or "-")
    K.text(v, "b_vc", K.f2(pk.vStart) .. "   " .. K.f2(pk.vMin) .. "   " .. K.f2(s.vcell))
    K.text(v, "b_lq", K.num(pk.lqMin) and (K.i0(pk.lqMin) .. " %") or "-")
    K.text(v, "b_mg", K.num(pk.marginMin) and (K.i0(pk.marginMin) .. " dB") or "-")
    K.text(v, "b_dr", tostring(pk.drops))
    K.text(v, "b_fs", pk.hasFM and tostring(pk.failsafes) or "-")
  else
    for _, k in ipairs({ "b_t", "b_n", "b_mah", "b_cells", "b_vc", "b_lq", "b_mg", "b_dr", "b_fs" }) do
      K.text(v, k, "-")
    end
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
