-- Pack sessions: arm detection and one log row per battery pack.
--
-- A pack starts when the quad's link comes up and becomes a logged pack at
-- its first arm (D8). It ends (D16) when:
--   * the link has been gone for 20 s (pack unplugged, quad out of range), or
--   * the link returns with a clearly fuller pack (a battery swap within
--     20 s), or a pack with more cells, or
--   * the pilot ends it by hand (BAT screen), or
--   * another model is selected.
-- Then its row is appended to flights.csv. A checkpoint of the row so far is
-- written at the first arm, every 60 s while armed, after every disarm, when
-- the link is lost while armed, and 3 s after the pilot sets a pack number
-- or note. A radio switched off mid-pack loses at most the last minute.
-- One checkpoint is a ~200-byte file written and renamed: a few SD sectors
-- per minute of flight, a few milliseconds of SD time, ~0 Lua instructions.
--
-- Arm detection (D21), first available source wins:
--   1. Betaflight's flight-mode sensor FM: a trailing "*", "!" or "?" means
--      disarmed (ready / arming blocked / GPS rescue unavailable); no marker
--      means armed. "!FS!" (failsafe) keeps the previous state and is counted.
--   2. The model's Arm switch setting, used when there is no FM sensor.
--   3. Current above 1 A (armed after 0.4 s, disarmed below 0.5 A for 3 s),
--      when there is a current sensor and neither of the above.
--
-- All times are getTime() ticks (10 ms), never call counts.

local M = {}

M.LINK_END_CS = 2000     -- pack ends 20 s after the link is lost
M.REST_CS = 300          -- "at rest" 3 s after disarming
M.SWAP_REST_V = 0.15     -- V/cell above the last resting voltage: new pack
M.SWAP_LOAD_V = 0.30     -- V/cell above the last voltage seen under load
M.CHECK_CS = 500         -- give up the swap check 5 s after link-up
M.AVG_READY = 5          -- 1 s of fresh voltage samples before using them
M.CURR_ARM_A, M.CURR_DISARM_A = 1.0, 0.5
M.CURR_ARM_CS, M.CURR_DISARM_CS = 40, 300
M.SAVE_ARMED_CS = 6000   -- checkpoint every 60 s while armed
M.SAVE_LABEL_CS = 300    -- checkpoint 3 s after the last pack number / note change
M.NOTES = { "OK", "crash", "test", "bad pack" }   -- D15

local floor, sqrt, cos, min, max = math.floor, math.sqrt, math.cos, math.min, math.max
local fmt = string.format
local RAD = math.pi / 180
local EARTH_M = 6371000

-- Number formatting for the log. Anything that is not a finite number in a
-- sane range becomes an empty field: "%d" on a NaN would raise an error.
local function ok(x) return type(x) == "number" and x == x and x > -1e9 and x < 1e9 end
local function i0(x) if not ok(x) then return "" end return fmt("%d", floor(x + 0.5)) end
local function f1(x) if not ok(x) then return "" end return fmt("%.1f", x) end
local function f2(x) if not ok(x) then return "" end return fmt("%.2f", x) end
local function f6(x) if not ok(x) then return "" end return fmt("%.6f", x) end
M.i0 = i0
local function clean(s) return (string.gsub(tostring(s or ""), "[,\"\r\n]", " ")) end
local function lower(a, b) if a == nil or (b ~= nil and b < a) then return b end return a end
local function higher(a, b) if a == nil or (b ~= nil and b > a) then return b end return a end

-- Distance in metres between two nearby positions (equirectangular).
function M.distance(lat1, lon1, lat2, lon2)
  local dy = (lat2 - lat1) * RAD
  local dx = (lon2 - lon1) * RAD * cos(lat1 * RAD)
  return EARTH_M * sqrt(dx * dx + dy * dy)
end

-- Armed state from a Betaflight FM string: true, false, or "fs".
function M.fmArmed(fm)
  if fm == "!FS!" then return "fs" end
  local last = string.sub(fm, -1)
  if last == "*" or last == "!" or last == "?" then return false end
  return true
end

function M.new(deps)
  local pack, link, store = deps.pack, deps.link, deps.store
  local getDateTime, getSwitchValue = getDateTime, getSwitchValue

  local self = {
    cfg = { cells = 0, armSwitch = 0 },
    model = nil,
    pk = nil,             -- the current pack, or nil
    linkUp = false,
    downSince = nil,
    armSource = nil,      -- "FM", "switch", "current" or nil (none available)
    inFailsafe = false,
    vcell = nil,          -- 2 s average V/cell, when known
    rssi = nil, margin = nil, rate = nil,
    lastRow = nil, lastEnd = nil,
  }
  local avg = pack.newAvg()
  local curHighSince, curLowSince

  function self.configure(o)
    local c = self.cfg
    c.cells = tonumber(o.Cells) or 0
    c.armSwitch = tonumber(o.ArmSwitch) or 0
    local pk = self.pk
    if pk and not pk.everArmed then pk.cells = (c.cells > 0) and c.cells or nil end
  end

  local function newPack(now)
    local c = self.cfg
    return {
      model = self.model, createdAt = now,
      cells = (c.cells > 0) and c.cells or nil,
      everArmed = false, armed = false, suspended = false,
      arms = 0, armedCs = 0, armStart = nil, lostAt = nil, disarmedAt = nil,
      date = nil, time = nil,
      vStart = nil, vMin = nil, lastRest = nil, vLast = nil,
      aMax = nil, aSum = 0, aN = 0,
      capaAcc = 0, capaLast = nil, hasCapa = false,
      lqMin = nil, rssiMin = nil, marginMin = nil, tpwrMax = nil, rate = nil,
      drops = 0, failsafes = 0, hasFM = false,
      homeLat = nil, homeLon = nil, altMax = nil, spdMax = nil, distMax = nil,
      pack = nil, note = nil, labelAt = nil, savedAt = nil,
      check = false, checkUntil = nil,
    }
  end

  local function armedSeconds(pk, now)
    local cs = pk.armedCs
    if pk.armed and pk.armStart then cs = cs + (now - pk.armStart) end
    return cs / 100
  end

  function self.row(pk, now)
    local mah = pk.hasCapa and (pk.capaAcc + (pk.capaLast or 0)) or nil
    local aAvg = (pk.aN > 0) and (pk.aSum / pk.aN) or nil
    return table.concat({
      store.FMT, pk.date or "", pk.time or "", clean(pk.model),
      i0(pk.cells), i0(armedSeconds(pk, now)), i0(pk.arms), i0(mah),
      f2(pk.vStart), f2(pk.vMin), f2(pk.lastRest),
      f1(pk.aMax), f1(aAvg),
      i0(pk.lqMin), i0(pk.rssiMin), i0(pk.marginMin),
      i0(pk.drops), pk.hasFM and i0(pk.failsafes) or "",
      clean(pk.rate), i0(pk.tpwrMax), i0(pk.pack), clean(pk.note),
      f6(pk.homeLat), f6(pk.homeLon), i0(pk.altMax), i0(pk.spdMax), i0(pk.distMax),
    }, ",")
  end

  local function checkpoint(now)
    local pk = self.pk
    if pk and pk.everArmed then
      pk.savedAt, pk.labelAt = now, nil
      store.checkpoint(self.row(pk, now))
    end
  end

  -- Armed seconds and capacity of the open pack, for the screens.
  function self.armedS(now)
    if not self.pk then return nil end
    return armedSeconds(self.pk, now)
  end
  function self.mah()
    local pk = self.pk
    if not pk or not pk.hasCapa then return nil end
    return pk.capaAcc + (pk.capaLast or 0)
  end

  -- Pack number (1-30, 0 = none) and note (one of M.NOTES or nil) from the
  -- BAT screen (D15). Saved with the next checkpoint, 3 s after the last
  -- change, so turning the wheel does not write the card on every step.
  function self.setLabel(packNo, note, now)
    local pk = self.pk
    if not pk then return false end
    if packNo ~= nil then pk.pack = (packNo > 0) and packNo or nil end
    if note ~= nil then pk.note = (note ~= "") and note or nil end
    pk.labelAt = now
    return true
  end

  -- End the current pack and log it if it was ever armed.
  function self.endPack(reason, now)
    local pk = self.pk
    self.pk = nil
    if not pk then return nil end
    if pk.armed and pk.armStart then
      pk.armedCs = pk.armedCs + (now - pk.armStart)
      pk.armStart = nil
    end
    pk.armed = false
    if not pk.everArmed then return nil end
    local row = self.row(pk, now)
    if store.append(row) then
      store.clearCheckpoint()
    else
      store.checkpoint(row)   -- keep it for recovery at the next start
    end
    self.lastRow, self.lastEnd = row, reason
    return row
  end

  -- Another model was selected: its pack ends, the new model starts fresh.
  function self.setModel(name, now)
    if name == self.model then return false end
    if self.pk then self.endPack("model", now) end
    self.model = name
    self.linkUp = false
    self.downSince = nil
    avg.reset()
    return true
  end

  local function onArm(now)
    local pk = self.pk
    if not pk.everArmed then
      pk.everArmed = true
      local d = getDateTime()
      pk.date = (d.year >= 2025) and fmt("%04d-%02d-%02d", d.year, d.mon, d.day) or ""
      pk.time = fmt("%02d:%02d:%02d", d.hour, d.min, d.sec)
      pk.vStart = pk.lastRest or self.vcell
    end
    pk.arms = pk.arms + 1
    pk.armed, pk.armStart, pk.lastRest = true, now, nil
    if pk.arms == 1 then checkpoint(now) end
  end

  local function onDisarm(now)
    local pk = self.pk
    if pk.armStart then pk.armedCs = pk.armedCs + (now - pk.armStart) end
    pk.armed, pk.armStart, pk.suspended, pk.disarmedAt = false, nil, false, now
    checkpoint(now)
  end

  local function onLinkUp(now)
    self.linkUp, self.downSince = true, nil
    avg.reset()
    curHighSince, curLowSince = nil, nil
    local pk = self.pk
    if pk then
      pk.check, pk.checkUntil = true, now + M.CHECK_CS
    else
      self.pk = newPack(now)
    end
  end

  local function onLinkDown(now)
    self.linkUp, self.downSince = false, now
    self.inFailsafe = false
    self.vcell, self.rssi, self.margin = nil, nil, nil
    avg.reset()
    local pk = self.pk
    if pk and pk.armed then
      pk.drops = pk.drops + 1
      if not pk.suspended then
        if pk.armStart then pk.armedCs = pk.armedCs + (now - pk.armStart) end
        pk.armStart, pk.suspended, pk.lostAt = nil, true, now
      end
      checkpoint(now)
    end
  end

  -- true / false / "fs" / nil (unknown: keep the current state)
  local function detect(snap, now)
    local has = snap.has
    if has.fm then
      self.armSource = "FM"
      if snap.fm == nil then return nil end
      return M.fmArmed(snap.fm)
    end
    local sw = self.cfg.armSwitch
    if sw ~= 0 then
      self.armSource = "switch"
      return getSwitchValue(sw) == true
    end
    if has.a then
      self.armSource = "current"
      local a = snap.a
      if a == nil then return nil end
      if a > M.CURR_ARM_A then
        curLowSince = nil
        curHighSince = curHighSince or now
        if now - curHighSince >= M.CURR_ARM_CS then return true end
      elseif a < M.CURR_DISARM_A then
        curHighSince = nil
        curLowSince = curLowSince or now
        if now - curLowSince >= M.CURR_DISARM_CS then return false end
      end
      return nil
    end
    self.armSource = nil
    return nil
  end

  -- After the link returns to an existing pack: same pack, or a swap?
  local function swapCheck(now, vAvg)
    local pk = self.pk
    if vAvg == nil then
      if now >= pk.checkUntil then pk.check = false end
      return
    end
    pk.check = false
    if not pk.cells then return end
    local newCells = pack.cells(vAvg, self.cfg.cells)
    local vc = vAvg / pk.cells
    local swapped = (newCells ~= nil and newCells > pk.cells)
    if not swapped and pk.lastRest then
      swapped = vc >= pk.lastRest + M.SWAP_REST_V
    elseif not swapped and pk.vLast then
      swapped = vc >= pk.vLast + M.SWAP_LOAD_V
    end
    if swapped then
      self.endPack("swap", now)
      self.pk = newPack(now)
    end
  end

  -- One sample (every 200 ms). `snap` comes from sensors.read().
  function self.step(snap, now)
    if not snap.up then
      if self.linkUp then onLinkDown(now) end
      local pk = self.pk
      if pk and self.downSince and now - self.downSince >= M.LINK_END_CS then
        self.endPack("link", now)
      elseif pk and pk.everArmed and pk.labelAt and now - pk.labelAt >= M.SAVE_LABEL_CS then
        checkpoint(now)       -- note set after unplugging: keep it safe too
      end
      return
    end
    if not self.linkUp then onLinkUp(now) end
    if not self.pk then self.pk = newPack(now) end

    if snap.v then avg.push(snap.v) end
    local vAvg = (avg.n >= M.AVG_READY) and avg.value() or nil
    if self.pk.check then
      swapCheck(now, vAvg)
      if self.pk.check then return end      -- wait for the verdict
    end
    local pk = self.pk

    if vAvg and not pk.cells and not pk.armed then
      pk.cells = pack.cells(vAvg, self.cfg.cells)
    end
    local vc = (vAvg and pk.cells) and (vAvg / pk.cells) or nil
    self.vcell = vc

    -- arm state
    local a = detect(snap, now)
    if self.armSource == "FM" then pk.hasFM = true end
    if a == "fs" then
      if pk.armed and not self.inFailsafe then pk.failsafes = pk.failsafes + 1 end
      self.inFailsafe = true
      a = nil
    elseif a ~= nil then
      self.inFailsafe = false
    end
    if pk.suspended then
      if a == true then                       -- still armed: count the gap
        pk.armedCs = pk.armedCs + (now - pk.lostAt)
        pk.armStart, pk.suspended = now, false
      elseif a == false then                  -- landed while out of contact
        onDisarm(now)
      end
    elseif a == true and not pk.armed then
      onArm(now)
    elseif a == false and pk.armed then
      onDisarm(now)
    end

    -- link quality
    local rssi = link.bestRssi(snap.rss1, snap.rss2)
    local rate, sens = link.rate(snap.rfmd)
    local margin = link.margin(rssi, sens)
    self.rssi, self.margin, self.rate = rssi, margin, rate
    if rate then pk.rate = rate end

    -- capacity: Capa restarts at 0 when the flight controller reboots
    if snap.mah then
      pk.hasCapa = true
      if pk.capaLast and snap.mah < pk.capaLast - 5 then
        pk.capaAcc = pk.capaAcc + pk.capaLast
      end
      pk.capaLast = snap.mah
    end

    if pk.armed and not pk.suspended then
      pk.lqMin = lower(pk.lqMin, snap.lq)
      pk.rssiMin = lower(pk.rssiMin, rssi)
      pk.marginMin = lower(pk.marginMin, margin)
      pk.tpwrMax = higher(pk.tpwrMax, snap.tpwr)
      pk.vMin = lower(pk.vMin, vc)
      local amps = snap.a
      if amps then
        pk.aMax = higher(pk.aMax, amps)
        pk.aSum, pk.aN = pk.aSum + amps, pk.aN + 1
      end
      local lat, lon = snap.lat, snap.lon
      if lat then
        if not pk.homeLat then pk.homeLat, pk.homeLon = lat, lon end
        pk.distMax = higher(pk.distMax, M.distance(pk.homeLat, pk.homeLon, lat, lon))
        pk.altMax = higher(pk.altMax, snap.galt)
        pk.spdMax = higher(pk.spdMax, snap.gspd)
      end
    elseif not pk.armed and vc then
      if not pk.disarmedAt or now - pk.disarmedAt >= M.REST_CS then
        pk.lastRest = vc
      end
    end
    if vc then pk.vLast = vc end

    -- periodic and deferred checkpoints
    if pk.everArmed then
      if pk.armed and not pk.suspended and now - (pk.savedAt or 0) >= M.SAVE_ARMED_CS then
        checkpoint(now)
      elseif pk.labelAt and now - pk.labelAt >= M.SAVE_LABEL_CS then
        checkpoint(now)
      end
    end
  end

  return self
end

return M
