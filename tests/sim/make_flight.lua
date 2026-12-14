-- Writes tests/sim/flight_4s.csv: an EdgeTX-format telemetry log for the
-- Companion Telemetry Simulator (CRSF provider) and tests/replay.lua.
-- One row per second, one 4S pack (lua53 tests/sim/make_flight.lua <out.csv>):
--   rows   1-6   quad off (RQly 0)
--   rows   7-16  plugged in, disarmed (FM "ACRO*")
--   rows  17-76  armed, flying; LQ dips to 41, RSSI to -97, link lost rows 55-57
--   rows  77-86  disarmed on the ground
--   rows  87-120 unplugged (RQly 0) -> EdgeDeck should close the pack after 20 s
local out = assert(io.open(arg[1], "wb"))   -- LF line ends on every OS
out:write("Date,Time,1RSS(dB),2RSS(dB),RQly(%),RSNR(dB),ANT,RFMD,TPWR(mW),TRSS(dB),TQly(%),TSNR(dB),RxBt(V),Curr(A),Capa(mAh),Bat%(%),GSpd(kmh),Sats,FM\n")

local mah, ocv = 0, 16.64
local function row(i, t)
  local hh, mm, ss = 14, 0 + (i // 60), i % 60
  out:write(string.format("2026-12-14,%02d:%02d:%02d.000,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%.2f,%.2f,%d,%d,%.1f,%d,%s\n",
    hh, mm, ss, t.r1, t.r2, t.lq, t.snr, 0, 27, t.pw, t.trss, t.tq, 9,
    t.v, t.a, math.floor(mah + 0.5), t.pct, t.spd, t.sats, t.fm))
end

for i = 1, 120 do
  local t = { r1 = -120, r2 = -120, lq = 0, snr = 0, pw = 25, trss = -120, tq = 0,
              v = 0, a = 0, pct = 0, spd = 0, sats = 0, fm = "" }
  if i >= 7 and i <= 86 then
    local armed = i >= 17 and i <= 76
    local k = armed and (i - 17) / 59 or 0            -- 0..1 through the flight
    local far = math.sin(k * math.pi)                 -- out and back
    t.lq   = math.floor(100 - 59 * far ^ 3 + 0.5)
    t.r1   = math.floor(-38 - 59 * far + 0.5)
    t.r2   = t.r1 - 3
    t.snr  = math.floor(10 - 12 * far + 0.5)
    t.pw   = far > 0.7 and 250 or far > 0.3 and 100 or 25
    t.trss = t.r1 + 4
    t.tq   = t.lq
    t.sats = 12
    if armed then
      t.a   = 14 + 16 * math.abs(math.sin(i * 0.7))   -- 14..30 A
      mah   = mah + t.a * 1000 / 3600
      ocv   = 16.64 - 1.5 * mah / 1300
      t.v   = ocv - t.a * 0.032
      t.spd = 40 + 50 * far
      t.fm  = (i % 20 < 10) and "ACRO" or "ANGL"
    else
      t.a   = 0.4
      t.v   = ocv - 0.01
      t.fm  = "ACRO*"
    end
    t.pct = math.floor(100 * (1 - mah / 1300) + 0.5)
    if i >= 55 and i <= 57 then                       -- link lost for 3 s
      t.lq, t.tq, t.r1, t.r2, t.trss = 0, 0, -120, -120, -120
    end
  end
  row(i, t)
end
out:close()
print(string.format("wrote 120 rows, %.0f mAh used, end ocv %.2f V", mah, ocv))
