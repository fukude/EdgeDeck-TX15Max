-- Voltage trace of the current pack: V/cell once a second while armed, drawn
-- as one thin line on FLY and BAT.
--
-- It always covers the whole pack in at most N points: when the list is
-- full, neighbours are averaged and each point then stands for twice the
-- time. The point tables are created once and reused, so a running trace
-- makes no garbage, and EdgeTX keeps one array of fixed length per line.
--
-- Only for the screens: nothing here is logged, and main.lua calls it in its
-- own pcall, so an error here can never stop logging.

local M = {}

M.N = 48
local SAMPLE_CS = 100

function M.new()
  local self = { v = {}, n = 0, rev = 0, pk = nil }
  local every, acc, cnt, lastAt = 1, 0, 0, nil

  function self.reset(pk)
    self.pk, self.n, self.rev = pk, 0, self.rev + 1
    every, acc, cnt, lastAt = 1, 0, 0, nil
  end

  -- Called after every telemetry sample.
  function self.push(pk, vc, armed, now)
    if pk ~= self.pk then self.reset(pk) end
    if not pk or not armed or type(vc) ~= "number" then return end
    if lastAt and now - lastAt < SAMPLE_CS then return end
    lastAt = now
    acc, cnt = acc + vc, cnt + 1
    if cnt < every then return end
    local v = self.v
    if self.n >= M.N then
      for i = 1, M.N // 2 do v[i] = (v[2 * i - 1] + v[2 * i]) / 2 end
      self.n = M.N // 2
      every = every * 2
      if cnt < every then self.rev = self.rev + 1; return end
    end
    self.n = self.n + 1
    v[self.n] = acc / cnt
    acc, cnt = 0, 0
    self.rev = self.rev + 1
  end

  -- Fill pts (M.N points, see M.points) for a box on the screen. The bottom
  -- edge is the critical voltage, the top edge a full pack: the line
  -- touching the bottom means land now. Returns the last point.
  function self.draw(pts, x, y, w, h, lo, hi)
    local n, v = self.n, self.v
    local px, py = x, y
    for i = 1, M.N do
      if i <= n then
        local f = (v[i] - lo) / (hi - lo)
        if f < 0 then f = 0 elseif f > 1 then f = 1 end
        px = x + ((n > 1) and (i - 1) * w // (n - 1) or 0)
        py = y + h - math.floor(f * h + 0.5)
      end
      local p = pts[i]
      p[1], p[2] = px, py
    end
    return px, py
  end

  return self
end

-- The reusable point list of one line object.
function M.points(x, y)
  local t = {}
  for i = 1, M.N do t[i] = { x, y } end
  return t
end

return M
