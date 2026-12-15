-- Last known GPS position per quad (D26), kept on the SD card so it survives
-- a crash, a lost link and a radio switched off in a field.
--
--   /LOGS/EdgeDeck/gps-<model>.txt   one line: lat,lon,YYYY-MM-DD HH:MM:SS
--
-- Written when the quad has moved more than 20 m since the last save and
-- at least 15 s have passed, and when it disarms or the link is lost. Like
-- the checkpoint, the new file is written as .new, the old one deleted and
-- the new one renamed, so a power cut always leaves one complete position.
-- At most 4 small writes a minute, only while a GPS quad moves.

local M = {}

M.DIR = "/LOGS/EdgeDeck"
M.MOVE_M = 20
M.MIN_CS = 1500
local FR_OK = 0

function M.path(model)
  local safe = string.gsub(tostring(model or ""), "[^%w%-_]", "_")
  if safe == "" then safe = "model" end
  return M.DIR .. "/gps-" .. string.sub(safe, 1, 24) .. ".txt"
end

-- deps: ensureDir() from logstore, distance(lat1, lon1, lat2, lon2)
function M.new(ensureDir, distance)
  local self = {
    model = nil, path = nil,
    lat = nil, lon = nil, at = nil,     -- latest position this session (getTime)
    stamp = nil,                        -- time of the saved position (text)
    savedLat = nil, savedLon = nil, savedAt = nil,
    err = nil,
  }

  local function readFile(path)
    local st = fstat(path)
    if not st or not st.size or st.size == 0 then return nil end
    local f = io.open(path, "r")
    if not f then return nil end
    local s = io.read(f, math.min(st.size, 200))
    io.close(f)
    return s
  end

  -- Switch to a model: load its last saved position.
  function self.load(model)
    self.model, self.path = model, M.path(model)
    self.lat, self.lon, self.at, self.stamp = nil, nil, nil, nil
    self.savedLat, self.savedLon, self.savedAt = nil, nil, nil
    local s = readFile(self.path) or readFile(self.path .. ".new")
    if not s then return end
    local la, lo, st = string.match(s, "^(%-?[%d%.]+),(%-?[%d%.]+),([^\r\n]*)")
    la, lo = tonumber(la), tonumber(lo)
    if la and lo and (la ~= 0 or lo ~= 0) then
      self.lat, self.lon, self.stamp = la, lo, st
      self.savedLat, self.savedLon = la, lo
    end
  end

  function self.save(now)
    if not self.lat or not self.path then return false end
    if self.savedLat == self.lat and self.savedLon == self.lon then return true end
    if not ensureDir() then self.err = "Cannot create the log folder"; return false end
    local d = getDateTime()
    local stamp = string.format("%04d-%02d-%02d %02d:%02d:%02d",
      d.year, d.mon, d.day, d.hour, d.min, d.sec)
    local tmp = self.path .. ".new"
    local f = io.open(tmp, "w")
    if not f then self.err = "Cannot write the GPS position"; return false end
    local ok = io.write(f, string.format("%.6f,%.6f,%s\n", self.lat, self.lon, stamp))
    io.close(f)
    if not ok then self.err = "Cannot write the GPS position"; return false end
    del(self.path)
    if rename(tmp, self.path) ~= FR_OK then self.err = "Cannot rename the GPS position"; return false end
    self.savedLat, self.savedLon, self.savedAt, self.stamp = self.lat, self.lon, now, stamp
    self.err = nil
    return true
  end

  -- Every tick with the telemetry snapshot.
  function self.update(snap, now)
    if not snap.lat then return end
    self.lat, self.lon, self.at = snap.lat, snap.lon, now
    if self.savedLat == nil
       or (now - (self.savedAt or -M.MIN_CS) >= M.MIN_CS
           and distance(self.savedLat, self.savedLon, self.lat, self.lon) > M.MOVE_M) then
      self.save(now)
    end
  end

  return self
end

return M
