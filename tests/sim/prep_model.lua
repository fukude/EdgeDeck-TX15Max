-- Prepares a model file the EdgeTX simulator created, for EdgeDeck checks:
-- sets the model name, turns off the start-up throttle and switch warnings,
-- and gives the model one App mode screen that holds the EdgeDeck widget.
--
--   lua53 tests/sim/prep_model.lua <sd>/MODELS/model1.yml [name]
--
-- Run it while the simulator is closed. Keep a copy of the file first.
local path, name = arg[1], arg[2] or "BabyApe"
assert(path, "usage: prep_model.lua <model.yml> [name]")

local SCREEN = {
  "screenData: ",
  "   0:",
  "      LayoutId: Layout1x1AM",
  "      layoutData: ",
  "         zones: ",
  "            0:",
  '               widgetName: "EdgeDeck"',
  "               widgetData: ",
  "                  options: ",
}
-- EdgeDeck's option defaults (main.lua), as EdgeTX stores them. Without them
-- EdgeTX keeps every option at 0: LQ and margin alerts off, accent black.
local OPTIONS = {
  { "Signed", "signedValue", 0 }, { "Signed", "signedValue", 0 }, { "Signed", "signedValue", 0 },
  { "Signed", "signedValue", 80 }, { "Signed", "signedValue", 50 },
  { "Signed", "signedValue", 10 }, { "Signed", "signedValue", 5 },
  { "Unsigned", "unsignedValue", 0 }, { "Unsigned", "unsignedValue", 0 },
  { "Bool", "boolValue", 0 }, { "Color", "color", "0x8E1B24" },
}
for i, o in ipairs(OPTIONS) do
  local pad = "                     "
  SCREEN[#SCREEN + 1] = pad .. (i - 1) .. ":"
  SCREEN[#SCREEN + 1] = pad .. "   type: " .. o[1]
  SCREEN[#SCREEN + 1] = pad .. "   value: "
  SCREEN[#SCREEN + 1] = pad .. "      " .. o[2] .. ": " .. o[3]
end

local out, skipping, section = {}, false, nil
for line in io.lines(path) do
  line = string.gsub(line, "\r$", "")
  if skipping and string.match(line, "^%s") then
    -- still inside a block being dropped
  else
    skipping = false
    local key = string.match(line, "^([%w_]+):")
    if key then section = key end
    if key == "switchWarning" then
      skipping = true
    elseif key == "screenData" then
      skipping = true
      for _, l in ipairs(SCREEN) do out[#out + 1] = l end
    else
      if section == "header" and string.match(line, "^   name: ") then
        line = '   name: "' .. name .. '"'
      end
      line = string.gsub(line, "^disableThrottleWarning: 0$", "disableThrottleWarning: 1")
      out[#out + 1] = line
    end
  end
end

local f = assert(io.open(path, "wb"))
f:write(table.concat(out, "\n") .. "\n")
f:close()
print("prepared " .. path)
