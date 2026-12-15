-- Scenario tests for the screens (EdgeDeck/ui/*, core/logread.lua,
-- core/gpsstore.lua): what the pilot sees and what taps, keys and arming do.
--
-- The rig keeps the LVGL objects EdgeDeck builds, so tests read the screen
-- (labels and buttons that are visible, inside visible containers) and tap
-- buttons by their text. Like EdgeTX 2.12.6, a container cleared and rebuilt
-- in the same frame loses its buttons' callbacks; rt.press() fails loudly if
-- EdgeDeck ever did that. Every call stays under the 10,000-instruction
-- design ceiling (checked after each test).
--
-- Run from the repo root:  tests/run.sh ui_test

package.path = "tests/?.lua;" .. package.path
local W = require("world")
local LOG, CUR = W.LOG, W.CUR
local check, near, eq, rows = W.check, W.near, W.eq, W.rows
local world, test = W.world, W.test

-- ---------------------------------------------------------------------------
-- helpers
-- ---------------------------------------------------------------------------
local function shows(w, text)
  local s = w.rt.screen()
  check(s:find(text, 1, true), "expected on screen: %q\n--- screen ---\n%s", text, s)
end
local function hides(w, text)
  local s = w.rt.screen()
  check(not s:find(text, 1, true), "not expected on screen: %q\n--- screen ---\n%s", text, s)
end
-- Text of a named label or button that is on screen.
local function txt(w, name)
  local n = w.rt.find(name)
  return n and (n.shownText or n.text)
end
local function tab(w) return w.rt.wgt.tab end
-- Tap a tab and let the screen change (clear in one frame, build in the next).
local function go(w, title)
  w.rt.press(title); w.run(0.3)
  eq(tab(w), string.lower(title), "tab")
end
local function key(w, name)
  w.rt.refresh(w.rt.env[name]); w.run(0.3)
end

-- A flights.csv row (format 1, 27 fields).
local function logRow(date, time, model, armed, vmin, note)
  return table.concat({ "1", date, time, model, "4", tostring(armed), "1", "500", "4.35",
                        vmin, "3.80", "40.0", "15.0", "95", "-80", "25", "0", "0", "500Hz",
                        "250", "", note or "", "", "", "", "", "" }, ",")
end
local HEADER
local function header()
  if not HEADER then
    local rt = W.edgetx.new()
    HEADER = W.edgetx.loadWidgetFile(W.ROOT .. "core/logstore.lua", rt.env)().HEADER
  end
  return HEADER
end
-- Oldest first. Today in the rig is 2026-06-14; this quad is "BabyApe".
local FIXTURE = {
  logRow("2026-06-12", "18:00:00", "Nazgul", 200, "3.40"),
  logRow("2026-06-13", "10:00:00", "BabyApe", 150, "3.50", "OK"),
  logRow("2026-06-14", "08:00:00", "Nazgul", 240, "3.30", "crash"),
  logRow("2026-06-14", "08:30:00", "BabyApe", 180, "3.60"),
  logRow("2026-06-14", "09:00:00", "BabyApe", 200, "3.55", "test"),
  logRow("2026-06-14", "09:30:00", "Nazgul", 100, "3.45", "bad pack"),
}
local function withLog(lines)
  return function(rt)
    rt.fs.put(LOG, header() .. "\n" .. table.concat(lines, "\n") .. "\n")
  end
end

-- ---------------------------------------------------------------------------
-- FLY
-- ---------------------------------------------------------------------------
test("FLY disarmed: status from Betaflight and the preflight checks", function()
  local w = world()
  w.run(1)
  shows(w, "NO TELEMETRY"); shows(w, "Waiting for the quad")
  w.plug(); w.run(5)
  shows(w, "READY"); shows(w, "Flight mode ACRO*")
  shows(w, "4S   4.35 V/cell   full")
  shows(w, "LQ 100 %   500Hz   margin 45 dB")
  shows(w, "OK   0 packs since start-up")
  hides(w, "No GPS data")                     -- the GPS row is hidden without GPS
  eq(w.rt.find("status").color, w.app().kit.C.ready, "READY is green")
  local C = w.app().kit.C
  eq(w.rt.find("c_pack").color, C.text, "values are plain text")
  eq(w.rt.find("m_pack").color, C.ready, "the marker carries the state")
  eq(w.rt.find("g_link").w, 108, "LQ 100 %: full gauge")
  check(w.rt.find("g_gps_bg") == nil, "no GPS gauge without GPS")
  w.q.marker = "!"; w.run(1)
  shows(w, "ARMING BLOCKED")
end)

test("FLY disarmed: Betaflight 4.5 and older never look READY when they are not", function()
  local w = world()
  w.plug(); w.q.marker = ""
  w.q.mode = "!ERR*"; w.run(5)
  shows(w, "ARMING BLOCKED"); hides(w, "READY")
  w.q.mode = "WAIT*"; w.run(1)
  shows(w, "WAITING FOR GPS"); hides(w, "READY")
  w.q.mode = "STAB*"; w.run(1)
  shows(w, "READY"); shows(w, "Flight mode STAB*")
end)

test("FLY: link sensors but nothing from Betaflight: says what to do", function()
  local w = world({ quad = { hasFM = false, hasCurr = false } })
  w.plug(); w.run(5)
  shows(w, "CONNECTED")
  shows(w, "No FM sensor: discover again, or turn on Telemetry in Betaflight")
end)

test("FLY armed: big tiles; link lost while armed: banner", function()
  local w = world()
  w.plug(); w.run(5)
  w.arm(); w.run(10)
  hides(w, "READY")
  check(txt(w, "t_t"):match("^0:%d%d$"), "armed time %s", tostring(txt(w, "t_t")))
  near(tonumber(txt(w, "t_v")), 4.35 - 0.08 - 0.25, 0.03, "V/cell tile")
  eq(txt(w, "t_q"), "100", "LQ tile")
  eq(txt(w, "s_m"), "45 dB", "margin")
  check(txt(w, "s_a"):find("20.0 A", 1, true), "current %s", txt(w, "s_a"))
  hides(w, "LINK LOST")
  w.unplug(); w.run(3)
  check(txt(w, "banner"):match("^LINK LOST  [23] s$"), "banner %s", tostring(txt(w, "banner")))
end)

test("FLY armed: gauges, lowest values and the voltage trace", function()
  local w = world()
  w.plug(); w.run(5); w.arm(); w.run(30)
  local C = w.app().kit.C
  check(txt(w, "n_v"):match("^lowest 3%.%d%d$"), "lowest V %s", tostring(txt(w, "n_v")))
  eq(txt(w, "n_q"), "lowest 100", "lowest LQ"); eq(txt(w, "n_t"), "ACRO", "flight mode")
  eq(w.rt.find("b_q").w, 132, "LQ gauge full")
  local g = w.rt.find("b_v").w
  check(g > 5 and g < 132, "V gauge %s", tostring(g))
  local pts = w.rt.find("trace").pts
  eq(#pts, w.app().traceMod.N, "always the same number of points")
  check(pts[#pts][2] > pts[1][2], "the voltage fell, so the line goes down")
  for _, p in ipairs(pts) do
    check(p[1] >= 96 and p[1] <= 458 and p[2] >= 239 and p[2] <= 263, "point %d,%d outside its panel", p[1], p[2])
  end
  w.unplug(); w.run(3)
  check(w.rt.find("trace") == nil, "the link banner replaces the trace")
  w.plug(); w.run(400)                                  -- a long pack: still N points
  check(w.app().trace.n <= w.app().traceMod.N, "trace grew to %d", w.app().trace.n)
end)

test("a fault in the voltage trace never stops logging", function()
  local w = world()
  w.plug(); w.run(5)
  w.app().trace.push = function() error("test") end
  w.flight(20, 6)
  eq(w.app().trace, nil, "trace dropped"); eq(w.app().fatal, nil, "EdgeDeck keeps running")
  go(w, "BAT"); shows(w, "Voltage trace: after arming")
  w.unplug(); w.run(25)
  eq(#rows(w.rt), 1, "the pack is logged")
end)

test("arming jumps to FLY from any screen (D27), nothing else does", function()
  local w = world()
  w.plug(); w.run(5)
  go(w, "BAT")
  w.run(5)
  eq(tab(w), "bat", "stays on BAT while disarmed")
  w.arm(); w.run(1)
  eq(tab(w), "fly", "armed: FLY")
  go(w, "LOG")
  w.run(5)
  eq(tab(w), "log", "still armed: no second jump")
  w.disarm(); w.run(5)
  eq(tab(w), "log", "disarming does not switch")
end)

test("no rebuild while armed unless the pilot asks (plan rule 3)", function()
  local w = world()
  w.plug(); w.run(5)
  local builds = w.rt.lvglStats.builds
  w.arm(); w.run(10); w.unplug(); w.run(3); w.plug(); w.run(3)   -- banner on and off
  eq(w.rt.lvglStats.builds, builds, "arming on FLY switches layouts without building")
  w.disarm(); w.run(6)
  go(w, "BAT")
  builds = w.rt.lvglStats.builds
  w.arm(); w.run(5)
  eq(w.rt.lvglStats.builds, builds + 1, "arming on BAT: one build for the jump to FLY (D27)")
  w.run(20)
  eq(w.rt.lvglStats.builds, builds + 1, "nothing more while armed")
end)

test("PAGE keys cycle the screens, GPS skipped without GPS; TELE: FLY", function()
  local w = world()
  w.plug(); w.run(5)
  key(w, "EVT_VIRTUAL_NEXT_PAGE"); eq(tab(w), "bat", "next")
  key(w, "EVT_VIRTUAL_NEXT_PAGE"); eq(tab(w), "log", "next")
  key(w, "EVT_VIRTUAL_NEXT_PAGE"); eq(tab(w), "fly", "GPS skipped")
  key(w, "EVT_VIRTUAL_PREV_PAGE"); eq(tab(w), "log", "previous")
  key(w, "EVT_TELEM_BREAK"); eq(tab(w), "fly", "TELE")
end)

test("not full screen: shows the screen and how to get control", function()
  local w = world({ fullScreen = false })
  w.plug(); w.run(5)
  shows(w, "READY"); shows(w, "Hold ENTER to switch screens")
  check(w.rt.find("FLY", "button") == nil, "no tab buttons")
  w.rt.fullScreen = true; w.run(0.3)
  check(w.rt.find("BAT", "button") ~= nil, "full screen: tabs")
  hides(w, "Hold ENTER")
end)

-- ---------------------------------------------------------------------------
-- BAT
-- ---------------------------------------------------------------------------
test("BAT: this pack's numbers", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(20, 6)
  go(w, "BAT")
  eq(txt(w, "b_t"), "0:20", "armed"); eq(txt(w, "b_n"), "1", "arms")
  eq(txt(w, "b_cells"), "4S", "cells")
  check(txt(w, "b_mah"):match("^%d+ mAh$"), "mAh %s", txt(w, "b_mah"))
  eq(txt(w, "b_v1"), "4.35", "start")
  check(txt(w, "b_v2"):match("^3%.%d%d$"), "lowest %s", txt(w, "b_v2"))
  check(txt(w, "b_v3"):match("^4%.%d%d$"), "now %s", txt(w, "b_v3"))
  check(w.rt.find("trace") ~= nil, "voltage trace"); hides(w, "Voltage trace: after arming")
  eq(txt(w, "b_lq"), "100 %", "LQ min"); eq(txt(w, "b_dr"), "0", "drops")
  shows(w, "Landed. Set the pack number and a note, then unplug.")
end)

test("BAT: pack number and note, saved with the next checkpoint", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(20, 6)
  go(w, "BAT")
  w.rt.slide("slider", 5); w.run(0.3)
  eq(txt(w, "packNo"), "No. 5", "number shown")
  w.rt.press("CRASH"); w.run(0.3)
  eq(w.rt.find("note2").color, w.app().kit.ACCENT, "CRASH marked")
  w.run(4)
  check(w.rt.fs.get(CUR):find(",5,crash,", 1, true), "checkpoint:\n%s", w.rt.fs.get(CUR))
  w.rt.press("CRASH"); w.run(0.3)            -- a second tap clears it
  w.rt.press("TEST"); w.run(0.3)
  w.unplug(); w.run(25)
  local r = rows(w.rt)[1]
  eq(r.pack, "5", "pack"); eq(r.note, "test", "note")
end)

test("BAT: END PACK needs a hold, and is refused while armed", function()
  local w = world()
  w.plug(); w.run(5)
  w.arm(); w.run(10)
  go(w, "BAT")
  w.rt.longpress("END PACK"); w.run(0.3)
  shows(w, "Land and disarm first")
  eq(#rows(w.rt), 0, "nothing logged while armed")
  w.disarm(); w.run(6)
  w.rt.press("END PACK"); w.run(0.3)
  shows(w, "Hold END PACK to log this pack now")
  eq(#rows(w.rt), 0, "a tap does nothing")
  w.rt.longpress("END PACK"); w.run(0.3)
  shows(w, "Pack logged. A new pack starts now.")
  eq(#rows(w.rt), 1, "logged")
  w.flight(10, 6)
  w.unplug(); w.run(25)
  eq(#rows(w.rt), 2, "the next flight is a new pack")
end)

-- ---------------------------------------------------------------------------
-- LOG
-- ---------------------------------------------------------------------------
test("LOG: newest first, totals, pages, this quad / all quads", function()
  local w = world({ prepare = withLog(FIXTURE) })
  w.run(1)
  go(w, "LOG"); w.run(0.5)
  eq(txt(w, "tot1"), "Today: 4 packs, 12:00", "today, all quads")
  eq(txt(w, "tot2"), "All time: 6 packs, 17:50", "all time")
  eq(txt(w, "a1"), "14.06.  09:30", "newest first"); eq(txt(w, "c1"), "Nazgul", "quad")
  eq(txt(w, "b1"), "1:40", "armed time")
  eq(txt(w, "d1"), "lowest 3.45 V   bad pack", "V/cell and note")
  eq(txt(w, "a4"), "14.06.  08:00", "4th row")
  w.rt.press(">"); w.run(0.3)
  eq(txt(w, "a1"), "13.06.  10:00", "page 2"); eq(txt(w, "a2"), "12.06.  18:00", "oldest")
  check(txt(w, "a3") == nil, "page 2 has two rows")
  w.rt.press(">"); w.run(0.3)
  eq(txt(w, "a1"), "13.06.  10:00", "no page 3")
  w.rt.press("All quads"); w.run(0.3)
  eq(txt(w, "filter"), "This quad", "filter")
  eq(txt(w, "tot1"), "Today: 2 packs, 6:20", "today, this quad")
  eq(txt(w, "tot2"), "All time: 3 packs, 8:50", "all time, this quad")
  eq(txt(w, "a1"), "14.06.  09:00", "this quad, newest"); eq(txt(w, "a3"), "13.06.  10:00", "oldest")
end)

test("LOG: detail view with every value; Back and RTN return", function()
  local w = world({ prepare = withLog(FIXTURE) })
  w.run(1)
  go(w, "LOG"); w.run(0.5)
  w.rt.press("row1"); w.run(0.3)
  shows(w, "14.06.2026   09:30:00"); shows(w, "Nazgul")
  shows(w, "Armed"); shows(w, "1:40"); shows(w, "bad pack"); shows(w, "500Hz")
  shows(w, "Margin lowest"); shows(w, "25 dB")
  w.rt.press("Back"); w.run(0.3)
  eq(txt(w, "a1"), "14.06.  09:30", "back at the list")
  w.rt.press("row2"); w.run(0.3)
  shows(w, "09:00:00")
  key(w, "EVT_VIRTUAL_EXIT")
  eq(txt(w, "a2"), "14.06.  09:00", "RTN: back at the list")
end)

test("LOG: a pack logged while EdgeDeck runs goes on top", function()
  local w = world({ prepare = withLog(FIXTURE) })
  w.plug(); w.run(5)
  go(w, "LOG"); w.run(0.5)
  w.flight(30, 6)                          -- arming jumps to FLY
  w.unplug(); w.run(25)
  go(w, "LOG")
  eq(txt(w, "tot2"), "All time: 7 packs, 18:20", "totals include it")
  check(txt(w, "a1"):match("^14%.06%.  10:00$"), "new row on top: %s", tostring(txt(w, "a1")))
  eq(txt(w, "c1"), "BabyApe", "quad")
end)

test("LOG: damaged and cut-off lines are skipped", function()
  local w = world({ prepare = function(rt)
    rt.fs.put(LOG, header() .. "\n" .. FIXTURE[1] .. "\n1,2026-06-14,garbage\n"
              .. string.rep("x", 900) .. "\n\0\0\0\0\n" .. FIXTURE[2] .. "\n1,2026-06-14,10:00:00,Ba")
  end })
  w.run(1)
  go(w, "LOG"); w.run(0.5)
  eq(txt(w, "tot2"), "All time: 2 packs, 5:50", "two good rows")
  eq(txt(w, "a1"), "13.06.  10:00", "newest good row")
end)

test("LOG: empty card", function()
  local w = world()
  w.run(1)
  go(w, "LOG"); w.run(0.3)
  shows(w, "No packs logged yet")
  eq(txt(w, "tot2"), "All time: 0 packs, 0:00", "totals")
end)

test("LOG: 5,000 packs: first page at once, totals in seconds, cheap calls", function()
  local lines = {}
  for i = 1, 5000 do
    local day = 1 + (i - 1) // 200
    lines[i] = logRow(string.format("2026-05-%02d", day), string.format("%02d:%02d:00", 8 + (i % 10), i % 60),
                      (i % 3 == 0) and "BabyApe" or "Nazgul", 120, "3.50", (i % 7 == 0) and "OK" or "")
  end
  local w = world({ prepare = withLog(lines), stepCs = 5 })   -- 20 refreshes a second
  w.run(1)
  go(w, "LOG")
  check(txt(w, "a1") ~= nil, "first page shown at once")
  local t0 = w.rt.now()
  local rd
  repeat
    w.run(0.5)
    rd = w.app().logReader
  until rd.done or w.rt.now() - t0 > 6000
  check(rd.done, "scan finished")
  local secs = (w.rt.now() - t0) / 100
  check(secs < 30, "scan took %.1f s", secs)
  w.run(0.3)
  eq(txt(w, "tot2"), "All time: 5000 packs, 166:40:00", "totals")
  local worst = 0
  for _, c in ipairs(w.rt.calls) do if c.kind == "refresh" and c.instr > worst then worst = c.instr end end
  print(string.format("     5,000 rows (%d KB): read in %.1f s at 20 refreshes/s, worst refresh %d instructions",
                      #w.rt.fs.get(LOG) // 1024, secs, worst))
end)

-- ---------------------------------------------------------------------------
-- GPS
-- ---------------------------------------------------------------------------
test("GPS: position, distance from home, QR with a maps link", function()
  local w = world({ quad = { gps = { lat = 52.520008, lon = 13.404954 } } })
  w.plug(); w.run(5)
  go(w, "GPS")
  shows(w, "52.520008, 13.404954")
  local qr = w.rt.findNodes(function(n) return n.type == "qrcode" end)[1]
  check(qr and qr.data:find("^https://maps%.google%.com/%?q=52%.5200%d%d,13%.40495%d$"),
        "QR data %s", qr and qr.data)
  eq(txt(w, "sats"), "14", "satellites")
  w.arm(); w.run(1)                            -- home: first armed fix
  for i = 1, 30 do w.q.north = i * 10; w.run(1) end
  w.disarm(); w.run(6)
  go(w, "GPS")
  near(tonumber(txt(w, "home"):match("^(%d+) m$")), 300, 3, "from home")
  w.rt.press("Update QR"); w.run(0.3)
  qr = w.rt.findNodes(function(n) return n.type == "qrcode" end)[1]
  check(qr.data:find("q=52%.5227"), "QR moved: %s", qr.data)
  w.rt.press("Update QR"); w.run(0.3)          -- buttons still work after a rebuild
end)

test("GPS: last position saved on link loss, shown after a restart", function()
  local w = world({ quad = { gps = { lat = 52.520008, lon = 13.404954 } } })
  local path = "/LOGS/EdgeDeck/gps-BabyApe.txt"
  local saves = 0
  w.extra = function(rt)
    local s = rt.fs.get(path)
    if s ~= w.lastGps then saves = saves + 1; w.lastGps = s end
  end
  w.plug(); w.run(5)
  w.arm()
  for i = 1, 60 do w.q.north = i * 10; w.run(1) end   -- 10 m/s for a minute
  w.unplug(); w.run(2)                                -- crash: link lost while armed
  check(saves <= 7, "%d saves in a minute of flight", saves)
  check(w.rt.fs.get(path):find("^52%.5254%d%d,13%.404954,2026%-06%-14 "), "saved: %s", w.rt.fs.get(path))
  local w2 = world({ fs = w.rt.fs, epoch = w.rt.clock.epoch + 3600 })
  w2.run(1)
  w2.rt.press("GPS"); w2.run(0.3)
  shows(w2, "52.5254"); shows(w2, "from the SD card, 2026-06-14")
  local qr = w2.rt.findNodes(function(n) return n.type == "qrcode" end)[1]
  check(qr and qr.data:find("q=52%.5254"), "QR of the saved position")
end)

W.finish()
