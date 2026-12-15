-- Throttle bar on the six buttons above the screen (RadioMaster TX15).
--
-- The buttons light up from left to right with the throttle stick: three at
-- 50 %, all six at 100 %. The next one fades in, so the bar moves smoothly.
-- Only lights: the script reads the stick and never changes a channel.
--
-- Setup (docs/RADIO_SETUP.md, "Throttle bar on the buttons"): copy to
-- /SCRIPTS/RGBLED/, set the six buttons to "None" in the model's
-- Customizable Switches, and add a Global Function: ON, RGB leds, thrbar, On.

local R, G, B = 160, 0, 0      -- colour at full brightness, 0 to 255 each
local DEADBAND = 0.02          -- below 2 % throttle all lights are off
local N = 6                    -- buttons
local STEPS = 16               -- brightness steps per button
local FIRST = BLING_LED_STRIP_LENGTH or 20   -- LEDs of the stick rings come first

local last, lastAt

local function show(level)     -- 0 .. N * STEPS
  for i = 0, N - 1 do
    local on = level - i * STEPS
    if on < 0 then on = 0 elseif on > STEPS then on = STEPS end
    local r, g, b = R * on // STEPS, G * on // STEPS, B * on // STEPS
    -- Works on buttons set to "None". A button that is still a switch
    -- refuses it and follows only if "Allow Lua override" is on.
    if not setRGBLedColor(FIRST + i, r, g, b) and setCFSLedColor then
      setCFSLedColor("SW" .. (i + 1), r, g, b)
    end
  end
  applyRGBLedColors()
end

local function run()
  local v = getValue("thr")                    -- -1024 .. 1024
  if type(v) ~= "number" then return end
  local f = (v + 1024) / 2048
  if f < DEADBAND then f = 0 elseif f > 1 then f = 1 end
  local level = math.floor(f * N * STEPS + 0.5)
  -- nothing moved: refresh only once a second
  local now = getTime()
  if level == last and now - lastAt < 100 then return end
  last, lastAt = level, now
  show(level)
end

-- The function's switch is off: lights out, once.
local function background()
  if last then last = nil; show(0) end
end

return { run = run, background = background }
