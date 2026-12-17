-- The frame around the four screens: header (model, alert mode, radio battery, clock),
-- the screen itself, the tab bar, and input.
--
-- Input (docs/ARCHITECTURE.md, "Screens and input"):
--   * Touch and the wheel act on lvgl buttons: tap a button, or turn the
--     wheel to focus one and press ENTER. A button's press() runs inside
--     EdgeTX's event handling, outside refresh(): it only records what was
--     asked (st.pending / wgt.pendingTab), refresh() does it.
--   * PAGE> and <PAGE switch screens, TELE jumps to FLY, RTN goes back
--     (LOG detail view).
--   * Arming jumps to FLY from any screen (D27).
--
-- Building (docs/ARCHITECTURE.md, "LVGL rules"): every object is built at
-- the top level with lvgl.build(tree), never into a box with
-- lvgl.build(box, tree). In EdgeTX 2.12.6 an error inside the nested form
-- leaves the box as the parent of everything built later; once the box is
-- deleted, the UI froze (seen in the simulator). And lvgl.clear(box) drops
-- the callbacks of what is built into it in the same frame. So a screen
-- change clears everything with lvgl.clear(), which takes effect at once,
-- and builds the whole screen again (about 60 objects, 2,000-3,000
-- instructions, only when the screen changes).

local K = ...
local C = K.C
local Sh = {}

Sh.TABS = { "fly", "bat", "log", "gps" }
Sh.TITLES = { fly = "FLY", bat = "BAT", log = "LOG", gps = "GPS" }
Sh.UI_CS = 20                 -- labels change at most 5 times a second

local W, H = K.W, K.H
local MODE_X, MODE_W = 242, 74         -- alert mode in the header
local fmt = string.format

-- Is the widget shown on the whole screen (App mode or full screen)?
function Sh.zoneFull(wgt)
  local z = wgt.zone
  return z ~= nil and z.w >= W and z.h >= H
end

function Sh.isFullScreen()
  return lvgl.isFullScreen ~= nil and lvgl.isFullScreen() == true
end

-- "small", "view" (whole screen, not interactive) or "fs" (full screen:
-- touch and keys go to EdgeDeck). Objects behave differently in the two
-- (boxes built in full screen are clickable), so a change rebuilds.
function Sh.layoutOf(wgt)
  if Sh.isFullScreen() then return "fs" end
  if Sh.zoneFull(wgt) then return "view" end
  return "small"
end

local function hasGps(app)
  return app.sensors.snap.has ~= nil and app.sensors.snap.has.gps ~= nil
end

local function context(wgt, app, now)
  local tab = wgt.tab
  wgt.st[tab] = wgt.st[tab] or {}
  return { app = app, opts = wgt.options or {}, now = now, st = wgt.st[tab],
           view = wgt.view, tab = tab }
end

-- ---------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------
local function buildSmall(wgt)
  local z = wgt.zone
  wgt.view = K.newView(lvgl.build({
    K.label("note", 4, 4, z.w - 8, z.h - 8,
            "EdgeDeck needs the whole screen: use the App mode layout.", C.dim, SMLSIZE),
  }))
end

local function buildFatal(wgt, app)
  wgt.view = K.newView(lvgl.build({
    K.rect(nil, 0, 0, W, H, C.bg),
    K.label(nil, K.CORNER_W + 8, 12, W - K.CORNER_W - 20, 28, "EdgeDeck stopped", C.crit, BOLD),
    K.label(nil, 16, 56, W - 32, 120, tostring(app.fatal), C.text, SMLSIZE),
    K.label(nil, 16, 190, W - 32, 80,
            "Packs logged so far are safe in /LOGS/EdgeDeck/flights.csv.\n"
            .. "Select the model again (or restart the radio) to restart EdgeDeck.", C.dim, SMLSIZE),
  }))
end

local function buildScreen(wgt, app, interactive, now)
  local tree = {
    K.rect(nil, 0, 0, W, H, C.bg),
    -- EdgeTX's menu button covers the top-left corner until full screen
    K.label("model", K.CORNER_W + 8, 9, 180, 26, "", C.text, BOLD),
    -- the radio's own battery: a small battery symbol and its voltage
    K.label("tx", 336, 13, 48, 20, "", C.dim, SMLSIZE, RIGHT),
    K.rect("txBox", 322, 16, 26, 12, C.dim, false),
    K.rect("txNub", 348, 20, 2, 4, C.dim),
    K.rect("txFill", 324, 18, 2, 8, C.dim),
    K.label("clock", 392, 9, 80, 26, "", C.text, 0, RIGHT),
    K.rect(nil, 0, K.HEAD_H - 1, W, 1, C.line),
    K.rect(nil, 0, K.BOTTOM, W, 1, C.line),
  }
  -- the alert mode (D22): tap it for the next one
  if interactive then
    tree[#tree + 1] = K.button("mode", MODE_X, 0, MODE_W, K.HEAD_H - 2, "",
                               function() wgt.pendingMode = true end,
                               { color = C.bg, textColor = C.dim, font = SMLSIZE })
  else
    tree[#tree + 1] = K.label("mode", MODE_X, 13, MODE_W, 20, "", C.dim, SMLSIZE, CENTER)
  end
  -- the screen, in content coordinates (0, 0 = just below the header)
  local content = wgt.screens[wgt.tab].build(context(wgt, app, now))
  for _, node in ipairs(content) do
    if node.y then node.y = node.y + K.TOP end      -- lines have points instead
    tree[#tree + 1] = node
  end
  if interactive then
    local tw = W // #Sh.TABS
    for i, key in ipairs(Sh.TABS) do
      tree[#tree + 1] = K.button("tab_" .. key, (i - 1) * tw + 3, K.BOTTOM + 1, tw - 6, K.TAB_H - 1,
                                 Sh.TITLES[key], function() wgt.pendingTab = key end, { font = BOLD })
    end
  else
    -- Not full screen: keys and touch belong to EdgeTX. Show where we are.
    tree[#tree + 1] = K.label("where", 12, K.BOTTOM + 13, 120, 24, "", C.text, BOLD)
    tree[#tree + 1] = K.label(nil, 132, K.BOTTOM + 15, W - 144, 20,
                              "Hold ENTER to switch screens", C.dim, SMLSIZE)
  end
  wgt.view = K.newView(lvgl.build(tree))
end

local function build(wgt, app, now)
  lvgl.clear()
  wgt.view = nil
  wgt.layout = app.fatal and "fatal" or Sh.layoutOf(wgt)
  wgt.rebuild, wgt.uiAt = false, nil
  -- 0 is "no colour stored" (theme colour 0); a chosen black is not 0
  local accent = wgt.options and wgt.options.Accent
  K.ACCENT = (type(accent) == "number" and accent ~= 0) and accent or K.ACCENT_DEFAULT
  if wgt.layout == "fatal" then buildFatal(wgt, app)
  elseif wgt.layout == "small" then buildSmall(wgt)
  else buildScreen(wgt, app, wgt.layout == "fs", now) end
end

-- ---------------------------------------------------------------------------
-- Header and tabs
-- ---------------------------------------------------------------------------
local battWarn, battMin, battMax

-- The alert mode; anything but "sound" stands out a little, and alerts that
-- stopped after an error are red.
local function updateMode(wgt, app)
  local v, al = wgt.view, app.alerts
  K.text(v, "mode", al and app.alertsMod.LABELS[al.mode] or "NO ALERTS")
  local col = not al and C.crit or (al.mode == "sound" and C.dim or C.text)
  if wgt.layout == "fs" then K.prop(v, "mode", "textColor", col) else K.color(v, "mode", col) end
end

local function updateHeader(wgt, app)
  local v = wgt.view
  K.text(v, "model", app.session.model or "")
  updateMode(wgt, app)
  local tx = getValue("tx-voltage")
  if type(tx) == "number" and tx > 0 then
    if battWarn == nil then
      local g = getGeneralSettings and getGeneralSettings()
      battWarn = (g and tonumber(g.battWarn)) or 0
      battMin = (g and tonumber(g.battMin)) or 7.0
      battMax = (g and tonumber(g.battMax)) or 8.4
      if battMax <= battMin then battMin, battMax = 7.0, 8.4 end
      if battMax > 8.4 and battMin < 8.4 then battMax = 8.4 end   -- 2S LiPo: full
    end
    K.text(v, "tx", fmt("%.1f V", tx))
    local col = (tx < battWarn) and C.warn or C.dim
    K.color(v, "tx", col); K.color(v, "txBox", col); K.color(v, "txNub", col)
    K.fill(v, "txFill", (tx - battMin) / (battMax - battMin), 22, 2, col)
  end
  local d = getDateTime()
  K.text(v, "clock", fmt("%02d:%02d", d.hour, d.min))
  local gps = hasGps(app)
  -- an alert while another screen is open: the FLY tab shows it
  local top = app.alerts and app.alerts.top
  for _, key in ipairs(Sh.TABS) do
    local col = (key == wgt.tab) and K.ACCENT or C.panel
    if key == "fly" and top and key ~= wgt.tab then col = (top.level > 1) and C.crit or C.warn end
    K.color(v, "tab_" .. key, col)
  end
  K.prop(v, "tab_gps", "textColor", gps and C.text or C.dim)
  K.text(v, "where", Sh.TITLES[wgt.tab])
end

function Sh.switchTab(wgt, key)
  if wgt.tab == key then return end
  wgt.tab = key
  wgt.rebuild = true
end

-- PAGE keys: next / previous tab; GPS is skipped on quads without GPS.
local function cycle(wgt, app, dir)
  local n = #Sh.TABS
  local i = 1
  for j, key in ipairs(Sh.TABS) do if key == wgt.tab then i = j end end
  for _ = 1, n do
    i = (i - 1 + dir) % n + 1
    if Sh.TABS[i] ~= "gps" or hasGps(app) then break end
  end
  Sh.switchTab(wgt, Sh.TABS[i])
end

local function onEvent(wgt, app, now, event)
  if event == EVT_VIRTUAL_NEXT_PAGE then cycle(wgt, app, 1)
  elseif event == EVT_VIRTUAL_PREV_PAGE then cycle(wgt, app, -1)
  elseif event == EVT_TELEM_BREAK then Sh.switchTab(wgt, "fly")
  elseif wgt.view then
    local mod = wgt.screens[wgt.tab]
    if mod.event and mod.event(context(wgt, app, now), event) then wgt.rebuild = true end
  end
end

-- ---------------------------------------------------------------------------
-- Refresh
-- ---------------------------------------------------------------------------
function Sh.init(wgt, screens)
  wgt.screens = screens
  wgt.tab = wgt.tab or "fly"
  wgt.st = wgt.st or {}
end

function Sh.refresh(wgt, app, event)
  local now = getTime()
  local want = app.fatal and "fatal" or Sh.layoutOf(wgt)
  if wgt.layout ~= want then build(wgt, app, now) end
  if wgt.layout ~= "fs" and wgt.layout ~= "view" then return end

  -- input recorded since the last frame
  if event and event ~= 0 then onEvent(wgt, app, now, event) end
  if wgt.pendingTab then
    local key = wgt.pendingTab
    wgt.pendingTab = nil
    Sh.switchTab(wgt, key)
  end
  if wgt.pendingMode then
    wgt.pendingMode = nil
    if app.alerts then app.alerts.cycle(now) end
    wgt.uiAt = nil
  end
  local st = wgt.st[wgt.tab]
  if st and st.pending then
    local kind, arg = st.pending, st.pendingArg
    st.pending, st.pendingArg = nil, nil
    if wgt.screens[wgt.tab].action(context(wgt, app, now), kind, arg) then
      wgt.rebuild = true
    end
    wgt.uiAt = nil                      -- show the result at once
  end

  -- D27: arming jumps to FLY from any screen
  local pk = app.session.pk
  local armed = pk ~= nil and pk.armed
  if armed and not wgt.wasArmed then Sh.switchTab(wgt, "fly") end
  wgt.wasArmed = armed

  if wgt.rebuild then build(wgt, app, now) end
  local mod = wgt.screens[wgt.tab]
  local ctx = context(wgt, app, now)
  local due = not wgt.uiAt or now - wgt.uiAt >= Sh.UI_CS
  -- Background work (reading the log) does less in frames that already
  -- sample telemetry or update the labels, so no frame does everything.
  ctx.busy = due or app.lastTick == now
  if mod.work then mod.work(ctx) end
  if not due then return end
  wgt.uiAt = now
  updateHeader(wgt, app)
  if mod.update(ctx) then wgt.rebuild = true end
end

-- Force a rebuild at the next refresh (settings changed).
function Sh.invalidate(wgt)
  wgt.layout = nil
end

return Sh
