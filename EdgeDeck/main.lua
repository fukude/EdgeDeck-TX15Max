-- EdgeDeck, TX15 Max edition: flight and battery logger for EdgeTX.
--
-- This file loads the parts and connects them to EdgeTX:
--   core/  logging: sensors, arm detection, one log row per battery pack,
--          crash recovery, last GPS position, reading the log back, alerts
--   ui/    the four screens FLY / BAT / LOG / GPS and the frame around them
-- Design: docs/ARCHITECTURE.md. Decisions: docs/DECISIONS.md.
--
-- Safety rules this file keeps (docs/ARCHITECTURE.md):
--   * read-only toward the radio: no model, mixer, RF or LED changes
--   * files only under /LOGS/EdgeDeck/; flights.csv is only appended to
--   * every call stays far below EdgeTX's 20,200-instruction limit; work is
--     paced by getTime(), never by how often EdgeTX calls the widget
--   * an error stops EdgeDeck's own work once and shows it; it never retries
--     in a loop. A screen or alert error never stops logging.

local DIR = "/WIDGETS/EdgeDeck/"
local TICK_CS = 20          -- sample telemetry every 200 ms

-- Widget settings. EdgeTX stores values by POSITION: new options only ever go
-- at the end. Voltages are in centivolts (350 = 3.50 V); 0 means automatic.
local options = {
  { "Cells",      VALUE, 0, 0, 12 },     -- 0 = detect per pack (LiHV aware)
  { "CellWarn",   VALUE, 0, 0, 430 },    -- 0 = 3.50 V (1S: 3.30 V)
  { "CellCrit",   VALUE, 0, 0, 430 },    -- 0 = 3.30 V (1S: 3.10 V)
  { "LQWarn",     VALUE, 80, 0, 100 },   -- %
  { "LQCrit",     VALUE, 50, 0, 100 },   -- %
  { "MarginWarn", VALUE, 10, 0, 40 },    -- dB above the receiver's limit
  { "MarginCrit", VALUE, 5, 0, 40 },     -- dB
  { "ArmSwitch",  SWITCH, 0 },           -- only for quads without FM sensor
  { "ModeSwitch", SWITCH, 0 },           -- optional: next alert mode when switched on
  { "Voice",      BOOL, 0 },             -- speak numbers with alerts
  { "Accent",     COLOR, lcd.RGB(0x8E, 0x1B, 0x24) },
}

-- ---------------------------------------------------------------------------
-- The app: one per Lua state, shared by every EdgeDeck widget instance so
-- that two instances never sample or log twice.
-- ---------------------------------------------------------------------------
local app

local function loadModule(path, arg)
  local chunk, err = loadScript(DIR .. path .. ".lua")
  if not chunk then error("missing " .. path .. ".lua: " .. tostring(err), 0) end
  return chunk(arg)
end

local function newApp()
  local a = { fatal = nil, uiFatal = nil, started = false, lastTick = nil, ticks = 0 }
  local ok, err = pcall(function()
    a.link = loadModule("core/link")
    a.pack = loadModule("core/pack")
    a.logstore = loadModule("core/logstore")
    a.sensorsMod = loadModule("core/sensors")
    a.sessionMod = loadModule("core/session")
    a.gpsMod = loadModule("core/gpsstore")
    a.store = a.logstore.new()
    a.sensors = a.sensorsMod.new()
    a.session = a.sessionMod.new({ pack = a.pack, link = a.link, store = a.store })
    a.gps = a.gpsMod.new(a.store.ensureDir, a.sessionMod.distance)
  end)
  if not ok then a.fatal = tostring(err); return a end
  -- Alerts and screens load separately: if they fail, logging still runs.
  ok, err = pcall(function()
    a.alertsMod = loadModule("core/alerts")
    a.alerts = a.alertsMod.new({ pack = a.pack, dir = a.logstore.DIR, ensureDir = a.store.ensureDir })
    a.alerts.load()
  end)
  if not ok then a.alerts, a.alertErr = nil, tostring(err) end
  ok, err = pcall(function()
    a.logreadMod = loadModule("core/logread")
    a.kit = loadModule("ui/kit")
    a.traceMod = loadModule("ui/trace")
    a.trace = a.traceMod.new()
    a.shell = loadModule("ui/shell", a.kit)
    a.screens = {
      fly = loadModule("ui/fly", a.kit), bat = loadModule("ui/bat", a.kit),
      log = loadModule("ui/log", a.kit), gps = loadModule("ui/gps", a.kit),
    }
  end)
  if not ok then a.uiFatal, a.shell = tostring(err), nil end
  return a
end

local function currentModelName()
  local info = model.getInfo()
  return (info and info.name) or ""
end

local function attach(wgt, opts)
  wgt.options = opts
  if app.fatal then return end
  local ok, err = pcall(function()
    local now = getTime()
    local name = currentModelName()
    if app.session.setModel(name, now) then
      app.sensors.reset()
      app.gps.load(name)
      app.home = nil
    end
    app.session.configure(opts)
    app.opts = opts
  end)
  if not ok then app.fatal = tostring(err) end
end

local function tick()
  if app.fatal then return end
  local now = getTime()
  if app.lastTick and now - app.lastTick < TICK_CS then return end
  app.lastTick = now
  local ok, err = pcall(function()
    if not app.started then
      app.started = true
      app.recoveredRow = app.store.recover()
    end
    local s = app.session
    local snap = app.sensors.read(now)
    local wasUp = s.linkUp
    local wasArmed = s.pk ~= nil and s.pk.armed
    s.step(snap, now)
    app.gps.update(snap, now)
    local pk = s.pk
    -- home: the first armed GPS fix of the pack (D26)
    if pk and pk.homeLat then
      local h = app.home
      if not h or h.lat ~= pk.homeLat or h.lon ~= pk.homeLon then
        app.home = { lat = pk.homeLat, lon = pk.homeLon }
      end
    end
    -- the last position is also saved when the quad disarms or the link drops
    if (wasUp and not s.linkUp) or (wasArmed and not (pk and pk.armed)) then
      app.gps.save(now)
    end
    app.ticks = app.ticks + 1
  end)
  if not ok then app.fatal = tostring(err) end
  -- Alerts: an error stops only them, and the screens say so.
  if ok and app.alerts then
    local ok2, err2 = pcall(app.alerts.step, app.session, app.sensors.snap, app.opts or {}, now)
    if not ok2 then app.alerts, app.alertErr = nil, tostring(err2) end
  end
  -- The voltage trace is only for the screens: an error drops the trace.
  if ok and app.trace then
    local s = app.session
    local pk = s.pk
    ok = pcall(app.trace.push, pk, s.vcell, pk ~= nil and pk.armed and not pk.suspended, now)
    if not ok then app.trace = nil end
  end
end

-- ---------------------------------------------------------------------------
-- EdgeTX entry points
-- ---------------------------------------------------------------------------
local function create(zone, opts)
  if not app then app = newApp() end
  local wgt = { zone = zone }
  attach(wgt, opts)
  if app.shell then app.shell.init(wgt, app.screens) end
  return wgt
end

local function update(wgt, opts)
  attach(wgt, opts)
  if app.shell then app.shell.invalidate(wgt) end   -- the accent may have changed
end

local function background(wgt)
  tick()
end

-- Shown once; the widget then stays as it is. A screen error never stops
-- logging: the core keeps running.
local function showError(wgt)
  lvgl.clear()
  local z = wgt.zone
  lvgl.build({ { type = "label", x = 4, y = 4, w = z.w - 8, h = z.h - 8,
                 text = wgt.uiError, color = lcd.RGB(0xE5, 0x48, 0x4D), font = SMLSIZE } })
end

local function refresh(wgt, event, touchState)
  tick()
  if wgt.uiError then return end
  local ok, err
  if not app.shell then
    ok = false
    err = app.fatal and ("EdgeDeck stopped: " .. app.fatal)
          or ("EdgeDeck screen error (logging continues): " .. tostring(app.uiFatal))
  else
    ok, err = pcall(app.shell.refresh, wgt, app, event)
    if not ok then err = "EdgeDeck screen error (logging continues): " .. tostring(err) end
  end
  if not ok then
    wgt.uiError = err
    pcall(showError, wgt)
  end
end

return {
  name = "EdgeDeck",
  options = options,
  create = create,
  update = update,
  refresh = refresh,
  background = background,
  useLvgl = true,
}
