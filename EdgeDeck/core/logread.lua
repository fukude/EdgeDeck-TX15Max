-- Reading flights.csv for the LOG screen (D25), newest first, a little per
-- call, so no call ever comes near EdgeTX's instruction limit (bug B1).
--
-- The file is read backwards in 1 KB chunks. Every complete row adds its
-- byte offset to a compact index and its armed time to the totals (today
-- and all time, for all quads and for this quad). The screen reads only the
-- rows of the page it shows, by offset. Rows appended after the scan started
-- are added to the index directly (fresh rows, newest first). Because the
-- newest rows come first, the first page is ready after the first chunk;
-- only the totals wait for the whole file.
--
-- Cost: about 1,000 instructions per 1 KB chunk (ten rows). Memory: one
-- number per row, two for this quad's rows; 5,000 rows take about 160 KB in
-- 64-bit desktop Lua, so roughly 80 KB in the radio's 32-bit Lua.

local M = {}

M.CHUNK = 1024
M.MAX_LINE = 400          -- a row is ~150 bytes; longer text is damage
M.CACHE = 24              -- rows kept as text for the pages shown

local find, sub, match, gsub, byte = string.find, string.sub, string.match, string.gsub, string.byte

-- The 27 fields of a row (format 1); missing ones are "".
function M.fields(row)
  local t, n = {}, 0
  for v in string.gmatch(row .. ",", "([^,]*),") do n = n + 1; t[n] = v end
  return t
end

-- date, time, model, armed seconds of a well-formed row, or nil.
local function parse(row, nfields)
  local b = byte(row, 1)
  if b == nil or b < 48 or b > 57 then return nil end      -- header or junk
  local _, commas = gsub(row, ",", ",")
  if commas ~= nfields - 1 then return nil end
  local d, t, m, a = match(row, "^%d+,([^,]*),([^,]*),([^,]*),[^,]*,([^,]*),")
  return d, t, m, tonumber(a) or 0
end
M.parse = parse

-- path: flights.csv; model: this quad's model name; today: "YYYY-MM-DD"
-- (nil if the clock is unset); nfields: columns in the current format.
function M.new(path, model, today, nfields)
  local self = {
    path = path, model = model or "", today = today, nf = nfields or 27,
    pos = nil, size = 0, carry = "", done = false, err = nil,
    off = {}, mineK = {},                 -- scanned rows, newest first
    freshOff = {}, freshMine = {},        -- rows added later, oldest first
    all = { n = 0, s = 0, tn = 0, ts = 0 },
    mine = { n = 0, s = 0, tn = 0, ts = 0 },
    cache = {}, cached = 0,
  }

  local function tally(d, m, a)
    local all, mine, isToday = self.all, self.mine, (self.today ~= nil and d == self.today)
    all.n, all.s = all.n + 1, all.s + a
    if isToday then all.tn, all.ts = all.tn + 1, all.ts + a end
    if m == self.model then
      mine.n, mine.s = mine.n + 1, mine.s + a
      if isToday then mine.tn, mine.ts = mine.tn + 1, mine.ts + a end
      return true
    end
    return false
  end

  local function line(o, s)
    if #s > M.MAX_LINE then return end
    local d, _, m, a = parse(s, self.nf)
    if not d then return end
    local k = #self.off + 1
    self.off[k] = o
    if tally(d, m, a) then self.mineK[#self.mineK + 1] = k end
  end

  -- Fix the end of the scan at the current file size; rows appended later
  -- come in through add().
  function self.start()
    if self.pos ~= nil then return end
    local st = fstat(self.path)
    self.size = (st and st.size) or 0
    self.pos = self.size
  end

  -- Read up to `chunks` chunks (backwards). Returns true when finished.
  function self.step(chunks)
    if self.done then return true end
    self.start()
    if self.pos <= 0 then self.done = true; return true end
    local f = io.open(self.path, "r")
    if not f then self.err = "Cannot read flights.csv"; self.done = true; return true end
    for _ = 1, chunks do
      local pos = self.pos
      if pos <= 0 then break end
      local from = pos - M.CHUNK
      if from < 0 then from = 0 end
      io.seek(f, from)
      local data = io.read(f, pos - from)
      if type(data) ~= "string" or #data == 0 then self.err = "Cannot read flights.csv"; break end
      local text = data .. self.carry
      -- newline positions, then the complete lines from the end backwards
      local nls, n = {}, 0
      local p = find(text, "\n", 1, true)
      while p do n = n + 1; nls[n] = p; p = find(text, "\n", p + 1, true) end
      local stop = #text
      for j = n, 1, -1 do
        local q = nls[j]
        if stop > q then line(from + q, sub(text, q + 1, stop)) end
        stop = q - 1
      end
      local head = sub(text, 1, stop)         -- before the first newline
      if from == 0 then
        if #head > 0 then line(0, head) end
        self.carry = ""
      elseif #head > M.MAX_LINE then
        self.carry = ""                         -- no newline for too long: skip
      else
        self.carry = head
      end
      self.pos = from
    end
    io.close(f)
    if self.err or self.pos <= 0 then self.done = true end
    return self.done
  end

  -- A row appended while EdgeDeck runs (logstore.recent). Rows that were
  -- already in the file when the scan started are found by the scan.
  function self.add(row, offset)
    if self.pos == nil or offset < self.size then return end
    local d, _, m, a = parse(row, self.nf)
    if not d then return end
    self.freshOff[#self.freshOff + 1] = offset
    if tally(d, m, a) then self.freshMine[#self.freshMine + 1] = offset end
    self.cache[offset] = row
  end

  function self.count(onlyMine)
    if onlyMine then return #self.freshMine + #self.mineK end
    return #self.freshOff + #self.off
  end

  -- Byte offset of the i-th newest row (1 = newest).
  function self.offset(onlyMine, i)
    if onlyMine then
      local nf = #self.freshMine
      if i <= nf then return self.freshMine[nf - i + 1] end
      local k = self.mineK[i - nf]
      return k and self.off[k]
    end
    local nf = #self.freshOff
    if i <= nf then return self.freshOff[nf - i + 1] end
    return self.off[i - nf]
  end

  -- The row text at a byte offset (cached).
  function self.row(offset)
    if offset == nil then return nil end
    local r = self.cache[offset]
    if r then return r end
    local f = io.open(self.path, "r")
    if not f then return nil end
    io.seek(f, offset)
    local data = io.read(f, M.MAX_LINE)
    io.close(f)
    if type(data) ~= "string" then return nil end
    local e = find(data, "\n", 1, true)
    r = e and sub(data, 1, e - 1) or data
    if self.cached >= M.CACHE then self.cache, self.cached = {}, 0 end
    self.cache[offset], self.cached = r, self.cached + 1
    return r
  end

  function self.progress()
    if self.done or not self.size or self.size == 0 then return 100 end
    return math.floor(100 * (self.size - (self.pos or self.size)) / self.size)
  end

  return self
end

return M
