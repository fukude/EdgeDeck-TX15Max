-- Stick rings (RadioMaster TX15): red, and white while SD is down (armed).
--
-- The same look as EdgeTX's "red" and "white" scripts, but only the two rings.
-- Those scripts also paint the six buttons and would cover thrbar.lua.
-- Only lights: the script reads a switch and never changes a channel.

local RINGS = BLING_LED_STRIP_LENGTH or 20   -- the buttons come after these

local last, lastAt

local function run()
  local armed = (getValue("sd") or 0) > 0
  -- nothing changed: refresh only once a second
  local now = getTime()
  if armed == last and now - lastAt < 100 then return end
  last, lastAt = armed, now
  local r, g, b = 50, 0, 0
  if armed then r, g, b = 255, 255, 255 end
  for i = 0, RINGS - 1 do setRGBLedColor(i, r, g, b) end
  applyRGBLedColors()
end

local function background()
  last = nil
end

return { run = run, background = background }
