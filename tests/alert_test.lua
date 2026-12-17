-- Scenario tests for the alerts (EdgeDeck/core/alerts.lua): when they speak up,
-- when they must stay quiet, the three modes, snoozing, and that a fault in
-- them never stops logging.
--
-- Run from the repo root:  tests/run.sh alert_test

package.path = "tests/?.lua;" .. package.path
local W = require("world")
local check, eq, rows = W.check, W.eq, W.rows
local world, test = W.world, W.test

local MODE_FILE = "/LOGS/EdgeDeck/alertmode.txt"

-- A quad whose voltage only changes when a test says so.
local function steady(o)
  o = o or {}
  o.quad = o.quad or {}
  o.quad.drain, o.quad.sag = 0, 0
  return world(o)
end
local function txt(w, name)
  local n = w.rt.find(name)
  return n and (n.shownText or n.text)
end
-- Signals since `from` (index into rt.audio): the moments something was
-- played, each with its number of vibrations, tones and spoken numbers.
local function mark(w) return #w.rt.audio + 1 end
local function signals(w, from)
  local out = {}
  for i = from, #w.rt.audio do
    local a = w.rt.audio[i]
    local s = out[#out]
    if not s or s.t ~= a.t then
      s = { t = a.t, haptic = 0, tone = 0, number = 0 }
      out[#out + 1] = s
    end
    s[a.kind] = (s[a.kind] or 0) + 1
    if a.kind == "number" then s.args = a.args end
    if a.kind == "tone" then s.freq = s.freq or a.args[1] end
  end
  return out
end
local function airborne(o, vcell)
  local w = steady(o)
  w.plug({ vcell = vcell or 3.9 }); w.run(5); w.arm(); w.run(5)
  return w
end

test("quiet on the bench, and in the air while all is well", function()
  local w = steady()
  w.plug({ vcell = 3.2 }); w.q.lq, w.q.rssi = 30, -103; w.run(20)
  eq(#w.rt.audio, 0, "disarmed with an empty pack and a bad link")
  check(txt(w, "alert") == nil, "no banner")
  local w2 = airborne(); w2.run(60)
  eq(#w2.rt.audio, 0, "armed, healthy"); check(txt(w2, "alert") == nil, "no banner")
  eq(txt(w2, "mode"), "SOUND", "mode in the header")
end)

test("pack low: every 15 s; critical: every 5 s, stronger", function()
  local w = airborne()
  local m = mark(w)
  w.q.vcell = 3.45; w.run(32)
  local s = signals(w, m)
  eq(#s, 3, "signals in 32 s")
  eq(s[1].haptic, 1, "one vibration"); eq(s[1].tone, 2, "falling pair"); eq(s[1].number, 0, "no voice")
  eq(s[2].t - s[1].t, 1500, "repeat")
  eq(txt(w, "alert"), "PACK LOW   3.45 V/cell", "banner")
  eq(w.rt.find("alert").color, w.app().kit.C.warn, "amber")
  check(w.rt.find("trace") == nil, "the banner replaces the trace")
  m = mark(w)
  w.q.vcell = 3.2; w.run(12)
  s = signals(w, m)
  check(s[1].t - w.rt.now() <= -900, "critical speaks up at once, not at the next warning")
  eq(s[#s].haptic, 3, "three vibrations"); eq(s[#s].tone, 4, "twice the pair")
  eq(s[#s].t - s[#s - 1].t, 500, "repeat")
  eq(txt(w, "alert"), "LAND NOW   3.20 V/cell", "banner")
  local C, seen = w.app().kit.C, {}
  for _ = 1, 10 do w.run(0.2); seen[w.rt.find("alert").color] = true end
  check(seen[C.crit] and seen[C.critDark], "the critical banner flashes")
  m = mark(w)
  w.disarm(); w.run(20)
  eq(#signals(w, m), 0, "landed: quiet")
end)

test("critical easing to a warning does not speak up again at once", function()
  local w = airborne()
  w.q.vcell = 3.2; w.run(6)
  local s = signals(w, 1)
  local last = s[#s]
  eq(last.haptic, 3, "critical")
  local m = mark(w)
  w.q.vcell = 3.45; w.run(8)                   -- throttle down, the pack recovers a little
  eq(txt(w, "alert"), "PACK LOW   3.45 V/cell", "now a warning")
  for _, x in ipairs(signals(w, m)) do eq(x.haptic, 3, "only critical ones so far"); last = x end
  m = mark(w); w.run(14)
  s = signals(w, m)
  eq(#s, 1, "one warning"); eq(s[1].haptic, 1, "a warning's signal")
  eq(s[1].t - last.t, 1500, "15 s after the last critical one")
end)

test("a punch-out's short sag is not an alert", function()
  local w = airborne(nil, 3.75)
  for _ = 1, 5 do
    w.q.vcell = 3.3; w.run(0.8)                -- 0.45 V of sag
    w.q.vcell = 3.75; w.run(6)
  end
  eq(#w.rt.audio, 0, "signals")
end)

test("1S packs and own thresholds", function()
  local w = airborne({ quad = { cells = 1 } }, 3.4)
  w.run(10); eq(#w.rt.audio, 0, "1S at 3.40 V is fine")
  w.q.vcell = 3.25; w.run(4); eq(txt(w, "alert"), "PACK LOW   3.25 V/cell", "1S warning")
  local w2 = airborne({ options = { CellWarn = 370, CellCrit = 360 } }, 3.9)
  w2.q.vcell = 3.65; w2.run(4); eq(txt(w2, "alert"), "PACK LOW   3.65 V/cell", "own warning")
end)

test("link quality: short dips are ignored, a weak link is not", function()
  local w = airborne()
  for _ = 1, 10 do w.q.lq = 40; w.run(0.4); w.q.lq = 100; w.run(1) end
  eq(#w.rt.audio, 0, "0.4 s dips")
  w.q.lq = 70; w.run(3)
  eq(txt(w, "alert"), "LINK WEAK   LQ 70 %", "banner")
  local s = signals(w, 1)
  eq(#s, 1, "one signal"); eq(s[1].tone, 2, "two pips"); check(s[1].freq > 2000, "higher than the pack's")
  w.q.lq = 45; w.run(2)
  eq(txt(w, "alert"), "LINK CRITICAL   LQ 45 %", "critical")
  w.q.lq = 100; w.run(2); check(txt(w, "alert") ~= nil, "still shown for a moment")
  w.run(2); check(txt(w, "alert") == nil, "over after 3 s")
  check(w.rt.find("trace") ~= nil, "the trace is back")
end)

test("a value hovering around its threshold does not chatter", function()
  local w = airborne()
  local from = w.rt.now()
  for i = 1, 60 do w.q.lq = (i % 2 == 0) and 78 or 82; w.run(1) end
  local s = signals(w, 1)
  check(#s >= 1 and #s <= 4, "%d signals in %d s", #s, (w.rt.now() - from) // 100)
  for i = 2, #s do check(s[i].t - s[i - 1].t >= 1500, "only %d ticks apart", s[i].t - s[i - 1].t) end
end)

test("LQ and margin share one voice; the pack still gets a word in", function()
  local w = airborne()
  w.q.lq, w.q.rssi, w.q.vcell = 40, -103, 3.2          -- all three critical
  w.run(22)
  local s = signals(w, 1)
  local pack, link = 0, 0
  for i, x in ipairs(s) do
    if x.freq == 1800 then pack = pack + 1 else link = link + 1 end
    if i > 1 then check(x.t - s[i - 1].t >= 200, "signals overlap") end
  end
  check(pack >= 3 and pack <= 5, "pack signals %d", pack)
  check(link >= 3 and link <= 5, "link signals %d", link)
  eq(txt(w, "alert"), "LAND NOW   3.20 V/cell", "the pack is the most important one")
end)

test("signal margin alone", function()
  local w = airborne()
  w.q.rssi = -97; w.run(3)
  eq(txt(w, "alert"), "SIGNAL WEAK   8 dB left", "warning")
  w.q.rssi = -102; w.run(3)
  eq(txt(w, "alert"), "SIGNAL CRITICAL   3 dB left", "critical")
  local w2 = airborne({ options = { LQWarn = 0, LQCrit = 0, MarginWarn = 0, MarginCrit = 0 } })
  w2.q.lq, w2.q.rssi = 20, -104; w2.run(10)
  eq(#w2.rt.audio, 0, "thresholds at 0 switch the link alerts off")
end)

test("modes: tapping the header; kept across a restart with one small write", function()
  local w = airborne()
  w.rt.press("mode"); w.run(0.3); eq(txt(w, "mode"), "VIBRATE", "first tap")
  local m = mark(w)
  w.q.vcell = 3.45; w.run(5)
  local s = signals(w, m)
  eq(s[1].haptic, 1, "vibrates"); eq(s[1].tone, 0, "no tones")
  w.rt.press("mode"); w.run(0.3); eq(txt(w, "mode"), "VISUAL", "second tap")
  check(w.rt.fs.get(MODE_FILE) == "vibrate\n", "saved: %s", tostring(w.rt.fs.get(MODE_FILE)))
  m = mark(w)
  w.q.vcell = 3.2; w.run(20)
  eq(#signals(w, m), 0, "visual: silent")
  eq(txt(w, "alert"), "LAND NOW   3.20 V/cell", "but shown")
  eq(w.rt.fs.get(MODE_FILE), "visual\n", "saved")
  local w2 = world({ fs = w.rt.fs, epoch = w.rt.clock.epoch + 3600 })
  w2.run(1); eq(txt(w2, "mode"), "VISUAL", "after a restart")
  w2.rt.press("mode"); w2.run(0.3); eq(txt(w2, "mode"), "SOUND", "third tap")
  w2.rt.fs.put(MODE_FILE, "\0\0garbage"); local w3 = world({ fs = w2.rt.fs })
  w3.run(1); eq(txt(w3, "mode"), "SOUND", "a damaged file means sound")
end)

test("an alert keeps the screen lit, a snoozed or finished one does not", function()
  local w = airborne()
  eq(w.rt.backlightAt, nil, "no alert: EdgeTX's own timeout")
  w.rt.press("mode"); w.rt.press("mode"); w.run(1)
  w.q.vcell = 3.45; w.run(40)
  check(w.rt.now() - w.rt.backlightAt <= 20, "lit while the alert is on")
  w.rt.press("alert"); w.run(10)
  check(w.rt.now() - w.rt.backlightAt >= 900, "not while snoozed")
  w.q.vcell = 3.9; w.run(40)
  check(w.rt.now() - w.rt.backlightAt >= 4500, "not once it is over")
end)

test("mode switch: each press is one step, a switch already on is none", function()
  local w = steady({ options = { ModeSwitch = 7 }, prepare = function(rt) rt.switches[7] = true end })
  w.run(2); eq(txt(w, "mode"), "SOUND", "on at power-up")
  w.rt.switches[7] = false; w.run(1); eq(txt(w, "mode"), "SOUND", "switched off")
  w.rt.switches[7] = true; w.run(5); eq(txt(w, "mode"), "VIBRATE", "switched on")
  w.rt.switches[7] = false; w.run(1); w.rt.switches[7] = true; w.run(1)
  eq(txt(w, "mode"), "VISUAL", "again")
end)

test("a tap on the banner: that alert is quiet for 30 s, unless it gets worse", function()
  local w = airborne()
  w.q.vcell = 3.45; w.run(5)
  w.rt.press("alert"); w.run(0.3)
  check(txt(w, "alert") == nil, "banner gone")
  local m = mark(w)
  w.run(20); eq(#signals(w, m), 0, "snoozed")
  w.q.lq = 45; w.run(3)
  eq(txt(w, "alert"), "LINK CRITICAL   LQ 45 %", "another alert still shows")
  w.q.lq = 100; w.run(12)
  eq(txt(w, "alert"), "PACK LOW   3.45 V/cell", "back after 30 s")
  w.rt.press("alert"); w.run(1)
  w.q.vcell = 3.2; w.run(4)
  eq(txt(w, "alert"), "LAND NOW   3.20 V/cell", "getting worse ends the snooze")
end)

test("voice: number and unit after the tones", function()
  local w = airborne({ options = { Voice = 1 } })
  w.q.vcell = 3.42; w.run(19)
  local s = signals(w, 1)[2]           -- the repeat: the 2 s average has settled
  eq(s.number, 1, "spoken"); eq(s.args[1], 34, "3.4"); eq(s.args[2], w.rt.env.UNIT_VOLTS, "volts")
  eq(w.rt.audio[#w.rt.audio].kind, "number", "after the tones")
  w.rt.press("mode"); w.run(16)
  eq(w.rt.audio[#w.rt.audio].kind, "haptic", "vibrate mode does not speak")
end)

test("lost link: EdgeTX's alarm, not ours; alerts go on when it returns", function()
  local w = airborne()
  w.q.vcell, w.q.lq = 3.45, 45; w.run(4)
  local m = mark(w)
  w.q.link = false; w.run(10)
  eq(#signals(w, m), 0, "silent while lost")
  check(txt(w, "banner"):match("^LINK LOST"), "link banner"); check(txt(w, "alert") == nil, "no alert banner")
  w.q.link = true; w.run(4)
  check(#signals(w, m) >= 1, "speaks up again")
end)

test("alerts also work while EdgeDeck is not on the screen", function()
  local w = airborne()
  w.q.vcell = 3.2
  w.run(12, "background")
  check(#signals(w, 1) >= 2, "%d signals", #signals(w, 1))
end)

test("on another screen the FLY tab shows the alert", function()
  local w = airborne()
  w.rt.press("BAT"); w.run(0.3)
  w.q.vcell = 3.2; w.run(4)
  eq(w.rt.find("tab_fly").color, w.app().kit.C.crit, "FLY tab")
  w.rt.press("FLY"); w.run(0.3)
  eq(w.rt.find("tab_fly").color, w.app().kit.ACCENT, "normal on FLY itself")
end)

test("a fault in the alerts never stops logging, and is shown", function()
  local w = airborne()
  w.app().alerts.step = function() error("test") end
  w.run(5)
  eq(txt(w, "mode"), "NO ALERTS", "header"); eq(w.rt.find("mode").textColor, w.app().kit.C.crit, "red")
  eq(w.app().fatal, nil, "EdgeDeck keeps running")
  w.disarm(); w.run(6); w.unplug(); w.run(25)
  eq(#rows(w.rt), 1, "the pack is logged")
end)

test("a long flight with everything wrong: cheap, and no files written", function()
  local w = airborne({ options = { Voice = 1 } })
  local writes = w.rt.fs.get(MODE_FILE)
  w.q.vcell, w.q.lq, w.q.rssi = 3.2, 40, -103
  w.run(180)
  eq(w.rt.fs.get(MODE_FILE), writes, "mode file untouched")
  check(#signals(w, 1) <= 80, "%d signals in 3 minutes", #signals(w, 1))
end)

W.finish()
