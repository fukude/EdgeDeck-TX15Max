-- Fake EdgeTX runtime for running EdgeDeck on a desktop Lua 5.3.
--
-- Mirrors the parts of EdgeTX 2.12/3.0 that EdgeDeck touches, with the
-- behaviour that matters for safety:
--   * per-call instruction budget, shared by refresh() and LVGL callbacks
--     (see rig/cpu.lua)
--   * an in-memory SD card with FatFs semantics: "w" truncates, "a" appends,
--     every other mode is read-only, rename() refuses to overwrite
--   * telemetry sensors, getFieldInfo ids, string and table sensors
--   * a controllable clock (getTime in 10 ms ticks, getDateTime)
--   * an LVGL mock that keeps label text current so tests can read the screen
--   * float32 rounding of telemetry values (the radio's Lua uses float32)
--
-- Only globals EdgeTX actually provides are exposed to the widget; anything
-- missing shows up as a nil-call error instead of silently working.

local cpu = require("rig.cpu")

local M = {}

M.profiles = {
  tx15  = { w = 480, h = 320, radio = "tx15",  fw = { 2, 12, 6 } },
  tx16s = { w = 480, h = 272, radio = "tx16s", fw = { 2, 12, 6 } },
  mk3   = { w = 800, h = 480, radio = "tx16smk3", fw = { 2, 12, 6 } },
}

-- Load a widget source file. Its chunk name starts with "@widget/", which is
-- how rig/cpu.lua tells widget code (counted) from rig and test code (not
-- counted), wherever the repository is checked out.
function M.loadWidgetFile(path, env)
  local f = io.open(path, "rb")
  if not f then return nil, "cannot open " .. path end
  local src = f:read("a")
  f:close()
  return load(src, "@widget/" .. path, "t", env)
end

-- Round to the radio's number types.
function M.f32(x)
  if math.type(x) ~= "float" then return x end
  return (string.unpack("<f", string.pack("<f", x)))
end

-- ---------------------------------------------------------------------------
-- Virtual SD card
-- ---------------------------------------------------------------------------
local FR_OK, FR_NO_FILE, FR_NO_PATH, FR_DENIED, FR_EXIST = 0, 4, 5, 7, 8

local function norm(path)
  path = tostring(path or "")
  if string.sub(path, 1, 1) ~= "/" then path = "/" .. path end
  if #path > 1 and string.sub(path, -1) == "/" then path = string.sub(path, 1, -2) end
  return path
end

local function parent(path)
  local p = string.match(path, "^(.*)/[^/]*$")
  if p == nil or p == "" then return "/" end
  return p
end

local function newFs()
  local fs = {
    files = {},
    dirs = {},
    stats = { opens = 0, writeCalls = {}, bytes = {}, truncates = {} },
  }
  for _, d in ipairs({ "/", "/WIDGETS", "/WIDGETS/EdgeDeck", "/LOGS",
                       "/MODELS", "/SCRIPTS", "/SOUNDS" }) do
    fs.dirs[d] = true
  end
  function fs.put(path, content) fs.files[norm(path)] = content end
  function fs.get(path) return fs.files[norm(path)] end
  function fs.lines(path)
    local c = fs.files[norm(path)]
    if c == nil then return nil end
    local out = {}
    for line in string.gmatch(c, "([^\n]*)\n?") do
      if line ~= "" then out[#out + 1] = line end
    end
    return out
  end
  return fs
end

local function makeIo(fs)
  local lib = {}
  local function bump(t, k, n) t[k] = (t[k] or 0) + (n or 1) end

  function lib.open(path, mode)
    path = norm(path)
    mode = mode or "r"
    fs.stats.opens = fs.stats.opens + 1
    local m = string.sub(mode, 1, 1)
    if m == "w" or m == "a" then
      if not fs.dirs[parent(path)] then return nil, "no path" end
      if m == "w" or fs.files[path] == nil then
        if m == "w" then bump(fs.stats.truncates, path) end
        fs.files[path] = ""
      end
      return { path = path, write = true, pos = #fs.files[path] }
    end
    if fs.files[path] == nil then return nil, "no file" end
    return { path = path, write = false, pos = 0 }
  end

  function lib.read(f, n)
    if type(f) ~= "table" or f.closed then error("bad file", 2) end
    if f.write then return "" end           -- FR_DENIED -> 0 bytes read
    local c = fs.files[f.path] or ""
    n = math.tointeger(n) or 0
    local s = string.sub(c, f.pos + 1, f.pos + n)
    f.pos = f.pos + #s
    return s
  end

  function lib.write(f, ...)
    if type(f) ~= "table" or f.closed then error("bad file", 2) end
    if not f.write then return nil, "denied" end
    local parts = table.pack(...)
    for i = 1, parts.n do
      local v = parts[i]
      if math.type(v) == "float" then
        v = string.format("%.7g", M.f32(v))  -- radio's LUA_NUMBER_FMT
      else
        v = tostring(v)
      end
      local c = fs.files[f.path] or ""
      fs.files[f.path] = string.sub(c, 1, f.pos) .. v .. string.sub(c, f.pos + #v + 1)
      f.pos = f.pos + #v
      bump(fs.stats.bytes, f.path, #v)
    end
    bump(fs.stats.writeCalls, f.path)
    return f
  end

  function lib.seek(f, off)
    local size = #(fs.files[f.path] or "")
    off = math.tointeger(off) or 0
    if not f.write and off > size then off = size end
    f.pos = off
    return FR_OK
  end

  function lib.close(f)
    if type(f) == "table" then f.closed = true end
  end

  return lib
end

local function makeFsGlobals(fs, clock)
  local g = {}
  function g.fstat(path)
    path = norm(path)
    local c = fs.files[path]
    if c == nil then
      if fs.dirs[path] then return { size = 0, attrib = 16 } end
      return nil, "not found"
    end
    return { size = #c, attrib = 32, time = clock.dateTime() }
  end
  function g.del(path)
    path = norm(path)
    if fs.files[path] == nil then return FR_NO_FILE end
    fs.files[path] = nil
    return FR_OK
  end
  function g.rename(from, to)
    from, to = norm(from), norm(to)
    if fs.files[from] == nil then return FR_NO_FILE end
    if fs.files[to] ~= nil then return FR_EXIST end
    if not fs.dirs[parent(to)] then return FR_NO_PATH end
    fs.files[to], fs.files[from] = fs.files[from], nil
    return FR_OK
  end
  function g.mkdir(path)
    path = norm(path)
    if fs.dirs[path] or fs.files[path] then return FR_EXIST end
    if not fs.dirs[parent(path)] then return FR_NO_PATH end
    fs.dirs[path] = true
    return FR_OK
  end
  function g.dir(path)
    path = norm(path)
    local names = {}
    local prefix = (path == "/") and "/" or (path .. "/")
    for p in pairs(fs.files) do
      if string.sub(p, 1, #prefix) == prefix and not string.find(p, "/", #prefix + 1, true) then
        names[#names + 1] = string.sub(p, #prefix + 1)
      end
    end
    for p in pairs(fs.dirs) do
      if p ~= path and string.sub(p, 1, #prefix) == prefix
         and not string.find(p, "/", #prefix + 1, true) then
        names[#names + 1] = string.sub(p, #prefix + 1)
      end
    end
    table.sort(names)
    local i = 0
    return function() i = i + 1; return names[i] end
  end
  return g
end

-- ---------------------------------------------------------------------------
-- LVGL mock
-- ---------------------------------------------------------------------------
local GETTERS = { text = true, color = true, visible = true, pos = true,
                  size = true, opacity = true, bgColor = true, value = true }

-- Object types and the parameters EdgeTX 2.12.6 accepts for them
-- (radio/src/lua/lua_lvgl_widget.cpp: an unknown key raises "Invalid
-- property"). Only the types EdgeDeck uses are checked.
local COMMON = { x = 1, y = 1, w = 1, h = 1, color = 1, opacity = 1, visible = 1,
                 size = 1, pos = 1, floating = 1, children = 1, type = 1, name = 1 }
local function params(...)
  local t = {}
  for _, list in ipairs({ ... }) do for k in pairs(list) do t[k] = 1 end end
  return t
end
local OBJECT = { flexFlow = 1, flexPad = 1, borderPad = 1, active = 1 }   -- LvglWidgetObject
local BOX = params(OBJECT, { align = 1, scrollBar = 1, scrollDir = 1, scrollTo = 1, scrolled = 1 })
-- Value types EdgeTX checks while building (luaL_checkinteger and friends:
-- a wrong type raises "bad argument #-1 to 'build'").
local function int(v) return math.type(v) == "integer" or (type(v) == "number" and v == math.floor(v)) end
local function num(v) return type(v) == "number" end
local function numOrFn(v) return type(v) == "number" or type(v) == "function" end
local function textOrFn(v) return type(v) == "string" or type(v) == "number" or type(v) == "function" end
local function fn(v) return type(v) == "function" end
local function bool(v) return type(v) == "boolean" end
local PARAM_TYPES = {
  x = int, y = int, w = int, h = int, min = int, max = int,
  color = numOrFn, textColor = numOrFn, font = numOrFn, opacity = numOrFn,
  bgColor = num, align = num, cornerRadius = num, thickness = num,
  rounded = function(v) return type(v) == "number" or type(v) == "boolean" end,
  -- luaL_checkunsigned for each point; a line needs at least two
  pts = function(v)
    if type(v) ~= "table" or #v < 2 then return false end
    for _, p in ipairs(v) do
      if not (int(p[1]) and int(p[2]) and p[1] >= 0 and p[2] >= 0) then return false end
    end
    return true
  end,
  scrollDir = num, scrollBar = bool, checked = bool, floating = bool,
  filled = function(v) return type(v) == "boolean" or type(v) == "function" end,
  text = textOrFn, data = function(v) return type(v) == "string" end,
  press = fn, longpress = fn, get = fn, set = fn,
}
local PARAMS = {
  label = { text = 1, font = 1, align = 1 },
  box = BOX,
  rectangle = params(BOX, { filled = 1, thickness = 1, rounded = 1 }),
  button = params(OBJECT, { text = 1, font = 1, textColor = 1, cornerRadius = 1, press = 1,
                            longpress = 1, checked = 1 }),
  slider = params(OBJECT, { min = 1, max = 1, get = 1, set = 1 }),
  qrcode = params(OBJECT, { data = 1, bgColor = 1 }),
  line = { pts = 1, rounded = 1, thickness = 1 },
}

local function makeLvgl(rt)
  local lib = {}
  local live = {}       -- getter callbacks evaluated after each refresh
  local nodes = {}      -- every node currently on screen
  local pendingClear = {}
  rt.lvglStats = { builds = 0, clears = 0, objects = 0, sets = 0, maxCallbacks = 0 }

  local function makeRef(node)
    return {
      _node = node,
      set = function(_, t)
        rt.lvglStats.sets = rt.lvglStats.sets + 1
        if type(t) ~= "table" then error("set() needs a table", 2) end
        for k, v in pairs(t) do
          local want = PARAM_TYPES[k]
          if want and not want(v) then
            error(string.format("bad argument to 'set': %s.%s (%s %s)", node.type, tostring(node.name), k, tostring(v)), 2)
          end
        end
        for k, v in pairs(t) do node[k] = v end
      end,
      show = function() node.visible = true end,
      hide = function() node.visible = false end,
      clear = function() lib.clear(node._ref) end,
    }
  end

  local function walk(node, refs, parent)
    if type(node) ~= "table" then error("LVGL node must be a table", 3) end
    if rt.lvglFrozen then
      error("LVGL build after a failed lvgl.build(parent, ...): on EdgeTX 2.12.6 this froze the UI", 4)
    end
    local allowed = PARAMS[node.type]
    if allowed then
      for k, v in pairs(node) do
        if type(k) == "string" and not COMMON[k] and not allowed[k] and not k:find("^_") then
          error("Invalid property '" .. k .. "' for " .. node.type, 4)
        end
        local want = PARAM_TYPES[k]
        if want and not want(v) then
          error(string.format("bad argument #-1 to 'build': %s.%s is a %s (%s %s)",
                node.type, tostring(node.name), type(v), k, tostring(v)), 4)
        end
      end
    end
    rt.lvglStats.objects = rt.lvglStats.objects + 1
    nodes[#nodes + 1] = node
    node._parent = parent
    local shown = {}
    for k, v in pairs(node) do
      if type(v) == "function" and GETTERS[k] then
        live[#live + 1] = { node = node, key = k, fn = v }
        shown[k] = true
      end
    end
    for k in pairs(shown) do node["_fn_" .. k] = node[k] end
    node._ref = makeRef(node)
    if node.name and refs then refs[node.name] = node._ref end
    local kids = node.children or {}
    node.children = nil
    node._kids = {}
    for _, child in ipairs(kids) do
      node._kids[#node._kids + 1] = child
      walk(child, refs, node)
    end
  end

  local function within(n, anc)
    local p = n._parent
    while p do
      if p == anc then return true end
      p = p._parent
    end
    return false
  end

  -- Evaluate getter callbacks the way EdgeTX's callRefs does: once per
  -- frame, after refresh(), inside the same instruction budget. Like EdgeTX
  -- 2.12.6, a container cleared with lvgl.clear(obj) drops the Lua
  -- references of ALL its children here, including children built after the
  -- clear in the same frame: their press() callbacks stop working.
  function rt.callRefs()
    for _, c in ipairs(pendingClear) do
      for _, n in ipairs(nodes) do
        if within(n, c) then n._refsCleared = true end
      end
    end
    pendingClear = {}
    for i = 1, #live do
      local cb = live[i]
      if not cb.node._refsCleared then
        local v = cb.fn()
        cb.node[cb.key .. "_value"] = v
        if cb.key == "text" then cb.node.shownText = v end
      end
    end
  end

  -- lvgl.clear() clears the whole widget at once; lvgl.clear(obj) deletes
  -- obj's children now and drops their references at the end of the frame.
  function lib.clear(ref)
    rt.lvglStats.clears = rt.lvglStats.clears + 1
    if ref == nil then
      live, nodes, pendingClear = {}, {}, {}
      return
    end
    local target = ref._node
    local keepN, keepL = {}, {}
    for _, n in ipairs(nodes) do if not within(n, target) then keepN[#keepN + 1] = n end end
    for _, cb in ipairs(live) do if not within(cb.node, target) then keepL[#keepL + 1] = cb end end
    nodes, live = keepN, keepL
    target._kids = {}
    pendingClear[#pendingClear + 1] = target
  end

  -- lvgl.build(tree) or lvgl.build(parentRef, tree).
  -- EdgeTX 2.12.6 (api_colorlcd_lvgl.cpp, luaLvglBuild) sets a temporary
  -- parent for the nested form and restores it only if the build finishes.
  -- After an error inside it, objects built later are attached to that
  -- parent; once it is deleted, the UI froze in the simulator. The rig
  -- remembers this state and fails every later build.
  function lib.build(a, b)
    rt.lvglStats.builds = rt.lvglStats.builds + 1
    local parent, tree = nil, a
    if b ~= nil then parent, tree = a._node, b end
    local refs = {}
    local before = #live
    local ok, err = pcall(function()
      for _, node in ipairs(tree) do
        if parent then parent._kids[#parent._kids + 1] = node end
        walk(node, refs, parent)
      end
    end)
    if not ok then
      if parent then rt.lvglFrozen = true end
      error(err, 0)
    end
    rt.lvglStats.maxCallbacks = math.max(rt.lvglStats.maxCallbacks, #live - before)
    return refs
  end

  -- Visible on screen: the node and all its containers.
  local function shownOnScreen(n)
    while n do
      if n.visible == false then return false end
      n = n._parent
    end
    return true
  end
  rt.shownOnScreen = shownOnScreen

  for _, t in ipairs({ "label", "rectangle", "circle", "arc", "image", "qrcode",
                       "box", "button", "momentaryButton", "toggle", "slider",
                       "hline", "vline", "line", "triangle", "textEdit",
                       "numberEdit", "choice", "menu", "page", "dialog", "confirm" }) do
    lib[t] = function(a, b)
      local settings = (type(b) == "table") and b or a
      settings = settings or {}
      settings.type = settings.type or t
      walk(settings, nil)
      return makeRef(settings)
    end
  end

  function lib.isFullScreen() return rt.fullScreen end
  function lib.isAppMode() return rt.fullScreen end
  function lib.exitFullScreen() rt.fullScreen = false end

  -- Shown text of every label and button that is on screen (hidden
  -- containers hide their children), for screen assertions.
  function rt.screenTexts()
    local out = {}
    for _, n in ipairs(nodes) do
      local t = n.shownText
      if t == nil and type(n.text) == "string" then t = n.text end
      if t ~= nil and t ~= "" and shownOnScreen(n) then out[#out + 1] = tostring(t) end
    end
    return out
  end
  function rt.screen() return table.concat(rt.screenTexts(), "\n") end

  function rt.findNodes(pred)
    local out = {}
    for _, n in ipairs(nodes) do if pred(n) then out[#out + 1] = n end end
    return out
  end

  -- The visible node of `type` whose name or text is `key`.
  function rt.find(key, typ)
    for _, n in ipairs(nodes) do
      if (typ == nil or n.type == typ) and (n.name == key or n.text == key)
         and shownOnScreen(n) then
        return n
      end
    end
    return nil
  end

  -- Tap a button (by name or text), as EdgeTX does it: the callback runs
  -- between frames, outside refresh(), with no instruction budget of its own
  -- worth measuring (EdgeDeck's callbacks only record what was asked).
  local function fire(key, which)
    local n = rt.find(key, "button")
    if not n then error("no visible button '" .. tostring(key) .. "'\n" .. rt.screen(), 3) end
    if n._refsCleared then
      error("button '" .. key .. "' lost its callbacks (cleared and built in one frame)", 3)
    end
    local fn = n[which]
    if fn then fn() end
    return n
  end
  function rt.press(key) return fire(key, "press") end
  function rt.longpress(key) return fire(key, "longpress") end

  -- Move a slider to `value` (touch drag or wheel edit).
  function rt.slide(key, value)
    local n = rt.find(key, "slider")
    if not n then error("no visible slider '" .. tostring(key) .. "'", 2) end
    if n._refsCleared then error("slider '" .. key .. "' lost its callbacks", 2) end
    n.set(value)
    n.value = n.get()
    return n
  end

  return setmetatable(lib, {
    __index = function(_, k)
      if type(k) == "string" and string.match(k, "^[A-Z_0-9]+$") then return 0 end
      return nil
    end,
  })
end

-- ---------------------------------------------------------------------------
-- Runtime
-- ---------------------------------------------------------------------------
local EVENTS = {
  "EVT_TOUCH_FIRST", "EVT_TOUCH_BREAK", "EVT_TOUCH_SLIDE", "EVT_TOUCH_TAP",
  "EVT_VIRTUAL_EXIT", "EVT_VIRTUAL_ENTER", "EVT_VIRTUAL_ENTER_LONG",
  "EVT_VIRTUAL_NEXT", "EVT_VIRTUAL_PREV", "EVT_VIRTUAL_NEXT_PAGE",
  "EVT_VIRTUAL_PREV_PAGE", "EVT_VIRTUAL_MENU", "EVT_VIRTUAL_MENU_LONG",
  "EVT_VIRTUAL_PAGE", "EVT_VIRTUAL_PAGE_LONG",
  "EVT_PAGEUP_FIRST", "EVT_PAGEUP_BREAK", "EVT_PAGEUP_LONG",
  "EVT_PAGEDN_FIRST", "EVT_PAGEDN_BREAK", "EVT_PAGEDN_LONG",
  "EVT_SYS_FIRST", "EVT_SYS_BREAK", "EVT_SYS_LONG",
  "EVT_MODEL_FIRST", "EVT_MODEL_BREAK", "EVT_MODEL_LONG",
  "EVT_TELEM_FIRST", "EVT_TELEM_BREAK", "EVT_TELEM_LONG",
  "EVT_ENTER_BREAK", "EVT_ENTER_LONG", "EVT_EXIT_BREAK", "EVT_EXIT_LONG",
  "EVT_ROT_LEFT", "EVT_ROT_RIGHT",
}

function M.new(opts)
  opts = opts or {}
  local prof = M.profiles[opts.profile or "tx15"]
  local rt = {
    profile = prof,
    fullScreen = opts.fullScreen ~= false,
    fs = opts.fs or newFs(),
    sensors = {},
    audio = {},
    logs = {},
    modelName = opts.modelName or "Quad",
    calls = {},
    max = { create = 0, update = 0, refresh = 0, background = 0 },
    limitHits = {},
    disabled = false,
  }

  -- getTime() counts from power-on; the RTC date comes from `epoch`
  -- (seconds), so a reboot test can start a new runtime later in the day.
  local clock = { cs = 0, epoch = opts.epoch or os.time({ year = 2026, month = 6, day = 14,
                                                          hour = 10, min = 0, sec = 0 }) }
  function clock.dateTime()
    local t = os.date("*t", clock.epoch + clock.cs // 100)
    return { year = t.year, mon = t.month, day = t.day,
             hour = t.hour, min = t.min, sec = t.sec }
  end
  rt.clock = clock
  function rt.advance(cs) clock.cs = clock.cs + math.tointeger(cs) end
  function rt.now() return clock.cs end

  -- telemetry
  --
  -- A sensor, once set, stays defined (EdgeTX keeps discovered sensors in the
  -- model). Values follow radio/src/lua/api_general.cpp (v2.12.6):
  --   * getValue() returns 0 for unknown sources, and 0 for every telemetry
  --     source while telemetry is not streaming.
  --   * Streaming means the last CRSF link-statistics frame had a non-zero
  --     uplink LQ (telemetry/crossfire.cpp). ELRS keeps sending link stats
  --     with LQ 0 after the receiver is lost, so tests model "link lost" and
  --     "quad unplugged" as RQly = 0.
  --   * After the link returns, a sensor keeps its old value until the next
  --     frame for it arrives; getSourceValue() reports that through isFresh.
  -- Pass `false` to remove a sensor; setSensors() marks values as updated.
  local ids, nextId = {}, 200
  local updated = {}
  rt.switches = {}
  -- "Delete all" + "Discover new": the same sensors, found in another order,
  -- so every name now belongs to a different id.
  function rt.rediscover()
    local names = {}
    for k in pairs(ids) do names[#names + 1] = k end
    table.sort(names, function(a, b) return ids[a] > ids[b] end)
    for i, k in ipairs(names) do ids[k] = 199 + i end
  end

  function rt.setSensors(t)
    for k, v in pairs(t) do
      if v == false then rt.sensors[k] = nil
      else
        if ids[k] == nil then ids[k] = nextId; nextId = nextId + 1 end
        rt.sensors[k] = v
        updated[k] = clock.cs
      end
    end
  end
  function rt.streaming()
    local q = rt.sensors.RQly
    if q == nil then return next(rt.sensors) ~= nil end
    return type(q) == "number" and q > 0
  end
  local function sensorValue(name)
    local v = rt.sensors[name]
    if type(v) == "number" then return M.f32(v) end
    if type(v) == "table" then      -- GPS lat/lon arrive as float32 too
      local t = {}
      for k, x in pairs(v) do t[k] = M.f32(x) end
      return t
    end
    return v
  end
  local function nameOf(src)
    if type(src) == "number" then
      for name, id in pairs(ids) do
        if id == src and rt.sensors[name] ~= nil then return name end
      end
      return nil
    end
    if rt.sensors[src] ~= nil then return src end
    return nil
  end

  local env = {
    -- standard library subset available in EdgeTX's Lua
    string = string, math = math, table = table, bit32 = bit32, utf8 = utf8,
    coroutine = coroutine,
    pairs = pairs, ipairs = ipairs, next = next, select = select,
    type = type, tostring = tostring, tonumber = tonumber,
    pcall = pcall, error = error, assert = assert,
    setmetatable = setmetatable, getmetatable = getmetatable,
    rawget = rawget, rawset = rawset, rawequal = rawequal, rawlen = rawlen,
    collectgarbage = collectgarbage, load = load, unpack = table.unpack,
    print = function(...)
      local t = table.pack(...)
      for i = 1, t.n do t[i] = tostring(t[i]) end
      rt.logs[#rt.logs + 1] = table.concat(t, "\t")
    end,
  }
  env._G = env
  env.LCD_W, env.LCD_H = prof.w, prof.h
  for k, v in pairs({ LEFT = 0, RIGHT = 0x0400, CENTER = 0x0200, VCENTER = 0x0800,
                      BOLD = 0x8000, SMLSIZE = 0x0100, MIDSIZE = 0x0300, DBLSIZE = 0x0400,
                      XXLSIZE = 0x0500, XXSIZE = 0x0600, TINSIZE = 0x0200, SHADOWED = 0x0040,
                      BLINK = 0x1000, INVERS = 0x2000,
                      -- widget option types (gui/colorlcd/mainview/widget.h)
                      VALUE = 0, SOURCE = 1, BOOL = 2, STRING = 3, TIMER = 5,
                      SWITCH = 6, COLOR = 7, SLIDER = 9, CHOICE = 10, FILE = 11,
                      UNIT_VOLTS = 1, UNIT_PERCENT = 13, UNIT_DB = 17,
                      PREC1 = 0x10, PREC2 = 0x20, PLAY_NOW = 0x10, PLAY_BACKGROUND = 0x20,
                      WHITE = 0xFFFFFF, BLACK = 0, RED = 0xFF0000, GREEN = 0x00FF00,
                      YELLOW = 0xFFFF00, GREY = 0x808080,
                      COLOR_THEME_PRIMARY1 = 0x100, COLOR_THEME_PRIMARY2 = 0x101,
                      COLOR_THEME_SECONDARY1 = 0x102, COLOR_THEME_FOCUS = 0x103,
                      COLOR_THEME_WARNING = 0x104, COLOR_THEME_DISABLED = 0x105 }) do
    env[k] = v
  end
  for i, name in ipairs(EVENTS) do env[name] = 1000 + i end

  env.lcd = {
    RGB = function(r, g, b)
      if g == nil then return r end
      return r * 65536 + g * 256 + b
    end,
    drawText = function() end, drawRectangle = function() end,
    drawFilledRectangle = function() end, setColor = function() end,
    getLastRightPos = function() return 0 end,
    resetBacklightTimeout = function() rt.backlightAt = clock.cs end,
  }

  env.getTime = function() return clock.cs end
  env.getDateTime = function() return clock.dateTime() end
  env.getVersion = function()
    local f = prof.fw
    return string.format("%d.%d.%d", f[1], f[2], f[3]), prof.radio,
      f[1], f[2], f[3], "EdgeTX"
  end
  env.getGeneralSettings = function()
    return { battMin = 6.0, battMax = 8.4, battWarn = 6.6, imperial = 0,
             language = "EN", voice = "en" }
  end
  env.getFieldInfo = function(name)
    if rt.sensors[name] == nil then return nil end
    return { id = ids[name], name = name, desc = name, unit = 0 }
  end
  env.getValue = function(src)
    if src == "tx-voltage" then return M.f32(rt.txVoltage or 7.9) end
    local name = nameOf(src)
    if name == nil or not rt.streaming() then return 0 end
    return sensorValue(name)
  end
  env.getSourceValue = function(src)
    if src == "tx-voltage" then return M.f32(rt.txVoltage or 7.9), true, true end
    local name = nameOf(src)
    if name == nil then return nil end
    local age = clock.cs - (updated[name] or -10000)
    return sensorValue(name), age <= 500, age <= 32
  end
  env.getRSSI = function()
    if not rt.streaming() then return 0, 45, 42 end
    return math.min(99, math.tointeger(rt.sensors.RQly or 0) or 0), 45, 42
  end
  -- Switch positions by index; index 0 (SWSRC_NONE) reads as on, as in EdgeTX.
  env.getSwitchValue = function(idx)
    if idx == 0 then return true end
    return rt.switches[idx] == true
  end
  env.getSwitchIndex = function(name)
    return rt.switchIndex and rt.switchIndex[name] or nil
  end
  env.model = {
    getInfo = function() return { name = rt.modelName } end,
  }
  local function record(kind) return function(...)
    rt.audio[#rt.audio + 1] = { t = clock.cs, kind = kind, args = table.pack(...) }
  end end
  -- As luaL_checkinteger: whole numbers only. `need` arguments are required.
  local function recordInts(kind, need)
    local rec = record(kind)
    return function(...)
      local n = math.max(need, select("#", ...))
      for i = 1, n do
        if math.tointeger((select(i, ...))) == nil then
          error(string.format("bad argument #%d to '%s' (%s)", i, kind, tostring((select(i, ...)))), 2)
        end
      end
      rec(...)
    end
  end
  env.playTone = recordInts("tone", 3)
  env.playNumber = recordInts("number", 2)
  env.playFile = record("file")
  env.playHaptic = recordInts("haptic", 2)
  env.playDuration = record("duration")
  env.setRGBLedColor = record("led")
  env.applyRGBLedColors = record("ledApply")

  env.io = makeIo(rt.fs)
  for k, v in pairs(makeFsGlobals(rt.fs, clock)) do env[k] = v end
  env.lvgl = makeLvgl(rt)
  -- /WIDGETS/EdgeDeck/<name> on the radio is <root><name> in the repo. As on
  -- the radio, the extension is optional and ".luac" falls back to ".lua".
  local root = opts.root or "EdgeDeck/"
  env.loadScript = function(path, mode, scriptEnv)
    local name = string.match(norm(path), "^/WIDGETS/EdgeDeck/(.+)$")
    if not name then return nil, "not found" end
    name = string.gsub(name, "%.luac$", ".lua")
    if not string.find(name, "%.lua$") then name = name .. ".lua" end
    return M.loadWidgetFile(root .. name, scriptEnv or env)
  end
  rt.env = env

  -- -------------------------------------------------------------------------
  -- Widget lifecycle under the instruction budget
  -- -------------------------------------------------------------------------
  local function account(kind, rec)
    rec.kind, rec.t = kind, clock.cs
    rt.calls[#rt.calls + 1] = rec
    if rec.instr > rt.max[kind] then rt.max[kind] = rec.instr end
    if rec.hitLimit then rt.limitHits[#rt.limitHits + 1] = rec end
    if not rec.ok then
      -- Escaped error: EdgeTX disables the widget until the model reloads.
      rt.disabled = true
      rt.disabledBy = kind .. ": " .. tostring(rec.err)
    end
    return rec
  end

  function rt.load(path)
    local chunk, err = M.loadWidgetFile(path or (root .. "main.lua"), env)
    assert(chunk, err)
    local rec = cpu.run(chunk)
    assert(rec.ok, "widget chunk failed: " .. tostring(rec.err))
    rt.widget = rec.results[1]
    return rt.widget
  end

  function rt.create(options, zone)
    zone = zone or { x = 0, y = 0, w = prof.w, h = prof.h }
    rt.options = options
    local rec = account("create", cpu.run(rt.widget.create, zone, options))
    if rec.ok then rt.wgt = rec.results[1] end
    return rec
  end

  function rt.update(options)
    rt.options = options
    if rt.disabled then return nil end
    return account("update", cpu.run(rt.widget.update, rt.wgt, options))
  end

  function rt.refresh(event, touch)
    if rt.disabled then return nil end
    return account("refresh", cpu.run(function()
      rt.widget.refresh(rt.wgt, rt.fullScreen and event or nil,
        rt.fullScreen and touch or nil)
      rt.callRefs()
    end))
  end

  function rt.background()
    if rt.disabled or not rt.widget.background then return nil end
    return account("background", cpu.run(rt.widget.background, rt.wgt))
  end

  -- Run `seconds` of simulated time, calling refresh (visible) or background
  -- (hidden) every `stepCs` ticks. Returns the largest instruction count seen.
  function rt.run(seconds, opts2)
    opts2 = opts2 or {}
    local step = opts2.stepCs or 5
    local kind = opts2.kind or "refresh"
    local maxI = 0
    local steps = math.floor(seconds * 100 / step + 0.5)
    for _ = 1, steps do
      rt.advance(step)
      if opts2.each then opts2.each(rt) end
      local rec = (kind == "background") and rt.background() or rt.refresh()
      if rec and rec.instr > maxI then maxI = rec.instr end
    end
    return maxI
  end

  -- Find a local function or table of the widget by name, by walking
  -- upvalues (and tables reachable from them) starting at the functions the
  -- widget returned. Test-only.
  function rt.findLocal(name)
    local seen, queue = {}, { rt.widget }
    while #queue > 0 do
      local x = table.remove(queue, 1)
      if not seen[x] then
        seen[x] = true
        if type(x) == "function" then
          local i = 1
          while true do
            local n, v = debug.getupvalue(x, i)
            if not n then break end
            if n == name then return v end
            if type(v) == "function" or (type(v) == "table" and v ~= env) then
              queue[#queue + 1] = v
            end
            i = i + 1
          end
        else
          for _, v in pairs(x) do
            if type(v) == "function" or (type(v) == "table" and v ~= env) then
              queue[#queue + 1] = v
            end
          end
        end
      end
    end
    return nil
  end

  return rt
end

return M
