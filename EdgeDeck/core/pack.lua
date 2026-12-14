-- Battery pack helpers: cell count, voltage averaging, alert thresholds.
--
-- Cell count (D11): the smallest count whose per-cell voltage is at most
-- 4.40 V, which covers fully charged LiHV (4.35 V) plus sensor tolerance.
-- It is decided once per pack, while the pack is at rest after connecting,
-- and then locked. A model's Cells setting overrides it.
--
-- The one unavoidable ambiguity: a pack connected already nearly empty can
-- read as one cell fewer (a 4S at 3.3 V/cell = 13.2 V is also a full 3S).
-- Packs are normally connected charged; the Cells setting fixes the rest.

local M = {}

M.CELL_MAX = 4.40     -- V per cell, LiHV full plus tolerance
M.NO_PACK_V = 2.8     -- below this: USB power or no voltage sensor
M.AVG_N = 10          -- samples in the 2 s average (one per 200 ms tick)

function M.cells(v, override)
  if type(override) == "number" and override > 0 then return override end
  if type(v) ~= "number" or v < M.NO_PACK_V then return nil end
  for n = 1, 12 do
    if v / n <= M.CELL_MAX then return n end
  end
  return nil
end

-- Moving average over the last AVG_N samples (D12: 2 s, so punch-out sag
-- does not trip alarms).
function M.newAvg()
  local a = { buf = {}, i = 0, n = 0, sum = 0 }
  function a.push(v)
    local i = a.i % M.AVG_N + 1
    local old = a.buf[i]
    if old then a.sum = a.sum - old else a.n = a.n + 1 end
    a.buf[i] = v
    a.sum = a.sum + v
    a.i = i
  end
  function a.value()
    if a.n == 0 then return nil end
    return a.sum / a.n
  end
  function a.full() return a.n >= M.AVG_N end
  function a.reset()
    a.buf, a.i, a.n, a.sum = {}, 0, 0, 0
  end
  return a
end

-- Per-cell warning and critical voltages (D12). Options are in centivolts;
-- 0 means the default for the cell count.
function M.thresholds(cells, warnCv, critCv)
  local w, c
  if cells == 1 then w, c = 3.3, 3.1 else w, c = 3.5, 3.3 end
  if type(warnCv) == "number" and warnCv > 0 then w = warnCv / 100 end
  if type(critCv) == "number" and critCv > 0 then c = critCv / 100 end
  return w, c
end

return M
