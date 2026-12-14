-- ELRS link: packet rate names and receiver sensitivity by RFMD value.
--
-- ELRS sends the air rate as the CRSF link-statistics "RF mode" byte, which
-- EdgeTX shows as the RFMD sensor. ExpressLRS 3.x and 4.x number the rates
-- differently (src/include/common.h, enum expresslrs_RFrates_e):
--
--   * 4.x: 0-11 for 900 MHz, 20-36 for 2.4 GHz, 100-101 for dual band.
--   * 3.x: 0-19 shared by both bands.
--
-- Values below 20 are read as 3.x. The TX15 Max's internal module is 2.4 GHz,
-- where 4.x never sends a value below 20; a 900 MHz external module on 4.x
-- would be misnamed (documented limitation).
--
-- Sensitivity is the receiver's expected minimum signal in dBm for that rate
-- (RXsensitivity in src/src/common.cpp, ExpressLRS_AirRateRFperf). The signal
-- margin is RSSI minus sensitivity: how many dB are left before the link
-- fails. For 3.x rates that exist on both bands the 2.4 GHz value is used.
-- Rates the firmware defines but no radio chip offers have no sensitivity,
-- so no margin is shown for them.

local M = {}

-- [RFMD] = { name, sensitivity dBm or false }
local V4 = {
  [20] = { "25Hz", false },        [21] = { "50Hz", -115 },
  [22] = { "100Hz", false },       [23] = { "100Hz Full", -112 },
  [24] = { "150Hz", -112 },        [25] = { "200Hz", false },
  [26] = { "200Hz Full", false },  [27] = { "250Hz", -108 },
  [28] = { "333Hz Full", -105 },   [29] = { "500Hz", -105 },
  [30] = { "D250", -104 },         [31] = { "D500", -104 },
  [32] = { "F500", -104 },         [33] = { "F1000", -104 },
  [34] = { "DK250", -103 },        [35] = { "DK500", -103 },
  [36] = { "K1000", -103 },
  [100] = { "X100 Full", -112 },   [101] = { "X150", -112 },
}

local V3 = {
  [0] = { "4Hz", false },          [1] = { "25Hz", -123 },
  [2] = { "50Hz", -115 },          [3] = { "100Hz", -117 },
  [4] = { "100Hz Full", -112 },    [5] = { "150Hz", -112 },
  [6] = { "200Hz", -112 },         [7] = { "250Hz", -108 },
  [8] = { "333Hz Full", -105 },    [9] = { "500Hz", -105 },
  [10] = { "D250", -104 },         [11] = { "D500", -104 },
  [12] = { "F500", -104 },         [13] = { "F1000", -104 },
  [14] = { "D50", -112 },          [15] = { "200Hz Full", -111 },
  [16] = { "DK500", -103 },        [17] = { "K1000", -103 },
  [18] = { "K1000", -101 },        [19] = { "K1000 Full", -101 },
}

-- Returns name, sensitivity (dBm or nil). Unknown values get a neutral name.
function M.rate(rfmd)
  if type(rfmd) ~= "number" then return nil, nil end
  rfmd = math.floor(rfmd + 0.5)
  local e = (rfmd < 20) and V3[rfmd] or V4[rfmd]
  if not e then return "RFMD " .. rfmd, nil end
  return e[1], e[2] or nil
end

-- Best RSSI of the two antennas, in dBm (negative), or nil when neither has a
-- reading. Receivers that send RSSI as a positive number are normalised.
function M.bestRssi(r1, r2)
  local best
  if type(r1) == "number" and r1 ~= 0 then
    if r1 > 0 then r1 = -r1 end
    best = r1
  end
  if type(r2) == "number" and r2 ~= 0 then
    if r2 > 0 then r2 = -r2 end
    if best == nil or r2 > best then best = r2 end
  end
  return best
end

-- Signal margin in dB above the receiver's limit, or nil when unknown.
function M.margin(rssi, sens)
  if rssi == nil or sens == nil then return nil end
  return rssi - sens
end

return M
