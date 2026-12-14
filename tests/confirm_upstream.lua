-- Confirms (or refutes) the upstream bugs listed in docs/TX15MAX_PLAN.md §5
-- by running the unmodified upstream widget in the TX15 rig.
--
-- Run from the repo root:  tests/run.sh confirm_upstream
-- It never fails the run; it prints what it observed.

package.path = "tests/?.lua;" .. package.path
local edgetx = require("rig.edgetx")
local cpu = require("rig.cpu")

local MAIN = arg and arg[1] or "tests/upstream/EdgeDeck/main.lua"
local LOG = "/WIDGETS/EdgeDeck/sessions.log"
local GPSF = "/WIDGETS/EdgeDeck/gps_last.txt"

local function options()
  return { AccentColor = 0x3366ff, LQ_Warn = 80, LQ_Crit = 50, RSSI_Warn = -98,
           RSSI_Crit = -103, CellV_Warn = 350, CellV_Crit = 330, Audio = 2,
           AutoTab = 0 }
end

local function boot(o)
  o = o or {}
  local rt = edgetx.new({ profile = o.profile or "tx15", fullScreen = o.fullScreen,
                          root = "tests/upstream/EdgeDeck/" })
  if o.seed then o.seed(rt) end
  rt.load(MAIN)
  rt.create(options())
  return rt
end

local function seedLog(rt, n)
  local lines = {}
  local base = os.time({ year = 2026, month = 1, day = 1, hour = 9 })
  for i = n, 1, -1 do -- newest first, like upstream writes it
    lines[#lines + 1] = table.concat({
      os.date("%Y%m%d-%H%M%S", base + i * 3600),
      tostring(180 + i % 120), tostring(600 + i % 700), tostring(40 + i % 60),
      tostring(-70 - i % 40), string.format("%.2f", 13.2 + (i % 10) / 10),
      string.format("%.1f", 30 + i % 40), "0", "0", "0", "250", "500", "", "",
    }, ",")
  end
  rt.fs.put(LOG, table.concat(lines, "\n") .. "\n")
end

local function quadOn(rt)
  rt.setSensors({ RQly = 100, ["1RSS"] = -60, RxBt = 16.4, Curr = 0.4,
                  Capa = 0, TPWR = 100, RFMD = 29, FM = "AIR*" })
end

local function fly(rt, seconds, kind)
  rt.setSensors({ FM = "AIR", Curr = 14.0 })
  local capa = 0
  rt.run(seconds, { kind = kind, each = function(r)
    capa = capa + 1
    r.setSensors({ Capa = capa })
  end })
end

local function lineCount(rt)
  local l = rt.fs.lines(LOG)
  return l and #l or 0
end

local out = {}
local function say(fmt, ...) out[#out + 1] = string.format(fmt, ...) end

-- ---------------------------------------------------------------------------
say("# Upstream EdgeDeck on a simulated TX15 (480x320, EdgeTX 2.12.6)")
say("")
say("Budget: EdgeTX raises CPU limit at %d instructions per call; design target %d.",
  cpu.LIMIT, cpu.TARGET)
say("")

-- B1: first disarm after boot reads, parses, sorts and rewrites the whole log
say("## B1: first disarm with an existing log")
say("")
say("| lines before | call | instructions | CPU limit hit | lines after | expected | widget disabled |")
say("| ---: | --- | ---: | --- | ---: | ---: | --- |")
for _, kind in ipairs({ "refresh", "background" }) do
  for _, n in ipairs({ 0, 10, 25, 30, 36, 38, 39, 45, 100 }) do
    local rt = boot({ seed = function(r) seedLog(r, n) end })
    quadOn(rt)
    rt.run(2, { kind = kind })
    fly(rt, 30, kind)
    rt.setSensors({ FM = "AIR*", Curr = 0.4 })
    rt.advance(5)
    local rec = (kind == "background") and rt.background() or rt.refresh()
    say("| %d | %s | %d | %s | %d | %d | %s |", n, kind, rec and rec.instr or -1,
      rec and tostring(rec.hitLimit) or "-", lineCount(rt), n + 1,
      rt.disabled and ("yes: " .. tostring(rt.disabledBy)) or "no")
  end
end
say("")

-- Second disarm (log already in memory) for comparison
do
  local rt = boot({ seed = function(r) seedLog(r, 100) end })
  quadOn(rt); rt.run(2)
  fly(rt, 10); rt.setSensors({ FM = "AIR*", Curr = 0.4 }); rt.advance(5); rt.refresh()
  rt.run(5)
  fly(rt, 10); rt.setSensors({ FM = "AIR*", Curr = 0.4 }); rt.advance(5)
  local rec = rt.refresh()
  say("Second disarm in the same session, log already loaded: %d instructions, limit hit: %s.",
    rec.instr, tostring(rec.hitLimit))
  say("")
end

-- B2: RFMD index to packet rate
say("## B2: RFMD to packet rate")
say("")
say("| ELRS | RFMD | real mode | upstream shows |")
say("| --- | ---: | --- | ---: |")
do
  local rt = boot()
  local rfModeHz = rt.findLocal("rfModeHz")
  local cases = {
    { "4.x", 29, "2.4 LoRa 500 Hz" }, { "4.x", 27, "2.4 LoRa 250 Hz" },
    { "4.x", 24, "2.4 LoRa 150 Hz" }, { "4.x", 33, "2.4 F1000" },
    { "4.x", 36, "2.4 K1000 (LR1121)" }, { "4.x", 7, "900 LoRa 250 Hz" },
    { "3.x", 9, "500 Hz" }, { "3.x", 10, "D250" }, { "3.x", 12, "F500" },
    { "3.x", 13, "F1000" },
  }
  for _, c in ipairs(cases) do
    rt.setSensors({ RFMD = c[2] })
    say("| %s | %d | %s | %s |", c[1], c[2], c[3], tostring(rfModeHz()))
  end
end
say("")

-- B3: timers count calls, not time
say("## B3: link-loss session close (CFG.session.closeLossTicks = 300 calls)")
say("")
say("| call rate | seconds until session closed |")
say("| --- | ---: |")
for _, rate in ipairs({ { 5, "refresh 20 Hz" }, { 3, "refresh 33 Hz" }, { 10, "background 10 Hz" } }) do
  local rt = boot()
  quadOn(rt); rt.run(1)
  fly(rt, 5)
  rt.setSensors({ RQly = 0 })
  local state = rt.findLocal("state")
  local t0 = rt.now()
  local closedAt
  for _ = 1, 4000 do
    rt.advance(rate[1]); rt.refresh()
    if state.currentSession == nil then closedAt = rt.now(); break end
  end
  say("| %s | %s |", rate[2], closedAt and string.format("%.1f", (closedAt - t0) / 100) or "never")
end
say("")

-- B4: cell-count detection
say("## B4: cell-count detection from RxBt")
say("")
say("| pack | voltage | detected cells |")
say("| --- | ---: | ---: |")
do
  local rt = boot()
  local detectCells = rt.findLocal("detectCells")
  local state = rt.findLocal("state")
  local packs = {
    { "1S LiPo full", 4.20 }, { "1S LiHV full", 4.35 }, { "1S storage", 3.85 },
    { "2S LiHV full", 8.70 }, { "3S LiHV full", 13.05 }, { "4S LiPo full", 16.80 },
    { "4S LiHV full", 17.40 }, { "4S storage", 15.40 }, { "5S LiHV full", 21.75 },
    { "6S LiPo full", 25.20 }, { "6S LiHV full", 26.10 }, { "6S storage", 23.10 },
  }
  for _, p in ipairs(packs) do
    state.cellCount = 0
    rt.setSensors({ RxBt = p[2] })
    say("| %s | %.2f | %d |", p[1], p[2], detectCells())
  end
end
say("")

-- B5: what a log line carries
say("## B5: log line format")
say("")
do
  local rt = boot()
  quadOn(rt); rt.run(1); fly(rt, 20)
  rt.setSensors({ FM = "AIR*", Curr = 0.4 }); rt.advance(5); rt.refresh()
  say("Written line: `%s` (model name in file: %s)", (rt.fs.lines(LOG) or { "?" })[1],
    string.find(rt.fs.get(LOG) or "", "Quad", 1, true) and "yes" or "no")
end
say("")

-- B6: ACCENT global
say("## B6: ACCENT global")
say("")
do
  local rt = boot()
  say("`ACCENT` defined in the widget's environment after load: %s",
    rt.env.ACCENT ~= nil and "yes" or "no")
end
say("")

-- B10: Betaflight's disarmed markers. Betaflight appends '*' (ready to arm),
-- '!' (arming disabled) or '?' (GPS rescue not ready) to FM while disarmed.
say("## B10: armed state from the FM sensor")
say("")
say("| FM | real state | upstream: armed | session opened |")
say("| --- | --- | --- | --- |")
for _, c in ipairs({ { "AIR*", "disarmed" }, { "AIR!", "disarmed" }, { "AIR?", "disarmed" },
                     { "ANGL?", "disarmed" }, { "AIR", "armed" } }) do
  local rt = boot()
  quadOn(rt)
  rt.setSensors({ FM = c[1] })
  rt.run(3)
  local st = rt.findLocal("state")
  say("| `%s` | %s | %s | %s |", c[1], c[2], tostring(st.armed), tostring(st.currentSession ~= nil))
end
say("")

-- B8: GPS file writes
say("## B8: gps_last.txt writes with a GPS fix")
say("")
do
  local rt = boot()
  quadOn(rt)
  rt.setSensors({ GPS = { lat = 48.137154, lon = 11.576124 }, Sats = 12, GAlt = 30 })
  rt.run(60)
  say("Truncating rewrites of gps_last.txt in 60 s: %d", rt.fs.stats.truncates[GPSF] or 0)
end
say("")

-- Frame budget per tab, steady state, plus the rebuild when entering it
say("## Frame cost per tab (full screen, TX15)")
say("")
say("| tab | rebuild call | steady refresh (max over 10 s) | LVGL objects |")
say("| --- | ---: | ---: | ---: |")
do
  local names = { [0] = "PRE", "FLY", "STAT", "LOG (100 lines)", "GPS" }
  for tab = 0, 4 do
    local rt = boot({ seed = function(r) seedLog(r, 100) end })
    quadOn(rt)
    rt.setSensors({ GPS = { lat = 48.137154, lon = 11.576124 }, Sats = 12 })
    rt.run(2)
    local setTab = rt.findLocal("setTab")
    setTab(rt.wgt, tab == 2 and 0 or 2) -- start from a different tab
    rt.run(1)
    local objsBefore = rt.lvglStats.objects
    setTab(rt.wgt, tab)
    rt.advance(5)
    local rec = rt.refresh()
    local objs = rt.lvglStats.objects - objsBefore
    local steady = rt.run(10)
    say("| %s | %d%s | %d | %d |", names[tab], rec.instr, rec.hitLimit and " (LIMIT)" or "",
      steady, objs)
  end
end
say("")

-- Zone (non-fullscreen) widget
do
  local rt = boot({ fullScreen = false })
  quadOn(rt)
  local steady = rt.run(10)
  say("Zone widget (not full screen), steady refresh max: %d instructions.", steady)
end
say("")

-- GPS QR generation
do
  local rt = boot()
  quadOn(rt)
  rt.setSensors({ GPS = { lat = 48.137154, lon = 11.576124 }, Sats = 12 })
  rt.run(3)
  rt.findLocal("setTab")(rt.wgt, 4)
  rt.run(1)
  local state = rt.findLocal("state")
  local rec = cpu.run(rt.findLocal("toggleGpsQr"))
  local m, frames = 0, 0
  repeat
    rt.advance(5)
    local r = rt.refresh()
    frames = frames + 1
    if r.instr > m then m = r.instr end
  until not state.gps.qrBuildPending or frames > 1000
  say("GPS QR: toggle %d instructions; generation took %d frames, max %d per frame; limit hits %d.",
    rec.instr, frames, m, #rt.limitHits)
end

print(table.concat(out, "\n"))
