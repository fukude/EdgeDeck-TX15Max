-- FLY screen (D23, D47). Disarmed: one large status line from Betaflight and
-- the preflight checks (pack, link, GPS, logging), each with a coloured
-- marker, the value in plain text and, where it helps, a thin gauge. Armed:
-- three large tiles (V/cell, armed time, LQ) with a gauge and the lowest
-- value so far, a row of smaller ones (signal margin, current and mAh, TX
-- power) and the pack's voltage trace. An alert takes the trace's place as a
-- banner (tap: quiet for 30 s), a lost link takes the place of both. Both
-- layouts are built when FLY opens and arming only switches which is visible.

local K = ...
local C = K.C
local S = {}

local W = K.W
local ROWS = { "pack", "link", "gps", "log" }
local ROW_KEYS = { pack = "PACK", link = "LINK", gps = "GPS", log = "LOG" }
local GPS_SATS_OK = 8                  -- Betaflight's GPS rescue default
local GPS_SATS_FULL = 16               -- a full satellite gauge
local GAUGE_X, GAUGE_W, GAUGE_H = 352, 108, 6
local TILE_W = 152
local BAR_W, BAR_H = 132, 5            -- gauges in the large tiles
local TR_X, TR_Y, TR_W, TR_H = 96, 195, 362, 24   -- voltage trace

local function isArmed(ctx)
  local pk = ctx.app.session.pk
  return pk ~= nil and pk.armed
end

local function buildPre()
  local pre = {
    K.label("status", 16, 4, W - 32, 40, "", C.text, DBLSIZE),
    K.label("sub", 16, 44, W - 32, 20, "", C.dim, SMLSIZE),
  }
  for i, key in ipairs(ROWS) do
    local y = 70 + (i - 1) * 39
    pre[#pre + 1] = K.panel("r_" .. key, 8, y, W - 16, 35)
    pre[#pre + 1] = K.rect("m_" .. key, 14, y + 9, 3, 17, C.line)
    pre[#pre + 1] = K.label("k_" .. key, 26, y + 9, 56, 20, ROW_KEYS[key], C.dim, SMLSIZE)
    pre[#pre + 1] = K.label("c_" .. key, 86, y + 6, (key == "log") and 240 or 262, 26, "")
    if key == "log" then
      pre[#pre + 1] = K.label("last", 326, y + 9, 134, 20, "", C.dim, SMLSIZE, RIGHT)
    else
      K.gauge(pre, "g_" .. key, GAUGE_X, y + 15, GAUGE_W, GAUGE_H)
    end
  end
  return pre
end

local function buildLive(ctx)
  local live = {}
  local tiles = { { "v", "V / CELL" }, { "t", "ARMED" }, { "q", "LQ %" } }
  for i, t in ipairs(tiles) do
    local x = 8 + (i - 1) * 156
    live[#live + 1] = K.panel(nil, x, 4, TILE_W, 124)
    live[#live + 1] = K.label(nil, x + 10, 8, 132, 18, t[2], C.dim, SMLSIZE)
    live[#live + 1] = K.label("t_" .. t[1], x + 2, 26, 148, 72, "", C.text, XXLSIZE, CENTER)
    live[#live + 1] = K.label("n_" .. t[1], x + 10, 107, 132, 18, "", C.dim, SMLSIZE)
    if t[1] ~= "t" then K.gauge(live, "b_" .. t[1], x + 10, 99, BAR_W, BAR_H) end
  end
  local small = { { "m", "MARGIN" }, { "a", "CURRENT" }, { "p", "TX POWER" } }
  for i, t in ipairs(small) do
    local x = 8 + (i - 1) * 156
    live[#live + 1] = K.panel(nil, x, 134, TILE_W, 50)
    live[#live + 1] = K.label(nil, x + 10, 137, 132, 16, t[2], C.dim, SMLSIZE)
    live[#live + 1] = K.label("s_" .. t[1], x + 10, 154, 136, 26, "")
  end
  -- voltage trace; the link banner takes its place when needed
  live[#live + 1] = K.panel("trBg", 8, 190, W - 16, 34)
  live[#live + 1] = K.label("trK", 18, 199, 72, 18, "VOLTAGE", C.dim, SMLSIZE)
  local tm = ctx.app.traceMod
  if tm then
    ctx.st.pts, ctx.st.rev = ctx.st.pts or tm.points(TR_X, K.TOP + TR_Y + TR_H), nil
    live[#live + 1] = K.line("trace", ctx.st.pts, C.text, 2)
    live[#live + 1] = K.rect("trDot", TR_X, TR_Y, 6, 6, K.ACCENT)
    live[#live].rounded = 3
  end
  live[#live + 1] = K.rect("bannerBg", 8, 190, W - 16, 34, C.crit)
  live[#live].rounded = 4
  live[#live + 1] = K.label("banner", 8, 195, W - 16, 26, "", C.white, BOLD, CENTER)
  local st = ctx.st
  live[#live + 1] = K.button("alert", 8, 186, W - 16, 41, "", function() st.pending = "snooze" end,
                             { color = C.warn, textColor = C.black, font = BOLD })
  return live
end

-- Both layouts are built together; arming only hides one and shows the
-- other (no rebuild while armed, plan ground rule 3).
function S.build(ctx)
  local st = ctx.st
  local t = {}
  st.preNames, st.liveNames, st.shownLive = {}, {}, nil
  for i, n in ipairs(buildPre()) do
    n.name = n.name or ("_p" .. i)
    st.preNames[#st.preNames + 1] = n.name
    t[#t + 1] = n
  end
  for i, n in ipairs(buildLive(ctx)) do
    n.name = n.name or ("_l" .. i)
    st.liveNames[#st.liveNames + 1] = n.name
    t[#t + 1] = n
  end
  return t
end

-- Status line and colour while disarmed.
local function status(ctx)
  local s, snap = ctx.app.session, ctx.app.sensors.snap
  if not s.linkUp then
    local sub = s.downSince and string.format("No link for %d s", (ctx.now - s.downSince) // 100)
                or "Waiting for the quad"
    return "NO TELEMETRY", C.dim, sub
  end
  if snap.has.fm then
    local fm = snap.fm
    if not fm then return "CONNECTED", C.text, "Waiting for the flight mode" end
    if fm == "!FS!" then return "FAILSAFE", C.crit, "Betaflight reports failsafe" end
    -- Betaflight up to 4.5 puts the reason in the text and still ends it in
    -- "*": "!ERR*" = arming blocked (up to 4.4), "WAIT*" = no GPS fix yet.
    local old = string.sub(fm, 1, 4)
    if old == "!ERR" then return "ARMING BLOCKED", C.warn, "See Betaflight's arming flags" end
    if old == "WAIT" then return "WAITING FOR GPS", C.warn, "No GPS fix yet" end
    local last = string.sub(fm, -1)
    if last == "*" then return "READY", C.ready, "Flight mode " .. fm end
    if last == "!" then return "ARMING BLOCKED", C.warn, "Flight mode " .. fm .. "  (see Betaflight's arming flags)" end
    if last == "?" then return "WAITING FOR GPS", C.warn, "Flight mode " .. fm end
    return "CONNECTED", C.text, "Flight mode " .. fm
  end
  if s.armSource == "switch" then return "CONNECTED", C.text, "Arms with the Arm switch (no flight-mode sensor)" end
  if s.armSource == "current" then return "CONNECTED", C.text, "Arms when current exceeds 1 A (no flight-mode sensor)" end
  if snap.has.rfmd then       -- sensors were discovered, but none from Betaflight
    return "CONNECTED", C.text, "No FM sensor: discover again, or turn on Telemetry in Betaflight"
  end
  return "CONNECTED", C.text, "No arm signal: discover sensors in Model > Telemetry"
end

-- Each check returns its text, the colour of its marker and gauge, and how
-- full the gauge is (nil: empty).
local function packCheck(ctx)
  local s, snap = ctx.app.session, ctx.app.sensors.snap
  local pk = s.pk
  if not s.linkUp or not pk then return "-", C.line end
  if not snap.has.v then return "No voltage sensor", C.dim end
  local vc = s.vcell
  if not vc or not pk.cells then return "Measuring...", C.dim end
  local warn, crit = ctx.app.pack.thresholds(pk.cells, ctx.opts.CellWarn, ctx.opts.CellCrit)
  local txt = string.format("%dS   %.2f V/cell", pk.cells, vc)
  local frac = K.cellFrac(vc, crit)
  if vc < crit then return txt .. "   low", C.crit, frac end
  if vc < warn then return txt .. "   low", C.warn, frac end
  if vc >= 4.10 then return txt .. "   full", C.ready, frac end
  return txt .. "   used", C.warn, frac
end

local function linkCheck(ctx)
  local s, snap = ctx.app.session, ctx.app.sensors.snap
  if not s.linkUp then return "-", C.line end
  local o = ctx.opts
  local parts = { "LQ " .. K.i0(snap.lq) .. " %" }
  if s.rate then parts[#parts + 1] = s.rate end
  if s.margin then parts[#parts + 1] = "margin " .. K.i0(s.margin) .. " dB" end
  local col = K.lowColor(snap.lq, o.LQWarn, o.LQCrit, C.ready)
  if s.margin then
    local mc = K.lowColor(s.margin, o.MarginWarn, o.MarginCrit, C.ready)
    if mc == C.crit or (mc == C.warn and col ~= C.crit) then col = mc end
  end
  return table.concat(parts, "   "), col, K.num(snap.lq) and snap.lq / 100 or nil
end

local function gpsCheck(ctx)
  local snap = ctx.app.sensors.snap
  if not ctx.app.session.linkUp then return "-", C.line end
  local n = snap.sats
  if not K.num(n) then return "No GPS data", C.dim end
  local frac = n / GPS_SATS_FULL
  if n >= GPS_SATS_OK then return K.i0(n) .. " satellites", C.ready, frac end
  return K.i0(n) .. " satellites (rescue needs " .. GPS_SATS_OK .. ")", C.warn, frac
end

local function logCheck(ctx)
  local st = ctx.app.store
  if st.err then return "SD card: " .. st.err, C.crit end
  local n = st.appended
  return "OK   " .. n .. (n == 1 and " pack" or " packs") .. " since start-up", C.ready
end

-- The pack logged last, e.g. "last 5:01, 3.55 V" (lowest V/cell).
local function lastPack(ctx)
  local row = ctx.app.session.lastRow
  if not row or ctx.app.store.err then return "" end
  local st = ctx.st
  if st.lastRow ~= row then
    st.lastRow = row
    local f = ctx.app.logreadMod.fields(row)
    local vmin = tonumber(f[10])
    st.lastText = "last " .. K.mmss(tonumber(f[6])) .. (vmin and string.format(", %.2f V", vmin) or "")
  end
  return st.lastText
end

local function updatePre(ctx, v)
  local txt, col, sub = status(ctx)
  K.text(v, "status", txt); K.color(v, "status", col)
  K.text(v, "sub", sub)
  for _, key in ipairs(ROWS) do
    local t, c, frac
    if key == "pack" then t, c, frac = packCheck(ctx)
    elseif key == "link" then t, c, frac = linkCheck(ctx)
    elseif key == "gps" then t, c, frac = gpsCheck(ctx)
    else t, c = logCheck(ctx) end
    K.text(v, "c_" .. key, t)
    -- plain text unless something is wrong; the marker carries the state
    K.color(v, "c_" .. key, (c == C.crit or c == C.warn) and c or (c == C.ready and C.text or C.dim))
    K.color(v, "m_" .. key, c)
    if key ~= "log" then K.fill(v, "g_" .. key, frac, GAUGE_W, GAUGE_H, c) end
  end
  K.text(v, "last", lastPack(ctx))
  local hasGps = ctx.app.sensors.snap.has.gps ~= nil
  for _, p in ipairs({ "r_gps", "m_gps", "k_gps", "c_gps", "g_gps_bg" }) do K.show(v, p, hasGps) end
  if not hasGps then K.show(v, "g_gps", false) end
end

local function updateTrace(ctx, v, crit, hidden)
  local tr, st = ctx.app.trace, ctx.st
  local on = tr ~= nil and tr.n > 1 and not hidden
  K.show(v, "trace", on); K.show(v, "trDot", on)
  K.show(v, "trBg", not hidden); K.show(v, "trK", not hidden)
  if not on or st.rev == tr.rev then return end
  st.rev = tr.rev
  local px, py = tr.draw(st.pts, TR_X, K.TOP + TR_Y, TR_W, TR_H, crit, K.CELL_FULL)
  local r = v.refs.trace
  if r then r:set({ pts = st.pts }) end
  r = v.refs.trDot
  if r then r:set({ x = px - 3, y = py - 3 }) end
end

local ALERT_TEXT = {
  volt = { "PACK LOW   %.2f V/cell", "LAND NOW   %.2f V/cell" },
  lq = { "LINK WEAK   LQ %.0f %%", "LINK CRITICAL   LQ %.0f %%" },
  margin = { "SIGNAL WEAK   %.0f dB left", "SIGNAL CRITICAL   %.0f dB left" },
}

-- The alert banner: amber for a warning, flashing red when critical.
local function updateAlert(ctx, v, lost)
  local al = ctx.app.alerts
  local top = al and al.top
  local on = top ~= nil and top.value ~= nil and not lost
  K.show(v, "alert", on)
  if not on then return false end
  K.text(v, "alert", string.format(ALERT_TEXT[top.key][top.level], top.value))
  local crit = top.level > 1
  local dark = crit and (ctx.now // 40) % 2 == 1
  K.color(v, "alert", crit and (dark and C.critDark or C.crit) or C.warn)
  K.prop(v, "alert", "textColor", crit and C.white or C.black)
  return true
end

local function updateLive(ctx, v)
  local s, snap, o = ctx.app.session, ctx.app.sensors.snap, ctx.opts
  local pk = s.pk
  local vc = s.vcell
  local warn, crit = ctx.app.pack.thresholds(pk and pk.cells, o.CellWarn, o.CellCrit)
  local vcol = K.lowColor(vc, warn, crit)
  K.text(v, "t_v", K.f2(vc)); K.color(v, "t_v", vcol)
  K.fill(v, "b_v", K.cellFrac(vc, crit), BAR_W, BAR_H, vcol)
  local vmin = pk and pk.vMin
  K.text(v, "n_v", K.num(vmin) and ("lowest " .. K.f2(vmin)) or "")
  K.color(v, "n_v", K.lowColor(vmin, warn, crit, C.dim))
  K.text(v, "t_t", K.mmss(s.armedS(ctx.now)))
  local arms = pk and pk.arms or 0
  K.text(v, "n_t", (snap.fm or "") .. ((arms > 1) and ("   arm " .. arms) or ""))
  local lq = s.linkUp and snap.lq or nil
  local qcol = K.lowColor(lq, o.LQWarn, o.LQCrit)
  K.text(v, "t_q", K.i0(lq)); K.color(v, "t_q", qcol)
  K.fill(v, "b_q", lq and lq / 100, BAR_W, BAR_H, qcol)
  local qmin = pk and pk.lqMin
  K.text(v, "n_q", K.num(qmin) and ("lowest " .. K.i0(qmin)) or "")
  K.color(v, "n_q", K.lowColor(qmin, o.LQWarn, o.LQCrit, C.dim))
  local m = s.linkUp and s.margin or nil
  K.text(v, "s_m", m and (K.i0(m) .. " dB") or "-")
  K.color(v, "s_m", K.lowColor(m, o.MarginWarn, o.MarginCrit))
  local a, mah = snap.a, s.mah()
  local at = {}
  if K.num(a) then at[#at + 1] = K.f1(a) .. " A" end
  if K.num(mah) then at[#at + 1] = K.i0(mah) .. " mAh" end
  K.text(v, "s_a", #at > 0 and table.concat(at, "   ") or "-")
  K.text(v, "s_p", K.num(snap.tpwr) and (K.i0(snap.tpwr) .. " mW") or "-")
  local lost = pk and pk.suspended and s.downSince
  if lost then K.text(v, "banner", string.format("LINK LOST  %d s", (ctx.now - s.downSince) // 100)) end
  updateTrace(ctx, v, crit, updateAlert(ctx, v, lost) or lost)
  K.show(v, "bannerBg", lost); K.show(v, "banner", lost)
end

function S.update(ctx)
  local v, st = ctx.view, ctx.st
  local armed = isArmed(ctx)
  if st.shownLive ~= armed then
    st.shownLive = armed
    for _, name in ipairs(st.preNames) do K.show(v, name, not armed) end
    for _, name in ipairs(st.liveNames) do K.show(v, name, armed) end
  end
  if armed then updateLive(ctx, v) else updatePre(ctx, v) end
  return false
end

function S.action(ctx, kind)
  if kind == "snooze" and ctx.app.alerts then ctx.app.alerts.snooze(ctx.now) end
  return false
end

return S
