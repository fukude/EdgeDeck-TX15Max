-- EdgeDeck, TX15 Max edition: flight and battery logger for EdgeTX.
--
-- Status: core only. This file runs the logging core (sensors, arm detection,
-- one log row per battery pack, crash recovery) and shows a plain preview
-- screen. The four screens FLY / BAT / LOG / GPS come next (docs/DECISIONS.md
-- D33). Design: docs/ARCHITECTURE.md.
--
-- Safety rules this file keeps (docs/ARCHITECTURE.md):
--   * read-only toward the radio: no model, mixer, RF or LED changes
--   * files only under /LOGS/EdgeDeck/; flights.csv is only appended to
--   * every call stays far below EdgeTX's 20,200-instruction limit; work is
--     paced by getTime(), never by how often EdgeTX calls the widget
--   * an error stops EdgeDeck's own work once and shows it; it never retries
--     in a loop

local DIR = "/WIDGETS/EdgeDeck/"
local TICK_CS = 20          -- sample telemetry every 200 ms
local UI_CS = 20            -- update labels at most every 200 ms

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
  { "ModeSwitch", SWITCH, 0 },           -- optional: cycles alert modes
  { "Voice",      BOOL, 0 },             -- speak numbers with alerts
  { "Accent",     COLOR, lcd.RGB(0x8E, 0x1B, 0x24) },
}

-- Palette (D28): dark and understated; colour only when it means something.
local C = {
  bg = lcd.RGB(0x0B, 0x0B, 0x0C), panel = lcd.RGB(0x17, 0x17, 0x1A),
  line = lcd.RGB(0x2A, 0x2A, 0x2F), text = lcd.RGB(0xE8, 0xE6, 0xE3),
  dim = lcd.RGB(0x8C, 0x8A, 0x88), ready = lcd.RGB(0x5E, 0x9E, 0x6B),
  warn = lcd.RGB(0xD6, 0x9A, 0x2D), crit = lcd.RGB(0xE5, 0x48, 0x4D),
}

-- ---------------------------------------------------------------------------
-- The app: one per Lua state, shared by every EdgeDeck widget instance so
-- that two instances never sample or log twice.
-- ---------------------------------------------------------------------------
local app

local function loadModule(name)
  local chunk, err = loadScript(DIR .. "core/" .. name .. ".lua")
  if not chunk then error("missing core/" .. name .. ".lua: " .. tostring(err), 0) end
  return chunk()
end

local function newApp()
  local a = { fatal = nil, started = false, lastTick = nil, ticks = 0 }
  local ok, err = pcall(function()
    a.link = loadModule("link")
    a.pack = loadModule("pack")
    a.logstore = loadModule("logstore")
    a.sensorsMod = loadModule("sensors")
    a.sessionMod = loadModule("session")
    a.store = a.logstore.new()
    a.sensors = a.sensorsMod.new()
    a.session = a.sessionMod.new({ pack = a.pack, link = a.link, store = a.store })
  end)
  if not ok then a.fatal = tostring(err) end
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
    if app.session.setModel(currentModelName(), now) then app.sensors.reset() end
    app.session.configure(opts)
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
    local snap = app.sensors.read(now)
    app.session.step(snap, now)
    app.ticks = app.ticks + 1
  end)
  if not ok then app.fatal = tostring(err) end
end

-- ---------------------------------------------------------------------------
-- Temporary preview screen (replaced by FLY / BAT / LOG / GPS)
-- ---------------------------------------------------------------------------
local SCR_W = (type(LCD_W) == "number") and LCD_W or 480
local SCR_H = (type(LCD_H) == "number") and LCD_H or 320
-- App mode menu button (about 46 x 45 px in the EdgeTX 2.12.6 simulator),
-- with a margin
local CORNER_W, CORNER_H = 52, 48

local function isFull(wgt)
  local z = wgt.zone
  if z and z.w >= SCR_W and z.h >= SCR_H then return true end
  return lvgl.isFullScreen ~= nil and lvgl.isFullScreen() == true
end

local function label(name, x, y, w, h, text, color, font, align)
  return { type = "label", name = name, x = x, y = y, w = w, h = h,
           text = text or "", color = color or C.text, font = font or 0,
           align = align or LEFT }
end

local ROWS = { "link", "arm", "pack", "log" }
local ROW_TITLES = { link = "LINK", arm = "ARM", pack = "PACK", log = "LOG" }

local function build(wgt)
  lvgl.clear()
  wgt.shown = {}
  if not isFull(wgt) then
    wgt.layout = "small"
    local z = wgt.zone
    wgt.refs = lvgl.build({
      label("note", 4, 4, z.w - 8, z.h - 8,
            "EdgeDeck needs the full screen: use the App mode layout.", C.dim, SMLSIZE),
    })
    return
  end
  wgt.layout = "full"
  local tree = {
    { type = "rectangle", x = 0, y = 0, w = SCR_W, h = SCR_H, color = C.bg, filled = true },
    -- EdgeTX draws its menu button over the top-left corner in App mode
    -- (CORNER_W x CORNER_H) until the widget goes full screen: keep it clear.
    -- D28: the accent marks the active tab and selection only, never text.
    label("title", CORNER_W + 8, 8, 150, 30, "EdgeDeck", C.text, BOLD),
    label("model", 220, 8, SCR_W - 232, 30, "", C.text, BOLD, RIGHT),
    label("sub", CORNER_W + 8, 38, SCR_W - CORNER_W - 20, 22,
          "Core preview: logging runs, screens come next.", C.dim, SMLSIZE),
    { type = "rectangle", x = 12, y = 66, w = SCR_W - 24, h = 1, color = C.line, filled = true },
  }
  for i, key in ipairs(ROWS) do
    local y = 76 + (i - 1) * 50
    tree[#tree + 1] = label("k_" .. key, 12, y, 70, 22, ROW_TITLES[key], C.dim, SMLSIZE)
    tree[#tree + 1] = label(key, 82, y, SCR_W - 94, 44, "")
  end
  tree[#tree + 1] = label("foot", 12, SCR_H - 28, SCR_W - 24, 22, "", C.dim, SMLSIZE)
  wgt.refs = lvgl.build(tree)
end

local function mmss(s)
  s = math.floor(s + 0.5)
  return string.format("%d:%02d", s // 60, s % 60)
end

local function texts()
  local t = {}
  if app.fatal then
    t.link = "EdgeDeck stopped: " .. app.fatal
    t.arm, t.pack, t.log = "", "", "Logged packs stay in /LOGS/EdgeDeck/flights.csv."
    t.foot = "Reload the model to restart EdgeDeck."
    return t, true
  end
  local s = app.session
  local i0 = app.sessionMod.i0
  local now = getTime()
  if s.linkUp then
    local parts = { "Connected" }
    if app.sensors.snap.lq then parts[#parts + 1] = "LQ " .. i0(app.sensors.snap.lq) .. " %" end
    if s.rate then parts[#parts + 1] = s.rate end
    if s.margin then parts[#parts + 1] = "margin " .. i0(s.margin) .. " dB" end
    t.link = table.concat(parts, "  ·  ")
  elseif s.downSince then
    t.link = string.format("No link for %d s", (now - s.downSince) // 100)
  else
    t.link = "Waiting for the quad"
  end

  local pk = s.pk
  if not s.armSource then
    t.arm = s.linkUp and "No arm signal: needs FM sensor, Arm switch or current sensor" or "-"
  elseif pk and pk.suspended then
    t.arm = "Armed when the link was lost (" .. s.armSource .. ")"
  elseif pk and pk.armed then
    t.arm = "ARMED (" .. s.armSource .. ")"
  else
    t.arm = "Disarmed (" .. s.armSource .. ")"
  end

  if pk then
    local parts = {}
    if pk.cells then parts[#parts + 1] = i0(pk.cells) .. "S" end
    if s.vcell then parts[#parts + 1] = string.format("%.2f V/cell", s.vcell) end
    parts[#parts + 1] = pk.arms .. (pk.arms == 1 and " arm" or " arms")
    local armedS = pk.armedCs / 100
    if pk.armed and pk.armStart then armedS = armedS + (now - pk.armStart) / 100 end
    parts[#parts + 1] = mmss(armedS) .. " armed"
    if pk.hasCapa then parts[#parts + 1] = i0(pk.capaAcc + (pk.capaLast or 0)) .. " mAh" end
    t.pack = table.concat(parts, "  ·  ")
  else
    t.pack = "No pack"
  end

  local st = app.store
  if st.err then
    t.log = "SD card: " .. st.err
  else
    local n = st.appended
    t.log = n .. (n == 1 and " pack" or " packs") .. " logged since start-up"
    if st.recovered > 0 then t.log = t.log .. " (" .. st.recovered .. " recovered)" end
    if s.lastRow then
      local time, model = string.match(s.lastRow, "^[^,]*,[^,]*,([^,]*),([^,]*),")
      t.log = t.log .. "\nLast: " .. (time or "") .. "  " .. (model or "")
    end
  end
  t.foot = "/LOGS/EdgeDeck/flights.csv"
  return t, st.err ~= nil
end

local function render(wgt)
  local now = getTime()
  if wgt.layout ~= (isFull(wgt) and "full" or "small") then build(wgt) end
  if wgt.layout ~= "full" then return end
  if wgt.uiAt and now - wgt.uiAt < UI_CS then return end
  wgt.uiAt = now
  local t, problem = texts()
  local refs, shown = wgt.refs, wgt.shown
  local name = app.session and app.session.model or ""
  if shown.model ~= name then shown.model = name; refs.model:set({ text = name }) end
  for _, key in ipairs(ROWS) do
    local v = t[key] or ""
    if shown[key] ~= v then shown[key] = v; refs[key]:set({ text = v }) end
  end
  if shown.foot ~= t.foot then shown.foot = t.foot; refs.foot:set({ text = t.foot }) end
  local color = (problem or app.fatal) and C.crit or C.text
  if shown.logColor ~= color then
    shown.logColor = color
    refs.log:set({ color = color })
    refs.link:set({ color = app.fatal and C.crit or C.text })
  end
end

-- ---------------------------------------------------------------------------
-- EdgeTX entry points
-- ---------------------------------------------------------------------------
local function create(zone, opts)
  if not app then app = newApp() end
  local wgt = { zone = zone }
  attach(wgt, opts)
  return wgt
end

local function update(wgt, opts)
  attach(wgt, opts)
  wgt.layout = nil            -- rebuild: the accent colour may have changed
end

local function background(wgt)
  tick()
end

-- A screen error must never stop logging: it is shown once, then only the
-- core keeps running for this widget.
local function showUiError(wgt)
  lvgl.clear()
  local z = wgt.zone
  lvgl.build({ label("err", 4, 4, z.w - 8, z.h - 8,
    "EdgeDeck screen error (logging continues): " .. wgt.uiError, C.crit, SMLSIZE) })
end

local function refresh(wgt, event, touchState)
  tick()
  if wgt.uiError then return end
  local ok, err = pcall(render, wgt)
  if not ok then
    wgt.uiError = tostring(err)
    pcall(showUiError, wgt)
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
