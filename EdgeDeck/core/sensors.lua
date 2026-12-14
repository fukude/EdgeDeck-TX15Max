-- Telemetry snapshot, taken once per tick (every 200 ms).
--
-- Sensor names are the ones EdgeTX gives CRSF sensors (radio/src/telemetry/
-- crossfire.cpp, names from translations/untranslated.h). They are resolved
-- to numeric ids once with getFieldInfo(), because reading by id is cheaper
-- than by name; ids still missing are retried every 10 s and at link-up
-- (sensors appear when the pilot runs "Discover new").
--
-- What the radio returns (radio/src/lua/api_general.cpp, EdgeTX 2.12.6):
--   * getRSSI() is the uplink LQ while telemetry streams and 0 otherwise.
--     Streaming ends as soon as ELRS reports LQ 0, which it does after the
--     receiver is lost or unplugged. So "link up" is getRSSI() > 0.
--   * getValue() returns 0 for every telemetry sensor while not streaming.
--   * When the link returns, a sensor keeps its last value until a new frame
--     for it arrives, so the first readings after a battery swap can be the
--     OLD pack's. getSourceValue() reports whether a value is fresh; the
--     battery readings (voltage, current, capacity share one CRSF frame) are
--     only used once a fresh voltage has arrived since link-up, and the
--     flight mode (armed or not) only once a fresh FM has arrived.

local M = {}

local NAMES = {
  lq = "RQly", rss1 = "1RSS", rss2 = "2RSS", rfmd = "RFMD", tpwr = "TPWR",
  v = "RxBt", a = "Curr", mah = "Capa", fm = "FM",
  gps = "GPS", sats = "Sats", gspd = "GSpd", galt = "GAlt",
}

local RETRY_CS = 1000      -- retry missing sensor ids every 10 s
local SETTLE_CS = 300      -- without getSourceValue(): trust battery after 3 s

function M.new()
  local self = {
    ids = {},
    resolvedAt = nil,
    upSince = nil,
    battReady = false,     -- a fresh battery frame arrived since link-up
    fmReady = false,       -- a fresh flight-mode frame arrived since link-up
    snap = {},
  }

  local getValue, getFieldInfo, getRSSI = getValue, getFieldInfo, getRSSI
  local getSourceValue = getSourceValue

  local function resolve(now)
    local ids = self.ids
    for key, name in pairs(NAMES) do
      if ids[key] == nil then
        local info = getFieldInfo(name)
        if info and info.id then ids[key] = info.id end
      end
    end
    self.resolvedAt = now
  end

  local function num(id)
    if id == nil then return nil end
    local v = getValue(id)
    if type(v) ~= "number" then return nil end
    return v
  end

  -- Has sensor `id` sent a new value since link-up?
  local function freshSinceUp(id, now)
    if getSourceValue then
      local _, _, fresh = getSourceValue(id)
      return fresh == true
    end
    return now - self.upSince >= SETTLE_CS
  end

  -- Forget resolved ids (another model has other sensors).
  function self.reset()
    self.ids = {}
    self.resolvedAt = nil
    self.upSince = nil
    self.battReady, self.fmReady = false, false
  end

  -- Fill self.snap. All fields are nil when unknown.
  function self.read(now)
    local s = self.snap
    local ids = self.ids
    local lq = getRSSI()
    local up = type(lq) == "number" and lq > 0

    if self.resolvedAt == nil
       or (up and self.upSince == nil)
       or now - self.resolvedAt >= RETRY_CS then
      resolve(now)
    end

    if up and self.upSince == nil then
      self.upSince = now
      self.battReady, self.fmReady = false, false
    elseif not up then
      self.upSince = nil
      self.battReady, self.fmReady = false, false
    end

    s.up = up
    s.has = ids                      -- has.fm, has.a, has.gps ... (ids or nil)
    if not up then
      s.lq, s.rssi, s.rfmd, s.tpwr = nil, nil, nil, nil
      s.v, s.a, s.mah, s.fm = nil, nil, nil, nil
      s.lat, s.lon, s.sats, s.gspd, s.galt = nil, nil, nil, nil, nil
      return s
    end

    s.lq = num(ids.lq) or lq          -- getRSSI() caps at 99; RQly reads 100
    local r1, r2 = num(ids.rss1), num(ids.rss2)
    s.rss1, s.rss2 = r1, r2
    s.rfmd = num(ids.rfmd)
    s.tpwr = num(ids.tpwr)

    -- Battery frame: only after a fresh voltage since link-up.
    if not self.battReady and ids.v and freshSinceUp(ids.v, now) then
      self.battReady = true
    end
    if self.battReady then
      local v = num(ids.v)
      if v ~= nil and v <= 0 then v = nil end
      s.v = v
      s.a = num(ids.a)
      s.mah = num(ids.mah)
    else
      s.v, s.a, s.mah = nil, nil, nil
    end

    if not self.fmReady and ids.fm and freshSinceUp(ids.fm, now) then
      self.fmReady = true
    end
    local fm = self.fmReady and getValue(ids.fm)
    if type(fm) == "string" and fm ~= "" then s.fm = fm else s.fm = nil end

    if ids.gps then
      local g = getValue(ids.gps)
      if type(g) == "table" and type(g.lat) == "number" and type(g.lon) == "number"
         and (g.lat ~= 0 or g.lon ~= 0) then
        s.lat, s.lon = g.lat, g.lon
      else
        s.lat, s.lon = nil, nil
      end
      s.sats = num(ids.sats)
      s.gspd = num(ids.gspd)
      s.galt = num(ids.galt)
    else
      s.lat, s.lon, s.sats, s.gspd, s.galt = nil, nil, nil, nil, nil
    end
    return s
  end

  return self
end

return M
