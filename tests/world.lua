-- Shared scaffolding for the scenario tests (core_test.lua, ui_test.lua):
-- a tiny test framework, CSV helpers, a simulated quad and `world`, which
-- puts the widget, the TX15 rig and a quad together.

local edgetx = require("rig.edgetx")
local cpu = require("rig.cpu")

local LOG = "/LOGS/EdgeDeck/flights.csv"
local CUR = "/LOGS/EdgeDeck/current.csv"
local TMP = "/LOGS/EdgeDeck/current.tmp"
-- Widget source folder; set EDGEDECK_ROOT to test a modified copy.
local ROOT = os.getenv("EDGEDECK_ROOT") or "EdgeDeck/"

-- ---------------------------------------------------------------------------
-- tiny test framework
-- ---------------------------------------------------------------------------
local results = {}
local function check(cond, msg, ...)
  if not cond then error(string.format(msg, ...), 2) end
end
local function near(a, b, tol, what)
  check(type(a) == "number" and math.abs(a - b) <= tol,
        "%s: expected %s (+-%s), got %s", what, tostring(b), tostring(tol), tostring(a))
end
local function eq(a, b, what)
  check(a == b, "%s: expected %q, got %q", what, tostring(b), tostring(a))
end

-- ---------------------------------------------------------------------------
-- CSV helpers
-- ---------------------------------------------------------------------------
local COLUMNS
local function split(line)
  local out = {}
  for field in (line .. ","):gmatch("([^,]*),") do out[#out + 1] = field end
  return out
end
local function rows(rt)
  local lines = rt.fs.lines(LOG)
  if not lines then return {} end
  COLUMNS = COLUMNS or split(lines[1])
  local out = {}
  for i = 2, #lines do
    local f = split(lines[i])
    local r = { _n = #f, _line = lines[i] }
    for j, name in ipairs(COLUMNS) do r[name] = f[j] end
    out[#out + 1] = r
  end
  return out
end
local function num(s) return tonumber(s) end

-- ---------------------------------------------------------------------------
-- simulated quad
-- ---------------------------------------------------------------------------
local Quad = {}
Quad.__index = Quad

function Quad.new(o)
  o = o or {}
  local q = setmetatable({
    cells = o.cells or 4, vcell = o.vcell or 4.35, sag = o.sag or 0.25,
    drain = o.drain or 0.008,             -- V/cell per armed second
    amps = o.amps or 20, mahPerSec = o.mahPerSec or 15,
    link = false, armed = false, fs = false,
    lq = 100, rssi = -60, rfmd = o.rfmd or 29, tpwr = 100,
    mode = o.mode or "ACRO", marker = "*",
    hasFM = o.hasFM ~= false, hasCurr = o.hasCurr ~= false,
    hasCapa = o.hasCapa ~= false, hasV = o.hasV ~= false,
    gps = o.gps, north = 0, alt = 0, speed = 0,
    mah = 0, plugAt = nil, bootDelay = 0,
  }, Quad)
  return q
end

-- Plug a pack in. The flight controller boots, so capacity restarts at 0 and
-- battery/FM frames only arrive after `bootDelay` ticks (old values linger).
function Quad:plug(now, o)
  o = o or {}
  if o.vcell then self.vcell = o.vcell end
  if o.cells then self.cells = o.cells end
  self.link, self.armed, self.fs = true, false, false
  self.mah, self.plugAt, self.bootDelay = 0, now, o.bootDelay or 0
end
function Quad:unplug() self.link, self.armed = false, false end

function Quad:step(dt)
  if self.armed then
    self.vcell = self.vcell - self.drain * dt / 100
    self.mah = self.mah + self.mahPerSec * dt / 100
  end
end

function Quad:sensors(now)
  if not self.link then return { RQly = 0 } end
  local t = { RQly = self.lq, ["1RSS"] = self.rssi, ["2RSS"] = self.rssi - 4,
              RFMD = self.rfmd, TPWR = self.tpwr }
  if now - self.plugAt >= self.bootDelay then
    if self.hasV then t.RxBt = self.cells * (self.vcell - (self.armed and self.sag or 0)) end
    if self.hasCurr then t.Curr = self.armed and self.amps or 0.3 end
    if self.hasCapa then t.Capa = math.floor(self.mah) end
    if self.hasFM then
      t.FM = self.fs and "!FS!" or (self.armed and self.mode or (self.mode .. self.marker))
    end
  end
  if self.gps then
    t.GPS = { lat = self.gps.lat + self.north / 111195, lon = self.gps.lon }
    t.Sats, t.GSpd, t.GAlt = 14, self.speed, self.alt
  end
  return t
end

-- ---------------------------------------------------------------------------
-- world: rig + widget + quad
-- ---------------------------------------------------------------------------
local function defaultOptions()
  return { Cells = 0, CellWarn = 0, CellCrit = 0, LQWarn = 80, LQCrit = 50,
           MarginWarn = 10, MarginCrit = 5, ArmSwitch = 0, ModeSwitch = 0,
           Voice = 0, Accent = 0x8E1B24 }
end

local worlds = {}
local function world(o)
  o = o or {}
  local rt = edgetx.new({ fs = o.fs, epoch = o.epoch, modelName = o.model or "BabyApe",
                          fullScreen = o.fullScreen, root = ROOT })
  if o.prepare then o.prepare(rt) end
  rt.load()
  local opts = defaultOptions()
  for k, v in pairs(o.options or {}) do opts[k] = v end
  local rec = rt.create(opts, o.zone)
  check(rec.ok, "create failed: %s", tostring(rec.err))
  local q = Quad.new(o.quad)
  local w = { rt = rt, q = q, step = o.stepCs or 10, opts = opts }
  function w.run(seconds, kind)
    return rt.run(seconds, { stepCs = w.step, kind = kind, each = function(r)
      q:step(w.step)
      r.setSensors(q:sensors(r.now()))
      if w.extra then w.extra(r) end
    end })
  end
  function w.plug(o2) q:plug(rt.now(), o2) end
  function w.unplug() q:unplug() end
  function w.arm() q.armed = true end
  function w.disarm() q.armed = false end
  -- a standard flight: rest, arm, fly, disarm, rest
  function w.flight(seconds, restAfter)
    w.arm(); w.run(seconds); w.disarm(); w.run(restAfter or 6)
  end
  function w.app() return rt.findLocal("app") end
  worlds[#worlds + 1] = rt
  return w
end

local function healthy(rt)
  check(not rt.disabled, "widget disabled: %s", tostring(rt.disabledBy))
  check(#rt.limitHits == 0, "hit the CPU limit %d times", #rt.limitHits)
  for _, kind in ipairs({ "create", "update", "refresh", "background" }) do
    check(rt.max[kind] <= cpu.TARGET, "%s used %d instructions (ceiling %d)",
          kind, rt.max[kind], cpu.TARGET)
  end
  local app = rt.findLocal("app")
  check(app and not app.fatal, "core stopped: %s", app and tostring(app.fatal))
end

local function test(name, fn)
  local before = #worlds
  local ok, err = pcall(fn)
  local worst = 0
  for i = before + 1, #worlds do
    local rt = worlds[i]
    for _, v in pairs(rt.max) do if v > worst then worst = v end end
    if ok then
      local ok2, err2 = pcall(healthy, rt)
      if not ok2 then ok, err = false, err2 end
    end
  end
  results[#results + 1] = { name = name, ok = ok, err = err, worst = worst }
  print(string.format("%s %-58s max %5d instr%s", ok and "ok  " or "FAIL", name, worst,
                      ok and "" or ("\n     " .. tostring(err))))
end

-- Print the summary and exit non-zero when a test failed.
local function finish()
  local failed, worst = 0, 0
  for _, r in ipairs(results) do
    if not r.ok then failed = failed + 1 end
    if r.worst > worst then worst = r.worst end
  end
  print(string.format("\n%d tests, %d failed. Worst call: %d instructions (ceiling %d, limit %d).",
                      #results, failed, worst, cpu.TARGET, cpu.LIMIT))
  if failed > 0 then os.exit(1) end
end

return {
  edgetx = edgetx, cpu = cpu, LOG = LOG, CUR = CUR, TMP = TMP, ROOT = ROOT,
  check = check, near = near, eq = eq, split = split, rows = rows, num = num,
  Quad = Quad, world = world, healthy = healthy, test = test, finish = finish,
  defaultOptions = defaultOptions,
}
