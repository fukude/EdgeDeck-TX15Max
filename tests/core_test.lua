-- Scenario tests for the logging core (EdgeDeck/core/*, EdgeDeck/main.lua).
--
-- Each test drives whole flights through the TX15 rig: a simulated quad
-- sends telemetry (link, voltage with sag, current, capacity, Betaflight's
-- FM string, GPS) while the widget runs under EdgeTX's instruction limit.
-- Tests check what lands on the virtual SD card and that no call ever comes
-- near the limit (design ceiling: cpu.TARGET = 10,000 per call).
--
-- Run from the repo root:  tests/run.sh core_test

package.path = "tests/?.lua;" .. package.path
local W = require("world")
local edgetx, cpu = W.edgetx, W.cpu
local LOG, CUR, TMP, ROOT = W.LOG, W.CUR, W.TMP, W.ROOT
local check, near, eq, rows, num, split = W.check, W.near, W.eq, W.rows, W.num, W.split
local world, test = W.world, W.test


-- ---------------------------------------------------------------------------
-- scenarios
-- ---------------------------------------------------------------------------
test("normal flight: one row with the pack's numbers", function()
  local w = world()
  w.run(2)
  w.plug()
  w.run(5)
  w.flight(60, 10)
  w.unplug()
  w.run(25)
  local r = rows(w.rt)
  eq(#r, 1, "rows")
  r = r[1]
  eq(r._n, 27, "fields")
  eq(r.fmt, "1", "fmt"); eq(r.date, "2026-06-14", "date"); eq(r.model, "BabyApe", "model")
  check(r.time:match("^10:00:%d%d$"), "time %s", r.time)
  eq(r.cells, "4", "cells"); eq(r.arms, "1", "arms")
  near(num(r.armed_s), 60, 1, "armed_s")
  near(num(r.mah), 900, 20, "mah")
  near(num(r.vcell_start), 4.35, 0.01, "vcell_start")
  near(num(r.vcell_min), 4.35 - 0.48 - 0.25, 0.03, "vcell_min")
  near(num(r.vcell_end), 4.35 - 0.48, 0.02, "vcell_end")
  near(num(r.amps_max), 20, 0.1, "amps_max"); near(num(r.amps_avg), 20, 0.1, "amps_avg")
  eq(r.lq_min_pct, "100", "lq"); eq(r.rssi_min_dbm, "-60", "rssi")
  eq(r.margin_min_db, "45", "margin (500Hz = -105 dBm)")
  eq(r.link_drops, "0", "drops"); eq(r.failsafes, "0", "failsafes")
  eq(r.rate, "500Hz", "rate"); eq(r.tpwr_max_mw, "100", "tpwr")
  eq(r.lat, "", "no gps")
  check(w.rt.fs.get(CUR) == nil and w.rt.fs.get(TMP) == nil, "checkpoint left behind")
  eq(w.rt.fs.lines(LOG)[1]:sub(1, 15), "fmt,date,time,m", "header")
end)

test("three flights on one pack: arms and armed time add up", function()
  local w = world()
  w.plug(); w.run(5)
  for _ = 1, 3 do w.flight(20, 10) end
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 1, "rows")
  eq(r[1].arms, "3", "arms")
  near(num(r[1].armed_s), 60, 1, "armed_s")
end)

test("pack never armed: nothing logged", function()
  local w = world()
  w.plug(); w.run(30); w.unplug(); w.run(25)
  eq(#rows(w.rt), 0, "rows")
  check(w.rt.fs.get(CUR) == nil, "no checkpoint for an unarmed pack")
end)

test("battery swap within 20 s (old voltage lingers 1 s): two rows", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(40, 8)
  w.unplug(); w.run(8)
  w.plug({ vcell = 4.35, bootDelay = 100 })
  w.run(5)
  w.flight(30, 8)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 2, "rows")
  eq(r[1].arms, "1", "pack 1 arms"); eq(r[2].arms, "1", "pack 2 arms")
  near(num(r[1].armed_s), 40, 1, "pack 1 armed_s")
  near(num(r[2].vcell_start), 4.35, 0.01, "pack 2 starts full")
  near(num(r[2].mah), 450, 20, "pack 2 mah counts only pack 2")
end)

test("same pack unplugged and replugged: one row, capacity carried over", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(30, 8)
  w.unplug(); w.run(6)
  w.plug({ bootDelay = 100 })      -- same voltage; FC reboot resets Capa
  w.run(5)
  w.flight(30, 8)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 1, "rows")
  eq(r[1].arms, "2", "arms")
  near(num(r[1].armed_s), 60, 1, "armed_s")
  near(num(r[1].mah), 900, 30, "mah across the FC reboot")
end)

test("crash: link lost while armed, then a fresh pack: drop counted", function()
  local w = world()
  w.plug(); w.run(5)
  w.arm(); w.run(20)
  w.unplug(); w.run(12)            -- pack ejected; FM stays "ACRO" (stale)
  w.plug({ vcell = 4.35, bootDelay = 100 })
  w.run(5)
  w.flight(30, 8)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 2, "rows")
  near(num(r[1].armed_s), 20, 1, "armed time stops at the loss")
  eq(r[1].link_drops, "1", "drops")
  eq(r[2].arms, "1", "stale ACRO did not arm the new pack")
  eq(r[2].link_drops, "0", "new pack drops")
end)

test("crash without return: row after 20 s, armed time up to the loss", function()
  local w = world()
  w.plug(); w.run(5)
  w.arm(); w.run(25)
  w.unplug(); w.run(19)
  eq(#rows(w.rt), 0, "no row before 20 s")
  w.run(2)
  local r = rows(w.rt)
  eq(#r, 1, "rows")
  near(num(r[1].armed_s), 25, 1, "armed_s")
  eq(r[1].link_drops, "1", "drops")
  eq(r[1].vcell_end, "", "never rested: no end voltage")
end)

test("short link loss in flight: still armed after it, gap counted", function()
  local w = world()
  w.plug(); w.run(5)
  w.arm(); w.run(20)
  w.q.link = false; w.run(4)
  w.q.link = true; w.run(10)
  w.disarm(); w.run(6)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 1, "rows")
  eq(r[1].arms, "1", "arms"); eq(r[1].link_drops, "1", "drops")
  near(num(r[1].armed_s), 34, 1, "armed_s includes the gap")
end)

test("failsafe !FS! in flight: counted once, no extra arm", function()
  local w = world()
  w.plug(); w.run(5)
  w.arm(); w.run(10)
  w.q.fs = true; w.run(2)
  w.q.fs = false; w.run(10)
  w.disarm(); w.run(6)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(r[1].failsafes, "1", "failsafes"); eq(r[1].arms, "1", "arms")
  near(num(r[1].armed_s), 22, 1, "armed_s")
end)

test("B10: FM markers * ! ? and old OK*/!ERR*/WAIT* never arm", function()
  local w = world()
  w.plug(); w.run(3)
  for _, m in ipairs({ "AIR?", "ANGL!", "ACRO*", "HOR?", "OK*", "!ERR*", "WAIT*", "!FS!" }) do
    w.q.mode, w.q.marker = m, ""
    w.run(2)
  end
  w.unplug(); w.run(25)
  eq(#rows(w.rt), 0, "rows")
end)

test("only link sensors (Betaflight Telemetry off): the Arm switch still logs flights", function()
  local w = world({ model = "AIR65", options = { ArmSwitch = 7 },
                    quad = { cells = 1, hasFM = false, hasV = false, hasCurr = false, hasCapa = false } })
  w.plug(); w.run(5)
  w.rt.switches[7] = true; w.arm(); w.run(30)
  w.rt.switches[7] = false; w.disarm(); w.run(6)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 1, "rows"); eq(r[1].arms, "1", "arms"); near(num(r[1].armed_s), 30, 1, "armed_s")
  eq(r[1].lq_min_pct, "100", "lq_min_pct"); eq(r[1].cells, "", "cells"); eq(r[1].vcell_min, "", "vcell_min")
end)

test("sensors deleted and discovered again: ids are looked up afresh", function()
  local w = world()
  w.plug(); w.run(5)
  w.rt.rediscover(); w.run(12)
  w.arm(); w.run(20); w.disarm(); w.run(6)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 1, "rows"); eq(r[1].arms, "1", "arms"); eq(r[1].cells, "4", "cells")
  near(num(r[1].armed_s), 20, 1, "armed_s")
end)

test("arm switch when the quad has no FM sensor", function()
  local w = world({ quad = { hasFM = false }, options = { ArmSwitch = 7 } })
  w.plug(); w.run(5)
  w.rt.switches[7] = true; w.arm(); w.run(30)
  w.rt.switches[7] = false; w.disarm(); w.run(6)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 1, "rows"); eq(r[1].arms, "1", "arms")
  near(num(r[1].armed_s), 30, 1, "armed_s")
  eq(r[1].failsafes, "", "no FM: failsafes unknown")
end)

test("current above 1 A when there is no FM sensor and no switch", function()
  local w = world({ quad = { hasFM = false } })
  w.plug(); w.run(5)
  w.flight(30, 8)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 1, "rows"); eq(r[1].arms, "1", "arms")
  near(num(r[1].armed_s), 32.6, 1.5, "armed_s (0.4 s in, 3 s out)")
end)

test("FM sensor wins over the arm switch", function()
  local w = world({ options = { ArmSwitch = 7 } })
  w.rt.switches[7] = true           -- switch says armed, FM says ready
  w.plug(); w.run(10)
  w.unplug(); w.run(25)
  eq(#rows(w.rt), 0, "rows")
end)

test("model change ends the previous quad's pack", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(20, 6)
  w.rt.modelName = "Meteor75"
  local rec = w.rt.create(w.opts)
  check(rec.ok, "create: %s", tostring(rec.err))
  local r = rows(w.rt)
  eq(#r, 1, "row written at model change")
  eq(r[1].model, "BabyApe", "model")
  w.q = w.q   -- same simulated link, now bound to the new model
  w.unplug(); w.run(3)
  w.plug({ cells = 1, vcell = 4.35 }); w.q.amps = 3
  w.run(5)
  w.flight(20, 6)
  w.unplug(); w.run(25)
  r = rows(w.rt)
  eq(#r, 2, "rows")
  eq(r[2].model, "Meteor75", "second model"); eq(r[2].cells, "1", "1S")
end)

test("radio switched off after a disarm: row recovered at power-on", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(30, 6)
  check(w.rt.fs.get(CUR) ~= nil, "checkpoint written after disarm")
  eq(#rows(w.rt), 0, "no row yet")
  local w2 = world({ fs = w.rt.fs, epoch = w.rt.clock.epoch + 3600 })
  w2.run(1)
  local r = rows(w2.rt)
  eq(#r, 1, "recovered rows"); eq(r[1].arms, "1", "arms")
  near(num(r[1].armed_s), 30, 1, "armed_s")
  check(w2.rt.fs.get(CUR) == nil, "checkpoint removed")
  w2.run(1)
  eq(#rows(w2.rt), 1, "recovered once only")
end)

test("radio switched off mid-flight: first-arm checkpoint recovered", function()
  local w = world()
  w.plug(); w.run(5)
  w.arm(); w.run(20)
  local w2 = world({ fs = w.rt.fs, epoch = w.rt.clock.epoch + 600 })
  w2.run(1)
  local r = rows(w2.rt)
  eq(#r, 1, "rows"); eq(r[1].arms, "1", "arms")
end)

test("power cut between append and checkpoint delete: no duplicate", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(30, 6)
  local fs = w.rt.fs
  local ckpt = fs.get(CUR)
  -- what a cut right after the append would leave: the row in the log AND
  -- the checkpoint still on the card
  fs.put(LOG, "fmt,date,time,model\n" .. ckpt)
  local w2 = world({ fs = fs, epoch = w.rt.clock.epoch + 600 })
  w2.run(1)
  eq(#fs.lines(LOG), 2, "lines")
  check(fs.get(CUR) == nil, "checkpoint removed")
end)

test("checkpoint mid-write: falls back to the previous one", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(30, 6)
  local fs = w.rt.fs
  fs.put(TMP, "1,2026-06-14,10:0")           -- cut while writing current.tmp
  local w2 = world({ fs = fs, epoch = w.rt.clock.epoch + 600 })
  w2.run(1)
  local r = rows(w2.rt)
  eq(#r, 1, "rows"); eq(r[1]._n, 27, "complete row")
  check(fs.get(TMP) == nil and fs.get(CUR) == nil, "both removed")
end)

test("only current.tmp survived (cut before rename): recovered", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(30, 6)
  local fs = w.rt.fs
  fs.put(TMP, fs.get(CUR)); fs.files[CUR] = nil
  local w2 = world({ fs = fs, epoch = w.rt.clock.epoch + 600 })
  w2.run(1)
  eq(#rows(w2.rt), 1, "rows")
end)

test("log ending in a cut-off line: next row starts on a new line", function()
  local w = world({ prepare = function(rt)
    rt.fs.dirs["/LOGS/EdgeDeck"] = true
    rt.fs.put(LOG, "fmt,date,time,model\n1,2026-06-13,09:00:00,Old,4,12")
  end })
  w.plug(); w.run(5)
  w.flight(20, 6)
  w.unplug(); w.run(25)
  local lines = w.rt.fs.lines(LOG)
  eq(#lines, 3, "lines")
  eq(#split(lines[3]), 27, "new row is whole")
end)

test("clock not set (year 2000): row with an empty date", function()
  local w = world({ epoch = os.time({ year = 2000, month = 1, day = 1, hour = 0 }) })
  w.plug(); w.run(5)
  w.flight(20, 6)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 1, "rows"); eq(r[1].date, "", "date")
  check(r[1].time ~= "", "time kept")
end)

test("5,000-row log: appending stays cheap", function()
  local w = world({ prepare = function(rt)
    rt.fs.dirs["/LOGS/EdgeDeck"] = true
    local t = { "fmt,date,time,model" }
    for i = 1, 5000 do
      t[#t + 1] = string.format("1,2026-05-%02d,10:%02d:00,Quad%d,4,120,2,800,4.30,3.55,3.80,"
        .. "40.0,18.0,90,-80,25,0,0,500Hz,250,,,,,,,", i % 28 + 1, i % 60, i % 4)
    end
    rt.fs.put(LOG, table.concat(t, "\n") .. "\n")
  end })
  w.plug(); w.run(5)
  w.flight(20, 6)
  w.unplug(); w.run(25)
  eq(#w.rt.fs.lines(LOG), 5002, "lines")
end)

test("no /LOGS folder on the card: created", function()
  local w = world({ prepare = function(rt) rt.fs.dirs["/LOGS"] = nil end })
  w.plug(); w.run(5)
  w.flight(20, 6)
  w.unplug(); w.run(25)
  eq(#rows(w.rt), 1, "rows")
end)

test("SD write fails: error shown, widget keeps running", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(20, 6)
  w.rt.fs.dirs["/LOGS/EdgeDeck"] = nil       -- card pulled / folder gone
  w.unplug(); w.run(25)
  local app = w.app()
  check(app.store.err ~= nil, "store error recorded")
  local shown = table.concat(w.rt.screenTexts(), "\n")
  check(shown:find("SD card", 1, true), "error on screen:\n%s", shown)
end)

test("calls at 33 Hz or 10 Hz: same result (time-based, bug B3)", function()
  local res = {}
  for _, step in ipairs({ 3, 10 }) do
    local w = world({ stepCs = step })
    w.plug(); w.run(5)
    w.flight(30, 6)
    w.unplug(); w.run(19.5)
    res[step] = { before = #rows(w.rt) }
    w.run(1)
    res[step].row = rows(w.rt)[1]
  end
  eq(res[3].before, 0, "33 Hz: no row before 20 s"); eq(res[10].before, 0, "10 Hz: no row before 20 s")
  near(num(res[3].row.armed_s), num(res[10].row.armed_s), 1, "armed_s equal")
end)

test("hidden widget (background only) logs the same", function()
  local w = world()
  w.plug(); w.run(5, "background")
  w.arm(); w.run(30, "background"); w.disarm(); w.run(6, "background")
  w.unplug(); w.run(25, "background")
  eq(#rows(w.rt), 1, "rows")
end)

test("two EdgeDeck instances: sampled and logged once", function()
  local w = world()
  local first = w.rt.wgt
  w.rt.create(w.opts)
  w.extra = function(rt) cpu.run(rt.widget.background, first) end
  w.plug(); w.run(5)
  w.flight(30, 6)
  w.unplug(); w.run(25)
  local r = rows(w.rt)
  eq(#r, 1, "rows"); near(num(r[1].armed_s), 30, 1, "armed_s")
end)

test("GPS quad: home, distance, altitude and speed", function()
  local w = world({ quad = { gps = { lat = 52.520008, lon = 13.404954 } } })
  w.plug(); w.run(5)
  w.arm(); w.run(1)                  -- home = first armed fix
  w.q.speed, w.q.alt = 80, 40
  for i = 1, 30 do w.q.north = i * 10; w.run(1) end
  w.q.speed, w.q.alt = 0, 0
  w.disarm(); w.run(6)
  w.unplug(); w.run(25)
  local r = rows(w.rt)[1]
  -- float32 on the radio: about 4e-6 degrees (0.4 m) of resolution
  near(num(r.lat), 52.520008, 5e-6, "home lat"); near(num(r.lon), 13.404954, 2e-6, "home lon")
  check(r.lat:match("^52%.%d%d%d%d%d%d$"), "6 decimals: %s", r.lat)
  near(num(r.dist_max_m), 300, 3, "distance")
  eq(r.alt_max_m, "40", "altitude"); eq(r.speed_max_kmh, "80", "speed")
end)

test("small zone: note to use App mode, logging still runs", function()
  local w = world({ zone = { x = 0, y = 0, w = 240, h = 120 }, fullScreen = false })
  w.plug(); w.run(5)
  w.flight(20, 6)
  w.unplug(); w.run(25)
  local shown = table.concat(w.rt.screenTexts(), "\n")
  check(shown:find("App mode", 1, true), "note shown: %s", shown)
  eq(#rows(w.rt), 1, "rows")
end)

test("long flight, radio off mid-air: at most the last minute is lost", function()
  local w = world()
  w.plug(); w.run(5)
  local writes = {}
  w.extra = function(rt)
    local c = rt.fs.get(CUR)
    if c and c ~= writes[#writes] then writes[#writes + 1] = c end
  end
  w.arm(); w.run(150)
  -- checkpoints at the first arm, then every 60 s: three in 150 s
  eq(#writes, 3, "checkpoints while armed")
  local w2 = world({ fs = w.rt.fs, epoch = w.rt.clock.epoch + 600 })
  w2.run(1)
  local r = rows(w2.rt)
  eq(#r, 1, "rows")
  near(num(r[1].armed_s), 120, 1, "armed_s of the last checkpoint")
  near(num(r[1].mah), 1800, 30, "mah of the last checkpoint")
end)

test("pack number and note: saved 3 s after the last change", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(20, 6)
  local app = w.app()
  local s, now = app.session, w.rt.now()
  check(s.setLabel(7, nil, now), "label set")
  w.run(1)
  s.setLabel(8, "crash", w.rt.now())        -- changed again within 3 s
  w.run(2)
  check(not w.rt.fs.get(CUR):find(",8,crash,", 1, true), "not yet saved")
  w.run(1.5)
  check(w.rt.fs.get(CUR):find(",8,crash,", 1, true), "checkpoint has the label:\n%s", w.rt.fs.get(CUR))
  s.setLabel(nil, "", w.rt.now())           -- note cleared
  w.unplug(); w.run(25)
  local r = rows(w.rt)[1]
  eq(r.pack, "8", "pack"); eq(r.note, "", "note cleared")
end)

test("note set after unplugging: still saved, then logged", function()
  local w = world()
  w.plug(); w.run(5)
  w.flight(20, 6)
  w.unplug(); w.run(2)
  w.app().session.setLabel(3, "bad pack", w.rt.now())
  w.run(4)
  check(w.rt.fs.get(CUR):find(",3,bad pack,", 1, true), "saved while the link is down")
  w.run(20)
  local r = rows(w.rt)[1]
  eq(r.pack, "3", "pack"); eq(r.note, "bad pack", "note")
end)

test("screen error: shown once, logging continues", function()
  local w = world()
  local realBuild, failed = w.rt.env.lvgl.build, 0
  w.rt.env.lvgl.build = function(...)        -- the first build fails
    failed = failed + 1
    if failed == 1 then error("LVGL out of memory") end
    return realBuild(...)
  end
  w.plug(); w.run(5)
  eq(failed, 2, "builds: the failed one, then the error message only")
  w.flight(20, 6)
  w.unplug(); w.run(25)
  check(w.rt.wgt.uiError ~= nil and w.rt.wgt.uiError:find("out of memory", 1, true),
        "ui error recorded: %s", tostring(w.rt.wgt.uiError))
  check(w.rt.screen():find("logging continues", 1, true), "shown:\n%s", w.rt.screen())
  eq(#rows(w.rt), 1, "rows")
end)

test("screen files missing: logging still runs", function()
  local w = world({ prepare = function(rt)
    local real = rt.env.loadScript
    rt.env.loadScript = function(path, ...)
      if path:find("/ui/") then return nil, "not found" end
      return real(path, ...)
    end
  end })
  w.plug(); w.run(5)
  w.flight(20, 6)
  w.unplug(); w.run(25)
  check(w.rt.screen():find("ui/kit.lua", 1, true), "load error shown:\n%s", w.rt.screen())
  eq(#rows(w.rt), 1, "rows")
end)

test("core error: stops once with a message, widget not disabled", function()
  local w = world()
  w.plug(); w.run(5)
  w.rt.env.io.open = function() error("SD driver fault") end   -- first-arm checkpoint
  w.arm(); w.run(3)
  local app = w.app()
  check(app.fatal and app.fatal:find("SD driver fault", 1, true), "fatal: %s", tostring(app.fatal))
  app.fatal = nil   -- let healthy() check the budget; the state is what matters
  local shown = table.concat(w.rt.screenTexts(), "\n")
  check(shown:find("EdgeDeck stopped", 1, true), "message shown:\n%s", shown)
  check(not w.rt.disabled, "EdgeTX did not disable the widget")
end)

test("units: cell count for LiHV and LiPo, full and storage", function()
  local rt = edgetx.new()
  local chunk = edgetx.loadWidgetFile(ROOT .. "core/pack.lua", rt.env)
  local P = chunk()
  for n = 1, 6 do
    for _, vc in ipairs({ 4.35, 4.20, 3.85 }) do
      eq(P.cells(n * vc), n, string.format("%dS at %.2f V/cell", n, vc))
    end
  end
  eq(P.cells(14.4), 4, "4S at 3.6"); eq(P.cells(17.4, 6), 6, "override")
  eq(P.cells(0.2), nil, "USB power"); eq(P.cells(nil), nil, "no sensor")
  local w, c = P.thresholds(1, 0, 0); eq(w, 3.3, "1S warn"); eq(c, 3.1, "1S crit")
  w, c = P.thresholds(4, 360, 0); near(w, 3.6, 1e-6, "custom warn"); eq(c, 3.3, "4S crit")
end)

test("units: ELRS packet rates and sensitivity, 3.x and 4.x", function()
  local rt = edgetx.new()
  local L = edgetx.loadWidgetFile(ROOT .. "core/link.lua", rt.env)()
  local function r(v) local n, s = L.rate(v); return tostring(n) .. "/" .. tostring(s) end
  eq(r(29), "500Hz/-105", "4.x 500Hz"); eq(r(33), "F1000/-104", "4.x F1000")
  eq(r(27), "250Hz/-108", "4.x 250Hz"); eq(r(21), "50Hz/-115", "4.x 50Hz")
  eq(r(101), "X150/-112", "dual band"); eq(r(25), "200Hz/nil", "no hardware")
  eq(r(10), "D250/-104", "3.x D250 (upstream read 1000)"); eq(r(9), "500Hz/-105", "3.x 500")
  eq(r(13), "F1000/-104", "3.x F1000"); eq(r(50), "RFMD 50/nil", "unknown")
  eq(L.bestRssi(-70, -64), -64, "best antenna"); eq(L.bestRssi(65, 0), -65, "positive RSSI")
  eq(L.margin(-60, -105), 45, "margin")
end)

W.finish()
