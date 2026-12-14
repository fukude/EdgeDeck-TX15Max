-- EdgeTX widget CPU-limit emulator with exact instruction counting.
--
-- What the radio does (EdgeTX v2.12.6 / v3.0.0-rc1, radio/src/lua/widgets.cpp
-- and lua_widget.cpp):
--   * Before create(), update(), refresh() and background() EdgeTX installs a
--     count hook that fires every 200 Lua VM instructions.
--   * refresh() and the LVGL property callbacks that EdgeTX evaluates right
--     after it (callRefs) share ONE budget. The counter is not reset between.
--   * On the 101st hook (20,200 instructions) the hook removes its count mask
--     and raises "CPU limit". If nothing catches it, the widget is disabled
--     until the model is reloaded. If a pcall inside the widget catches it,
--     the remainder of that call runs with no limit at all.
--
-- This emulator counts every VM instruction executed by widget code (any chunk
-- whose source path contains "EdgeDeck/") and raises "CPU limit" once, at the
-- same instruction. Instructions spent inside the rig's mocks are not counted:
-- on the radio those are C functions and cost one CALL instruction, which the
-- widget side of the call already pays here too. After the limit it keeps
-- counting (without raising again) so reports show the full cost of a call.

local M = {
  LIMIT = 20200,      -- hard: EdgeTX raises "CPU limit" here
  TARGET = 10000,     -- soft: our design ceiling, about half the hard limit
}

local getinfo = debug.getinfo
local sethook = debug.sethook

local widgetSource = {}
local function isWidget(src)
  local v = widgetSource[src]
  if v == nil then
    v = (string.find(src, "EdgeDeck/", 1, true) ~= nil)
      and (string.find(src, "/tests/", 1, true) == nil)
    widgetSource[src] = v
  end
  return v
end

-- Run fn(...) under the emulated budget.
-- Returns a record: { ok, err, instr, hitLimit, results = {...} }
function M.run(fn, ...)
  local count, armed, hit = 0, true, false
  local limit = M.LIMIT
  local function hook()
    local info = getinfo(2, "S")
    if info and isWidget(info.source) then
      count = count + 1
      if armed and count >= limit then
        armed = false
        hit = true
        error("CPU limit", 2)
      end
    end
  end
  local args = table.pack(...)
  sethook(hook, "", 1)
  local res = table.pack(pcall(fn, table.unpack(args, 1, args.n)))
  sethook()
  local rec = { ok = res[1], instr = count, hitLimit = hit }
  if res[1] then
    rec.results = table.pack(table.unpack(res, 2, res.n))
  else
    rec.err = res[2]
  end
  return rec
end

return M
