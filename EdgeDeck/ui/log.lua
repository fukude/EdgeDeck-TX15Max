-- LOG screen (D25): totals for today and all time, one line per pack (newest
-- first, four per page), a filter for this quad or all quads, and a detail
-- view with every recorded value of one pack.
--
-- flights.csv is read by core/logread.lua, backwards and a few kilobytes per
-- refresh: the newest packs show at once, the totals fill in while the rest
-- of the file is read (a few seconds for thousands of packs). The index stays
-- in memory until the model changes, so coming back to LOG is instant.

local K = ...
local C = K.C
local S = {}

local W = K.W
local ROWS = 4
local ROW_Y, ROW_H, ROW_DY = 46, 44, 46   -- four rows end exactly at the tab bar
-- Chunks (1 KB, about ten rows) read per refresh while the index is built:
-- about 1,000 instructions each (tests/ui_test.lua measures it). Frames that
-- also sample telemetry or update the labels read only one.
S.CHUNKS, S.CHUNKS_BUSY = 3, 1

-- Fields of the detail view: column name, label, unit / format.
local DETAIL_L = {
  { "armed_s", "Armed", "time" }, { "arms", "Arms" }, { "cells", "Cells", "S" },
  { "mah", "Used", " mAh" }, { "vcell_start", "V/cell start", " V" },
  { "vcell_min", "V/cell lowest", " V" }, { "vcell_end", "V/cell at rest", " V" },
  { "amps_max", "Current max", " A" }, { "amps_avg", "Current avg", " A" },
  { "pack", "Pack no." }, { "note", "Note" },
}
local DETAIL_R = {
  { "lq_min_pct", "LQ lowest", " %" }, { "rssi_min_dbm", "RSSI lowest", " dBm" },
  { "margin_min_db", "Margin lowest", " dB" }, { "link_drops", "Link drops" },
  { "failsafes", "Failsafes" }, { "rate", "Packet rate" },
  { "tpwr_max_mw", "TX power max", " mW" }, { "lat", "Latitude" }, { "lon", "Longitude" },
  { "alt_max_m", "Altitude max", " m" }, { "speed_max_kmh", "Speed max", " km/h" },
  { "dist_max_m", "Distance max", " m" },
}

local match, fmt = string.match, string.format

local function shortDate(d)
  local _, mo, day = match(d or "", "^(%d+)-(%d+)-(%d+)$")
  if not day then return "--.--." end
  return day .. "." .. mo .. "."
end

local function longDate(d)
  local y, mo, day = match(d or "", "^(%d+)-(%d+)-(%d+)$")
  if not day then return "no date" end
  return day .. "." .. mo .. "." .. y
end

local function cleanName(s) return (string.gsub(tostring(s or ""), "[,\"\r\n]", " ")) end

local function today()
  local d = getDateTime()
  if not d or d.year < 2025 then return nil end
  return fmt("%04d-%02d-%02d", d.year, d.mon, d.day)
end

-- The shared reader for the current model, created on first use.
local function reader(ctx)
  local app = ctx.app
  local model = cleanName(app.session.model)
  local rd = app.logReader
  if rd and rd.model == model then return rd end
  rd = app.logreadMod.new(app.logstore.LOG, model, today(), app.logstore.NFIELDS)
  rd.start()                           -- fixes the file size: later rows are "fresh"
  rd.seen = app.store.appended
  app.logReader = rd
  return rd
end

-- ---------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------
local function buildList(ctx)
  local st = ctx.st
  local t = {
    K.label("tot1", 8, 2, 224, 18, "", C.text, SMLSIZE),
    K.label("tot2", 8, 21, 224, 18, "", C.dim, SMLSIZE),
    K.button("prev", 236, 0, 56, 44, "<", function() st.pending = "prev" end),
    K.button("next", 296, 0, 56, 44, ">", function() st.pending = "next" end),
    K.button("filter", 356, 0, 116, 44, "", function() st.pending = "filter" end),
    K.label("empty", 8, ROW_Y + 60, W - 16, 24, "", C.dim, 0, CENTER),
  }
  for i = 1, ROWS do
    local y = ROW_Y + (i - 1) * ROW_DY
    t[#t + 1] = K.button("row" .. i, 8, y, W - 16, ROW_H, "",
                         function() st.pending = "open"; st.pendingArg = i end)
    -- marker: grey, amber for a low pack, red after a crash (a line, so
    -- taps go through it to the row button)
    local my = K.TOP + y
    t[#t + 1] = K.line("m" .. i, { { 15, my + 10 }, { 15, my + ROW_H - 10 } }, C.line, 3)
    -- labels are not clickable: taps go through to the row button
    t[#t + 1] = K.label("a" .. i, 26, y + 3, 242, 20, "")
    t[#t + 1] = K.label("b" .. i, 272, y + 3, 190, 20, "", C.text, 0, RIGHT)
    t[#t + 1] = K.label("c" .. i, 26, y + 24, 242, 16, "", C.dim, SMLSIZE)
    t[#t + 1] = K.label("d" .. i, 272, y + 24, 190, 16, "", C.dim, SMLSIZE, RIGHT)
  end
  return t
end

local function fieldText(f, spec, row)
  local v = row[f[spec[1]] or 0]
  if v == nil or v == "" then return "-" end
  local unit = spec[3]
  if unit == "time" then return K.mmss(tonumber(v)) end
  return v .. (unit or "")
end

local function buildDetail(ctx)
  local st = ctx.st
  local app = ctx.app
  local rd = reader(ctx)
  local text = rd.row(st.detail) or ""
  local row = app.logreadMod.fields(text)
  local idx = {}
  for i, name in ipairs(app.logstore.COLUMNS) do idx[name] = i end
  local t = {
    K.button("back", 8, 0, 96, 44, "Back", function() st.pending = "back" end),
    K.label(nil, 116, 0, W - 124, 22, longDate(row[2]) .. "   " .. (row[3] or ""), C.text, BOLD),
    K.label(nil, 116, 22, W - 124, 20, row[4] or "", C.dim, SMLSIZE),
  }
  local y0, dy = 48, 15
  for col, list in ipairs({ DETAIL_L, DETAIL_R }) do
    local x = (col == 1) and 8 or 244
    for i, spec in ipairs(list) do
      local y = y0 + (i - 1) * dy
      t[#t + 1] = K.label(nil, x, y, 112, dy, spec[2], C.dim, SMLSIZE)
      t[#t + 1] = K.label(nil, x + 112, y, 116, dy, fieldText(idx, spec, row), C.text, SMLSIZE)
    end
  end
  return t
end

function S.build(ctx)
  if ctx.st.detail then return buildDetail(ctx) end
  ctx.st.shown = {}
  return buildList(ctx)
end

-- ---------------------------------------------------------------------------
-- Update
-- ---------------------------------------------------------------------------
local function packs(n) return n .. (n == 1 and " pack" or " packs") end

-- Every refresh while LOG is visible: read a little more of the file and
-- pick up rows logged since.
function S.work(ctx)
  local rd = reader(ctx)
  local store = ctx.app.store
  while rd.seen < store.appended do
    rd.seen = rd.seen + 1
    local e = store.recent[rd.seen]
    if e then rd.add(e.row, e.off) end
  end
  if not rd.done then rd.step(ctx.busy and S.CHUNKS_BUSY or S.CHUNKS) end
end

function S.update(ctx)
  local st, v = ctx.st, ctx.view
  if st.detail then return end
  local rd = reader(ctx)
  local mine = st.mine == true
  local n = rd.count(mine)
  local pages = math.max(1, (n + ROWS - 1) // ROWS)
  st.page = math.min(math.max(st.page or 1, 1), pages)

  local tot = mine and rd.mine or rd.all
  local doneTxt = rd.done and "" or fmt("   (reading %d %%)", rd.progress())
  if rd.today then
    K.text(v, "tot1", "Today: " .. packs(tot.tn) .. ", " .. K.mmss(tot.ts))
  else
    K.text(v, "tot1", "Today: clock not set")
  end
  K.text(v, "tot2", "All time: " .. packs(tot.n) .. ", " .. K.mmss(tot.s) .. doneTxt)
  K.text(v, "filter", mine and "This quad" or "All quads")
  K.color(v, "filter", mine and K.ACCENT or C.panel)

  local empty = ""
  if rd.err then empty = rd.err
  elseif n == 0 and rd.done then
    empty = mine and ("No packs logged for " .. rd.model .. " yet") or "No packs logged yet"
  elseif n == 0 then empty = "Reading the log..." end
  K.text(v, "empty", empty)

  local fieldsOf = ctx.app.logreadMod.fields
  for i = 1, ROWS do
    local off = rd.offset(mine, (st.page - 1) * ROWS + i)
    local has = off ~= nil
    K.show(v, "row" .. i, has)
    for _, k in ipairs({ "m", "a", "b", "c", "d" }) do K.show(v, k .. i, has) end
    if has and st.shown[i] ~= off then
      local text = rd.row(off)
      if text then
        st.shown[i] = off
        local f = fieldsOf(text)
        K.text(v, "a" .. i, shortDate(f[2]) .. "  " .. string.sub(f[3] or "", 1, 5))
        K.text(v, "b" .. i, K.mmss(tonumber(f[6])))
        K.text(v, "c" .. i, f[4] or "")
        local vmin = tonumber(f[10])
        local d = vmin and fmt("lowest %.2f V", vmin) or ""
        if f[22] and f[22] ~= "" then d = d .. "   " .. f[22] end
        K.text(v, "d" .. i, d)
        K.color(v, "d" .. i, (f[22] == "crash" or f[22] == "bad pack") and C.warn or C.dim)
        local _, crit = ctx.app.pack.thresholds(tonumber(f[5]), ctx.opts.CellWarn, ctx.opts.CellCrit)
        K.color(v, "m" .. i, (f[22] == "crash") and C.crit
                or ((f[22] == "bad pack" or (vmin and vmin < crit)) and C.warn or C.line))
      end
    elseif not has then
      st.shown[i] = nil
    end
  end
end

-- ---------------------------------------------------------------------------
-- Input
-- ---------------------------------------------------------------------------
function S.action(ctx, kind, arg)
  local st = ctx.st
  if kind == "prev" then st.page = (st.page or 1) - 1
  elseif kind == "next" then st.page = (st.page or 1) + 1
  elseif kind == "filter" then st.mine = not st.mine; st.page = 1
  elseif kind == "open" then
    local rd = reader(ctx)
    local off = rd.offset(st.mine == true, ((st.page or 1) - 1) * ROWS + arg)
    if off and rd.row(off) then
      st.detail = off
      return true                      -- rebuild
    end
  elseif kind == "back" then
    st.detail = nil
    return true
  end
  return false
end

-- RTN in the detail view goes back to the list.
function S.event(ctx, evt)
  if evt == EVT_VIRTUAL_EXIT and ctx.st.detail then
    return S.action(ctx, "back")
  end
  return false
end

return S
