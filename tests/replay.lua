-- Replay a telemetry log through EdgeDeck on the desktop rig and print what
-- EdgeDeck wrote to /LOGS/EdgeDeck/flights.csv.
--
-- The input is an EdgeTX telemetry log: the CSV the radio writes to /LOGS
-- when a "Logs" special function is on, or a CSV made for Companion's
-- Telemetry Simulator replay (same format). The first two columns are Date
-- and Time; the other columns are named after the sensor, with the unit in
-- brackets, e.g. "RQly(%)", "RxBt(V)", "FM". GPS is "lat lon" in one column.
--
--   tests/run.sh replay path/to/log.csv [cells]
--
-- Every row is held until the next row's time, and the widget runs every
-- 10 ticks (100 ms) as on the radio. After the last row the link is cut
-- (RQly 0) for 30 s so a pack that is still open gets closed and logged.
-- Use it to check EdgeDeck against a real flight log, or to compare the rig
-- with the EdgeTX simulator replaying the same file (docs/TESTING.md).

package.path = "tests/?.lua;" .. package.path
local edgetx = require("rig.edgetx")

local path = arg[1]
if not path then
  io.stderr:write("usage: tests/run.sh replay <log.csv> [cells]\n")
  os.exit(2)
end
local ROOT = os.getenv("EDGEDECK_ROOT") or "EdgeDeck/"

local function split(line)
  local out = {}
  for field in string.gmatch(line .. ",", "([^,]*),") do out[#out + 1] = field end
  return out
end

-- seconds since midnight from "hh:mm:ss.zzz" (hours may be missing)
local function seconds(t)
  local h, m, s = string.match(t, "^(%d+):(%d+):([%d%.]+)$")
  if not h then
    m, s = string.match(t, "^(%d+):([%d%.]+)$"); h = 0
  end
  if not m then return nil end
  return tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s)
end

local f = assert(io.open(path, "r"))
local header = split((f:read("l") or ""):gsub("\r$", ""))
local names = {}
for i = 3, #header do
  names[i] = string.match(header[i], "^%s*([^%(]+)")    -- "RxBt(V)" -> "RxBt"
  if names[i] then names[i] = string.gsub(names[i], "%s+$", "") end
end

local rows = {}
for line in f:lines() do
  line = string.gsub(line, "\r$", "")
  if line ~= "" then
    local c = split(line)
    local t = seconds(c[2] or "")
    if t then
      local sensors = {}
      for i = 3, #c do
        local name, v = names[i], c[i]
        if name and v ~= nil then
          if name == "GPS" then
            local lat, lon = string.match(v, "^%s*(%-?[%d%.]+)%s+(%-?[%d%.]+)%s*$")
            if lat then sensors.GPS = { lat = tonumber(lat), lon = tonumber(lon) } end
          else
            local n = tonumber(v)
            if n then sensors[name] = n
            else sensors[name] = (string.gsub(v, '"', "")) end
          end
        end
      end
      rows[#rows + 1] = { t = t, sensors = sensors }
    end
  end
end
f:close()
if #rows == 0 then
  io.stderr:write("no data rows in " .. path .. "\n")
  os.exit(1)
end

local rt = edgetx.new({ modelName = os.getenv("EDGEDECK_MODEL") or "Replay", root = ROOT })
rt.load()
local rec = rt.create({ Cells = tonumber(arg[2]) or 0, CellWarn = 0, CellCrit = 0,
                        LQWarn = 80, LQCrit = 50, MarginWarn = 10, MarginCrit = 5,
                        ArmSwitch = 0, ModeSwitch = 0, Voice = 0, Accent = 0x8E1B24 })
if not rec.ok then
  io.stderr:write("widget failed to start: " .. tostring(rec.err) .. "\n")
  os.exit(1)
end

local worst = 0
local function hold(sensors, cs)
  local steps = math.max(1, cs // 10)
  for _ = 1, steps do
    rt.advance(10)
    rt.setSensors(sensors)
    local r = rt.refresh()
    if r and r.instr > worst then worst = r.instr end
  end
end

for i, row in ipairs(rows) do
  local nxt = rows[i + 1]
  local cs = nxt and math.floor((nxt.t - row.t) * 100 + 0.5) or 100
  if cs <= 0 or cs > 6000 then cs = 100 end          -- midnight wrap or gap
  hold(row.sensors, cs)
end
hold({ RQly = 0 }, 3000)

local app = rt.findLocal("app")
print(string.format("%d rows, %.0f s replayed; worst call %d instructions; limit hits %d%s",
  #rows, rt.now() / 100, worst, #rt.limitHits,
  (app and app.fatal) and ("; core stopped: " .. tostring(app.fatal)) or ""))
local out = rt.fs.get("/LOGS/EdgeDeck/flights.csv")
io.write(out or "(nothing logged)\n")
