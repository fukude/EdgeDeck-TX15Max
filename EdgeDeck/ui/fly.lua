-- FLY screen (D23). Disarmed: one large status line from Betaflight and the
-- preflight checks (pack, link, GPS, logging). Armed: three large tiles
-- (V/cell, armed time, LQ) and a row of smaller ones (signal margin,
-- current and mAh, TX power). Both layouts are built when FLY opens and
-- arming only switches which one is visible.

local K = ...
local C = K.C
local S = {}

local W = K.W
local ROWS = { "pack", "link", "gps", "log" }
local ROW_KEYS = { pack = "PACK", link = "LINK", gps = "GPS", log = "LOG" }
local GPS_SATS_OK = 8                  -- Betaflight's GPS rescue default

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
    pre[#pre + 1] = K.rect("r_" .. key, 8, y, W - 16, 35, C.panel)
    pre[#pre + 1] = K.label("k_" .. key, 18, y + 9, 64, 20, ROW_KEYS[key], C.dim, SMLSIZE)
    pre[#pre + 1] = K.label("c_" .. key, 86, y + 6, W - 104, 26, "")
  end
  return pre
end

local function buildLive()
  local live = {}
  local tiles = { { "v", "V / CELL" }, { "t", "ARMED" }, { "q", "LQ %" } }
  for i, t in ipairs(tiles) do
    local x = 8 + (i - 1) * 156
    live[#live + 1] = K.rect(nil, x, 4, 152, 124, C.panel)
    live[#live + 1] = K.label(nil, x + 10, 8, 132, 18, t[2], C.dim, SMLSIZE)
    live[#live + 1] = K.label("t_" .. t[1], x + 2, 34, 148, 80, "", C.text, XXLSIZE, CENTER)
  end
  local small = { { "m", "MARGIN" }, { "a", "CURRENT" }, { "p", "TX POWER" } }
  for i, t in ipairs(small) do
    local x = 8 + (i - 1) * 156
    live[#live + 1] = K.rect(nil, x, 134, 152, 50, C.panel)
    live[#live + 1] = K.label(nil, x + 10, 137, 132, 16, t[2], C.dim, SMLSIZE)
    live[#live + 1] = K.label("s_" .. t[1], x + 10, 154, 136, 26, "")
  end
  live[#live + 1] = K.rect("bannerBg", 8, 190, W - 16, 34, C.crit)
  live[#live + 1] = K.label("banner", 8, 195, W - 16, 26, "", C.white, BOLD, CENTER)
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
  for i, n in ipairs(buildLive()) do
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

local function packCheck(ctx)
  local s, snap = ctx.app.session, ctx.app.sensors.snap
  local pk = s.pk
  if not s.linkUp or not pk then return "-", C.dim end
  if not snap.has.v then return "No voltage sensor", C.dim end
  local vc = s.vcell
  if not vc or not pk.cells then return "Measuring...", C.dim end
  local warn, crit = ctx.app.pack.thresholds(pk.cells, ctx.opts.CellWarn, ctx.opts.CellCrit)
  local txt = string.format("%dS   %.2f V/cell", pk.cells, vc)
  if vc < crit then return txt .. "   low", C.crit end
  if vc < warn then return txt .. "   low", C.warn end
  if vc >= 4.10 then return txt .. "   full", C.ready end
  return txt .. "   used", C.warn
end

local function linkCheck(ctx)
  local s, snap = ctx.app.session, ctx.app.sensors.snap
  if not s.linkUp then return "-", C.dim end
  local o = ctx.opts
  local parts = { "LQ " .. K.i0(snap.lq) .. " %" }
  if s.rate then parts[#parts + 1] = s.rate end
  if s.margin then parts[#parts + 1] = "margin " .. K.i0(s.margin) .. " dB" end
  local col = K.lowColor(snap.lq, o.LQWarn, o.LQCrit, C.ready)
  if s.margin then
    local mc = K.lowColor(s.margin, o.MarginWarn, o.MarginCrit, C.ready)
    if mc == C.crit or (mc == C.warn and col ~= C.crit) then col = mc end
  end
  return table.concat(parts, "   "), col
end

local function gpsCheck(ctx)
  local snap = ctx.app.sensors.snap
  if not ctx.app.session.linkUp then return "-", C.dim end
  local n = snap.sats
  if not K.num(n) then return "No GPS data", C.dim end
  if n >= GPS_SATS_OK then return K.i0(n) .. " satellites", C.ready end
  return K.i0(n) .. " satellites (rescue needs " .. GPS_SATS_OK .. ")", C.warn
end

local function logCheck(ctx)
  local st = ctx.app.store
  if st.err then return "SD card: " .. st.err, C.crit end
  local n = st.appended
  return "OK   " .. n .. (n == 1 and " pack" or " packs") .. " logged since start-up", C.ready
end

local function updatePre(ctx, v)
  local txt, col, sub = status(ctx)
  K.text(v, "status", txt); K.color(v, "status", col)
  K.text(v, "sub", sub)
  local hasGps = ctx.app.sensors.snap.has.gps ~= nil
  for _, key in ipairs(ROWS) do
    local t, c
    if key == "pack" then t, c = packCheck(ctx)
    elseif key == "link" then t, c = linkCheck(ctx)
    elseif key == "gps" then t, c = gpsCheck(ctx)
    else t, c = logCheck(ctx) end
    K.text(v, "c_" .. key, t); K.color(v, "c_" .. key, c)
  end
  K.show(v, "r_gps", hasGps); K.show(v, "k_gps", hasGps); K.show(v, "c_gps", hasGps)
end

local function updateLive(ctx, v)
  local s, snap, o = ctx.app.session, ctx.app.sensors.snap, ctx.opts
  local pk = s.pk
  local vc = s.vcell
  local warn, crit = ctx.app.pack.thresholds(pk and pk.cells, o.CellWarn, o.CellCrit)
  K.text(v, "t_v", K.f2(vc)); K.color(v, "t_v", K.lowColor(vc, warn, crit))
  K.text(v, "t_t", K.mmss(s.armedS(ctx.now)))
  local lq = s.linkUp and snap.lq or nil
  K.text(v, "t_q", K.i0(lq)); K.color(v, "t_q", K.lowColor(lq, o.LQWarn, o.LQCrit))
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

return S
