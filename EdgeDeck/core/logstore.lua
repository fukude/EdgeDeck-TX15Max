-- Flight log on the SD card (D6, D7, D16).
--
--   /LOGS/EdgeDeck/flights.csv   header row, then one row per pack. Only ever
--                                opened with "a" (append). Never rewritten.
--   /LOGS/EdgeDeck/current.csv   checkpoint: the open pack's row so far.
--   /LOGS/EdgeDeck/current.tmp   checkpoint being written.
--
-- A checkpoint is written to current.tmp, then current.csv is deleted and
-- current.tmp renamed (FatFs rename refuses to overwrite). Whenever the power
-- is cut, at least one of the two files holds a complete row; recovery uses
-- current.tmp if it is complete, else current.csv.
--
-- A row is identified by date, time and model (fields 2-4). Before appending,
-- the last 2 KB of flights.csv are searched for that identity, so a power cut
-- between "append row" and "delete checkpoint" never duplicates a row. The
-- cost of an append does not depend on the size of flights.csv.

local M = {}

M.DIR = "/LOGS/EdgeDeck"
M.LOG = M.DIR .. "/flights.csv"
M.CUR = M.DIR .. "/current.csv"
M.TMP = M.DIR .. "/current.tmp"

-- New columns only ever go at the end (D14). Bump fmt when the meaning of an
-- existing column changes.
M.FMT = "1"
M.COLUMNS = {
  "fmt", "date", "time", "model", "cells", "armed_s", "arms", "mah",
  "vcell_start", "vcell_min", "vcell_end", "amps_max", "amps_avg",
  "lq_min_pct", "rssi_min_dbm", "margin_min_db", "link_drops", "failsafes",
  "rate", "tpwr_max_mw", "pack", "note", "lat", "lon", "alt_max_m",
  "speed_max_kmh", "dist_max_m",
}
M.HEADER = table.concat(M.COLUMNS, ",")
M.NFIELDS = #M.COLUMNS
M.TAIL = 2048
M.RECENT = 16

local FR_OK = 0

-- ",date,time,model," of a row, used to find it again.
function M.identity(row)
  local date, time, model = string.match(row, "^[^,]*,([^,]*),([^,]*),([^,]*),")
  if not date then return nil end
  return "," .. date .. "," .. time .. "," .. model .. ","
end

-- A complete checkpoint: exactly one line, newline-terminated, all fields.
function M.valid(text)
  if type(text) ~= "string" or string.sub(text, -1) ~= "\n" then return false end
  local _, commas = string.gsub(text, ",", ",")
  local _, lines = string.gsub(text, "\n", "\n")
  return lines == 1 and commas == M.NFIELDS - 1
end

function M.new()
  local self = { FMT = M.FMT, err = nil, appended = 0, recovered = 0, dirReady = false,
                 recent = {} }   -- [n] = { row, off } of the last M.RECENT appends

  local function fail(msg)
    self.err = msg
    return false
  end

  local function readSmall(path, limit)
    local st = fstat(path)
    if not st or not st.size or st.size == 0 then return nil end
    local f = io.open(path, "r")
    if not f then return nil end
    local s = io.read(f, math.min(st.size, limit or 1024))
    io.close(f)
    return s
  end

  function self.ensureDir()
    if self.dirReady then return true end
    if not fstat(M.DIR) then
      if not fstat("/LOGS") then mkdir("/LOGS") end
      mkdir(M.DIR)
      if not fstat(M.DIR) then return fail("Cannot create " .. M.DIR) end
    end
    self.dirReady = true
    return true
  end

  -- Append one row (without newline). Returns true, or false with self.err.
  function self.append(row)
    if not self.ensureDir() then return false end
    local st = fstat(M.LOG)
    local size = (st and st.size) or 0
    local prefix = ""
    if size == 0 then
      prefix = M.HEADER .. "\n"
    else
      local f = io.open(M.LOG, "r")
      if not f then return fail("Cannot read flights.csv") end
      local from = (size > M.TAIL) and (size - M.TAIL) or 0
      io.seek(f, from)
      local tail = io.read(f, size - from)
      io.close(f)
      local id = M.identity(row)
      if id then
        local pattern = "\n%d+" .. string.gsub(id, "%p", "%%%0")
        if string.find(tail, pattern) then
          return true   -- already there (power cut after the last append)
        end
      end
      if string.sub(tail, -1) ~= "\n" then prefix = "\n" end   -- cut-off line
    end
    local f = io.open(M.LOG, "a")
    if not f then return fail("Cannot open flights.csv") end
    local ok = io.write(f, prefix, row, "\n")
    io.close(f)
    if not ok then return fail("Cannot write flights.csv") end
    self.appended = self.appended + 1
    -- The LOG screen picks new rows up from here, by their number.
    self.recent[self.appended] = { row = row, off = size + #prefix }
    self.recent[self.appended - M.RECENT] = nil
    self.err = nil
    return true
  end

  function self.checkpoint(row)
    if not self.ensureDir() then return false end
    local f = io.open(M.TMP, "w")
    if not f then return fail("Cannot write checkpoint") end
    local ok = io.write(f, row, "\n")
    io.close(f)
    if not ok then return fail("Cannot write checkpoint") end
    del(M.CUR)
    if rename(M.TMP, M.CUR) ~= FR_OK then return fail("Cannot rename checkpoint") end
    return true
  end

  function self.clearCheckpoint()
    del(M.CUR)
    del(M.TMP)
  end

  -- At start-up: a checkpoint left behind means the radio was switched off
  -- (or EdgeDeck reloaded) before its pack ended. Append it, then remove it.
  -- Returns the recovered row or nil.
  function self.recover()
    local text = readSmall(M.TMP)
    if not M.valid(text) then text = readSmall(M.CUR) end
    if not M.valid(text) then
      if text ~= nil or fstat(M.TMP) then self.clearCheckpoint() end
      return nil
    end
    local row = string.sub(text, 1, -2)
    if not self.append(row) then return nil end   -- keep it for next time
    self.clearCheckpoint()
    self.recovered = self.recovered + 1
    return row
  end

  return self
end

return M
