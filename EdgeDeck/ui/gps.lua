-- GPS screen (D26), for quads with a GPS sensor: satellites, altitude, speed,
-- distance from home, the last known position with its age, and a QR code
-- of that position that opens in a phone's map app (to find a crashed quad).
--
-- The last position is kept on the SD card (core/gpsstore.lua), so it is
-- still here after a lost link or a radio restart in the field. LVGL cannot
-- change a QR code after it is built: the QR is built when the screen opens
-- and again with "Update QR".

local K = ...
local C = K.C
local S = {}

local W = K.W
local QR_X, QR_Y, QR_W = 296, 12, 168      -- the code itself
local fmt = string.format

-- Google Maps link: opens in the map app on Android and iOS.
function S.url(lat, lon)
  return fmt("https://maps.google.com/?q=%.6f,%.6f", lat, lon)
end

local function cell(t, key, label, x, y)
  t[#t + 1] = K.label(nil, x, y, 128, 16, label, C.dim, SMLSIZE)
  t[#t + 1] = K.label(key, x, y + 16, 128, 28, "-", C.text, MIDSIZE)
end

function S.build(ctx)
  local st, gps = ctx.st, ctx.app.gps
  local t = {}
  cell(t, "sats", "SATELLITES", 8, 0)
  cell(t, "alt", "ALTITUDE", 144, 0)
  cell(t, "spd", "SPEED", 8, 48)
  cell(t, "home", "FROM HOME", 144, 48)
  t[#t + 1] = K.label(nil, 8, 98, 264, 16, "LAST POSITION", C.dim, SMLSIZE)
  t[#t + 1] = K.label("pos", 8, 114, 264, 22, "-")
  t[#t + 1] = K.label("age", 8, 138, 264, 36, "", C.dim, SMLSIZE)
  t[#t + 1] = K.button("upd", 8, 180, 264, 46, "Update QR", function() st.pending = "qr" end)

  st.qrLat, st.qrLon = gps and gps.lat, gps and gps.lon
  if st.qrLat then
    -- white quiet zone around the code: phones need it to find the code
    t[#t + 1] = K.rect(nil, QR_X - 10, QR_Y - 10, QR_W + 20, QR_W + 20, C.white)
    t[#t + 1] = { type = "qrcode", x = QR_X, y = QR_Y, w = QR_W,
                  data = S.url(st.qrLat, st.qrLon), color = C.black, bgColor = C.white }
    if gps.at then
      local d = getDateTime()
      local s = (d.hour * 3600 + d.min * 60 + d.sec - (ctx.now - gps.at) // 100) % 86400
      st.qrStamp = fmt("position at %02d:%02d:%02d", s // 3600, (s // 60) % 60, s % 60)
    else
      st.qrStamp = "saved " .. (gps.stamp or "")
    end
    t[#t + 1] = K.label(nil, QR_X - 10, QR_Y + QR_W + 14, QR_W + 20, 18,
                        "QR: " .. st.qrStamp, C.dim, SMLSIZE, CENTER)
  else
    t[#t + 1] = K.rect(nil, QR_X - 10, QR_Y - 10, QR_W + 20, QR_W + 20, C.panel)
    t[#t + 1] = K.label(nil, QR_X - 4, QR_Y + 60, QR_W + 8, 48,
                        "No position yet", C.dim, 0, CENTER)
  end
  return t
end

local function ago(cs)
  local s = cs // 100
  if s < 3 then return "now" end
  if s < 120 then return s .. " s ago" end
  if s < 7200 then return (s // 60) .. " min ago" end
  return (s // 3600) .. " h ago"
end

-- Returns true when the screen should be rebuilt: a first position arrived
-- and the quad is not armed (no rebuild while armed unless the pilot asks).
function S.update(ctx)
  local v, app, now = ctx.view, ctx.app, ctx.now
  local snap, gps, s = app.sensors.snap, app.gps, app.session
  local sats = snap.sats
  K.text(v, "sats", K.i0(sats))
  K.color(v, "sats", K.num(sats) and ((sats >= 8) and C.text or C.warn) or C.dim)
  K.text(v, "alt", K.num(snap.galt) and (K.i0(snap.galt) .. " m") or "-")
  K.text(v, "spd", K.num(snap.gspd) and (K.i0(snap.gspd) .. " km/h") or "-")

  local lat, lon = gps and gps.lat, gps and gps.lon
  local home = app.home
  if lat and home then
    K.text(v, "home", K.i0(app.sessionMod.distance(home.lat, home.lon, lat, lon)) .. " m")
  else
    K.text(v, "home", "-")
  end
  if lat then
    K.text(v, "pos", fmt("%.6f, %.6f", lat, lon))
    local age
    if gps.at then
      age = ago(now - gps.at)
      if not snap.lat then age = "last seen " .. age .. " (no GPS now)" end
    else
      age = "from the SD card, " .. (gps.stamp or "")
    end
    K.text(v, "age", age)
    K.color(v, "age", (gps.at and snap.lat) and C.dim or C.warn)
  else
    K.text(v, "pos", "-")
    K.text(v, "age", snap.up and "Waiting for a GPS fix" or "No position saved for this model")
    K.color(v, "age", C.dim)
  end
  local pk = s.pk
  return lat ~= nil and ctx.st.qrLat == nil and not (pk and pk.armed)
end

function S.action(ctx, kind)
  if kind == "qr" then return true end   -- rebuild with the newest position
  return false
end

return S
