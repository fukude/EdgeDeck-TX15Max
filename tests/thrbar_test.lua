-- Checks extras/SCRIPTS/RGBLED/thrbar.lua: how many buttons light up.
-- Run from the repo root:  tests/run.sh thrbar_test
local led, thr, now, applied, isSwitch, override = {}, -1024, 0, 0, false, {}
local env = setmetatable({
  BLING_LED_STRIP_LENGTH = 20,
  getTime = function() return now end,
  getValue = function(n) assert(n == "thr"); return thr end,
  setRGBLedColor = function(id, r, g, b)
    assert(id >= 20 and id <= 25, "LED id " .. id)
    for _, c in ipairs({ r, g, b }) do assert(math.type(c) == "integer" and c >= 0 and c <= 255) end
    if isSwitch then return false end
    led[id - 19] = r; return true
  end,
  setCFSLedColor = function(name, r) override[name] = r; return true end,
  applyRGBLedColors = function() applied = applied + 1 end,
}, { __index = _G })
local s = assert(loadfile("extras/SCRIPTS/RGBLED/thrbar.lua", "t", env))()
local function at(pct) thr = math.floor(-1024 + 2048 * pct / 100 + 0.5); now = now + 5; s.run(); return table.concat(led, " ") end
local function eq(a, b, what) if a ~= b then error(what .. ": got " .. tostring(a) .. ", expected " .. b, 2) end end
eq(at(0), "0 0 0 0 0 0", "idle")
eq(at(1), "0 0 0 0 0 0", "deadband")
eq(at(50), "160 160 160 0 0 0", "half")
eq(at(100), "160 160 160 160 160 160", "full")
eq(at(58.33), "160 160 160 80 0 0", "the 4th fades in")
local n = applied
at(58.33); eq(applied, n, "no work while nothing moves")
now = now + 100; s.run(); eq(applied, n + 1, "refresh once a second")
s.background(); eq(table.concat(led, " "), "0 0 0 0 0 0", "switched off")
n = applied; s.background(); eq(applied, n, "switched off once")
isSwitch = true; at(50); eq(override.SW3, 160, "buttons used as switches: override"); eq(override.SW4, 0, "4th off")
print("thrbar: all checks passed")
