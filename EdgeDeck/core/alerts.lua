-- Alerts (D13, D22, D29, D30, D49): low pack, weak link, low signal margin.
--
-- Stepped once per tick (200 ms) after the session. Only while armed with the
-- link up: the bench stays quiet, and a lost link is EdgeTX's own alarm.
--
-- Levels: 0 = fine, 1 = warning, 2 = critical.
--   * A level must hold before it counts. Pack voltage is already a 2 s
--     average; link values must stay bad for 0.8 s.
--   * It ends only when the value is clearly better (hysteresis) for 3 s, so a
--     value hovering around a threshold is one alert, not twenty.
--   * Sound and vibration repeat every 15 s (warning) or 5 s (critical). LQ and
--     signal margin usually fall together, so they share one voice: "link".
--
-- Modes, the same for every quad and kept across restarts:
--   sound    vibration and tones (and spoken numbers with the Voice setting)
--   vibrate  vibration only
--   visual   screen only
-- In every mode an alert keeps the screen lit.
--
-- The radio calls used here only queue a sound or a vibration. One small file
-- is written 2 s after the pilot changed the mode, never otherwise.

local M = {}

M.MODES = { "sound", "vibrate", "visual" }
M.LABELS = { sound = "SOUND", vibrate = "VIBRATE", visual = "VISUAL" }
M.FILE = "alertmode.txt"

M.REPEAT_CS = { 1500, 500 }    -- by level
M.GAP_CS = 200                 -- between the pack's and the link's signal
M.CLEAR_CS = 300               -- clearly better for this long: alert over
M.SNOOZE_CS = 3000
M.SAVE_CS = 200

-- In order of importance. `hold`: how long a value must be bad. `hyst`: how far
-- above the threshold it must rise again.
M.KINDS = {
  { key = "volt",   group = "pack", hold = 0,  hyst = 0.05 },
  { key = "lq",     group = "link", hold = 80, hyst = 5 },
  { key = "margin", group = "link", hold = 80, hyst = 2 },
}

-- EdgeTX counts a vibration's length in 10 ms and its pause in 5 ms
-- (radio/src/haptic.h), whatever its documentation says. Its queue holds
-- three more after the one that is running.
local function vibrate(level)
  if level == 1 then
    playHaptic(45, 0)
  else
    for _ = 1, 3 do playHaptic(20, 24) end
  end
end

-- Told apart without looking: the pack falls in pitch, the link is short pips.
local function tones(group, level)
  if group == "pack" then
    for _ = 1, level do
      playTone(1800, 140, 30)
      playTone(1100, 240, 80)
    end
  else
    for _ = 1, level * 2 do playTone(2400, 70, 60) end
  end
end

local function levelOf(x, warn, crit)
  if x < crit then return 2 end
  if x < warn then return 1 end
  return 0
end

-- deps: pack (core/pack.lua), dir (log folder), ensureDir() from logstore
function M.new(deps)
  local self = {
    mode = "sound",
    top = nil,                 -- most important alert not snoozed, or nil
    active = {},               -- [key] = alert state, also while snoozed
    live = false,              -- armed with the link up
  }
  local path = deps.dir .. "/" .. M.FILE
  local groups = { pack = { name = "pack", at = {} }, link = { name = "link", at = {} } }
  local lastSignal, saveAt, switchWas

  for _, k in ipairs(M.KINDS) do self.active[k.key] = { key = k.key, level = 0 } end

  local function clear()
    for _, a in pairs(self.active) do
      a.level, a.value, a.riseAt, a.fallAt = 0, nil, nil, nil
      a.snoozeTo, a.snoozeLevel = nil, nil
    end
    for _, g in pairs(groups) do g.at = {} end
    lastSignal, self.top = nil, nil
  end

  -- ---- mode ---------------------------------------------------------------
  function self.load()
    local st = fstat(path)
    if not st or not st.size or st.size == 0 then return end
    local f = io.open(path, "r")
    if not f then return end
    local s = io.read(f, math.min(st.size, 20))
    io.close(f)
    s = type(s) == "string" and string.match(s, "^(%a+)") or nil
    if s and M.LABELS[s] then self.mode = s end       -- anything else: sound
  end

  function self.cycle(now)
    for i, m in ipairs(M.MODES) do
      if m == self.mode then self.mode = M.MODES[i % #M.MODES + 1]; break end
    end
    saveAt = now + M.SAVE_CS
    if self.mode == "sound" then playTone(1800, 60, 0)      -- what it now does
    elseif self.mode == "vibrate" then playHaptic(15, 0) end
  end

  -- Best effort: without the file the next start is in "sound".
  local function save()
    saveAt = nil
    if not deps.ensureDir() then return end
    local f = io.open(path, "w")
    if not f then return end
    io.write(f, self.mode .. "\n")
    io.close(f)
  end

  -- ---- one value ----------------------------------------------------------
  local function follow(a, kind, x, warn, crit, now)
    if x == nil then return end            -- no reading: keep the state
    a.value = x
    local raw = levelOf(x, warn, crit)
    if raw > a.level then
      a.fallAt = nil
      if not a.riseAt then a.riseAt, a.rise = now, raw
      elseif raw < a.rise then a.rise = raw end
      if now - a.riseAt >= kind.hold then a.level, a.riseAt = a.rise, nil end
    else
      a.riseAt = nil
      local eased = levelOf(x - kind.hyst, warn, crit)
      if eased < a.level then
        a.fallAt = a.fallAt or now
        if now - a.fallAt >= M.CLEAR_CS then a.level, a.fallAt = eased, nil end
      else
        a.fallAt = nil
      end
    end
  end

  -- A snooze covers the level it was given for: getting worse breaks it.
  local function snoozed(a, now)
    return a.snoozeTo ~= nil and now < a.snoozeTo and a.level <= a.snoozeLevel
  end

  -- The pilot tapped the banner.
  function self.snooze(now)
    local a = self.top
    if not a then return end
    a.snoozeTo, a.snoozeLevel = now + M.SNOOZE_CS, a.level
    self.top = nil
  end

  -- ---- sound and vibration ------------------------------------------------
  local function speak(a)
    if a.key == "volt" then playNumber(math.floor(a.value * 10 + 0.5), UNIT_VOLTS, PREC1)
    elseif a.key == "lq" then playNumber(math.floor(a.value + 0.5), UNIT_PERCENT)
    else playNumber(math.floor(a.value + 0.5), UNIT_DB) end
  end

  -- g.at[level] = the last signal of at least that level, so a value moving
  -- between warning and critical does not restart the rhythm.
  local function signal(g, a, voice, now)
    for l = 1, a.level do g.at[l] = now end
    lastSignal = now
    if self.mode == "visual" then return end
    vibrate(a.level)
    if self.mode ~= "sound" then return end
    tones(g.name, a.level)
    if voice then speak(a) end
  end

  -- ---- every tick ---------------------------------------------------------
  function self.step(session, snap, opts, now)
    if saveAt and now >= saveAt then save() end
    local sw = tonumber(opts.ModeSwitch) or 0
    if sw ~= 0 then
      local on = getSwitchValue(sw) == true
      if on and switchWas == false then self.cycle(now) end
      switchWas = on
    else
      switchWas = nil
    end

    local pk = session.pk
    if not (session.linkUp and pk and pk.armed and not pk.suspended) then
      if self.live then self.live = false; clear() end
      return
    end
    self.live = true

    local act = self.active
    local vw, vc = deps.pack.thresholds(pk.cells, opts.CellWarn, opts.CellCrit)
    follow(act.volt, M.KINDS[1], session.vcell, vw, vc, now)
    follow(act.lq, M.KINDS[2], snap.lq, opts.LQWarn or 0, opts.LQCrit or 0, now)
    follow(act.margin, M.KINDS[3], session.margin, opts.MarginWarn or 0, opts.MarginCrit or 0, now)

    local top, pack, link
    for _, k in ipairs(M.KINDS) do
      local a = act[k.key]
      if a.level > 0 and not snoozed(a, now) then
        if not top or a.level > top.level then top = a end
        if k.group == "pack" then pack = a
        elseif not link or a.level > link.level then link = a end
      end
    end
    self.top = top
    -- A dimmed screen would hide the banner, and the first touch would only
    -- wake it. EdgeTX keeps the screen dark if the pilot set it to "off".
    if top and lcd.resetBacklightTimeout then lcd.resetBacklightTimeout() end
    if not top or (lastSignal and now - lastSignal < M.GAP_CS) then return end
    -- one signal per tick, the more important group first
    local voice = opts.Voice == 1 or opts.Voice == true
    local function try(g, a)
      local last = a and g.at[a.level]
      if not a or (last and now - last < M.REPEAT_CS[a.level]) then return false end
      signal(g, a, voice, now)
      return true
    end
    if link and (not pack or link.level > pack.level) then
      if not try(groups.link, link) then try(groups.pack, pack) end
    elseif not try(groups.pack, pack) then
      try(groups.link, link)
    end
  end

  return self
end

return M
