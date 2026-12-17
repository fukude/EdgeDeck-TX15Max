-- Shared look and helpers for the screens (D28 palette, 480 x 320 layout).
--
-- Screens are built with lvgl.build() when they change and otherwise only
-- updated through the view helpers below, which call :set() only when a
-- text, colour or visibility actually changed (ARCHITECTURE.md, rule 6).
--
-- Fonts are exclusive flags on colour radios (BOLD, SMLSIZE, MIDSIZE,
-- DBLSIZE, XXLSIZE are separate fonts): never add two of them.

local M = {}

M.W = (type(LCD_W) == "number") and LCD_W or 480
M.H = (type(LCD_H) == "number") and LCD_H or 320

-- EdgeTX draws its menu button over the top-left corner in App mode until
-- the widget is full screen (about 46 x 45 px in the 2.12.6 simulator).
M.CORNER_W, M.CORNER_H = 52, 48

M.HEAD_H = 44                 -- header: model, radio battery, clock
M.TAB_H = 48                  -- tab bar at the bottom (tabs 47 px high)
-- Touch targets: tabs 47 px, buttons and LOG rows 44-46 px (about 7 mm, D34).
M.TOP = M.HEAD_H              -- content area
M.BOTTOM = M.H - M.TAB_H
M.PAD = 12

-- Palette (D28): colour only where it means something.
M.C = {
  bg = lcd.RGB(0x0B, 0x0B, 0x0C), panel = lcd.RGB(0x17, 0x17, 0x1A),
  line = lcd.RGB(0x2A, 0x2A, 0x2F), text = lcd.RGB(0xE8, 0xE6, 0xE3),
  dim = lcd.RGB(0x8C, 0x8A, 0x88), ready = lcd.RGB(0x5E, 0x9E, 0x6B),
  warn = lcd.RGB(0xD6, 0x9A, 0x2D), crit = lcd.RGB(0xE5, 0x48, 0x4D),
  critDark = lcd.RGB(0x7A, 0x1C, 0x22),      -- the flashing banner's other half
  white = lcd.RGB(0xFF, 0xFF, 0xFF), black = lcd.RGB(0x00, 0x00, 0x00),
}
M.ACCENT_DEFAULT = lcd.RGB(0x8E, 0x1B, 0x24)
M.ACCENT = M.ACCENT_DEFAULT   -- the "Accent" widget setting replaces it at build time

-- ---------------------------------------------------------------------------
-- Node constructors for lvgl.build()
-- ---------------------------------------------------------------------------
function M.label(name, x, y, w, h, text, color, font, align)
  return { type = "label", name = name, x = x, y = y, w = w, h = h,
           text = text or "", color = color or M.C.text, font = font or 0,
           align = align or LEFT }
end

function M.rect(name, x, y, w, h, color, filled)
  return { type = "rectangle", name = name, x = x, y = y, w = w, h = h,
           color = color or M.C.panel, filled = filled ~= false }
end

-- A line through `pts` ({x, y} pairs, at least two). Unlike everything else
-- its points are positions on the whole screen. Lines never take touches.
function M.line(name, pts, color, thickness)
  return { type = "line", name = name, pts = pts, color = color or M.C.line,
           thickness = thickness or 1, rounded = true }
end

-- ---------------------------------------------------------------------------
-- Small parts shared by the screens (D47)
-- ---------------------------------------------------------------------------
-- A panel with slightly rounded corners.
function M.panel(name, x, y, w, h)
  local n = M.rect(name, x, y, w, h, M.C.panel)
  n.rounded = 4
  return n
end

-- A thin gauge: a track and a fill, both named after `name`.
function M.gauge(t, name, x, y, w, h)
  local track = M.rect(name .. "_bg", x, y, w, h, M.C.line)
  local fill = M.rect(name, x, y, h, h, M.C.dim)
  track.rounded, fill.rounded = h // 2, h // 2
  t[#t + 1] = track
  t[#t + 1] = fill
end

-- Fill a gauge to `frac` (0 to 1, nil = empty). `w` and `h` as built.
function M.fill(v, name, frac, w, h, color)
  local on = M.num(frac)
  M.show(v, name, on)
  if not on then return end
  if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
  M.prop(v, name, "w", math.floor(h + frac * (w - h) + 0.5))
  M.color(v, name, color)
end

-- How full a cell is between critical and full, for gauges and the trace.
-- Not a battery percentage: voltage sags under load.
M.CELL_FULL = 4.20
function M.cellFrac(vc, crit)
  if not M.num(vc) then return nil end
  return (vc - crit) / (M.CELL_FULL - crit)
end

-- No boxes (containers), no nested builds: see ui/shell.lua. Screens give
-- positions relative to the content area (0, 0 is just below the header);
-- the shell moves them into place.
--
-- Never name a local LEFT, RIGHT, CENTER, BOLD or a font: it would hide the
-- EdgeTX constant of that name in the module (this happened once: a table
-- named RIGHT became a label's alignment).

-- A touch / wheel target (lvgl.button). `press` runs inside EdgeTX's event
-- handling, outside refresh(): it must only record what was asked.
function M.button(name, x, y, w, h, text, press, opts)
  opts = opts or {}
  return { type = "button", name = name, x = x, y = y, w = w, h = h, text = text or "",
           color = opts.color or M.C.panel, textColor = opts.textColor or M.C.text,
           font = opts.font, cornerRadius = 6, press = press, longpress = opts.longpress }
end

-- ---------------------------------------------------------------------------
-- Views: remember what is on screen, set only what changed
-- ---------------------------------------------------------------------------
function M.newView(refs)
  return { refs = refs or {}, txt = {}, col = {}, vis = {}, prop = {} }
end

-- Any other property, e.g. a button's textColor.
function M.prop(v, name, key, value)
  local id = name .. "." .. key
  if v.prop[id] ~= value then
    v.prop[id] = value
    local r = v.refs[name]
    if r then r:set({ [key] = value }) end
  end
end

function M.text(v, name, s)
  if v.txt[name] ~= s then
    v.txt[name] = s
    local r = v.refs[name]
    if r then r:set({ text = s }) end
  end
end

function M.color(v, name, c)
  if v.col[name] ~= c then
    v.col[name] = c
    local r = v.refs[name]
    if r then r:set({ color = c }) end
  end
end

function M.show(v, name, on)
  on = on and true or false
  if v.vis[name] ~= on then
    v.vis[name] = on
    local r = v.refs[name]
    if r then if on then r:show() else r:hide() end end
  end
end

-- ---------------------------------------------------------------------------
-- Formatting
-- ---------------------------------------------------------------------------
local floor, fmt = math.floor, string.format

local function num(x) return type(x) == "number" and x == x and x > -1e9 and x < 1e9 end
M.num = num

function M.i0(x) if not num(x) then return "-" end return fmt("%d", floor(x + 0.5)) end
function M.f1(x) if not num(x) then return "-" end return fmt("%.1f", x) end
function M.f2(x) if not num(x) then return "-" end return fmt("%.2f", x) end

function M.mmss(s)
  if not num(s) or s < 0 then return "-" end
  s = floor(s + 0.5)
  if s >= 3600 then return fmt("%d:%02d:%02d", s // 3600, (s // 60) % 60, s % 60) end
  return fmt("%d:%02d", s // 60, s % 60)
end

-- Colour for a value that is bad when LOW: >= warn normal, < crit critical.
function M.lowColor(x, warn, crit, normal)
  if not num(x) then return M.C.dim end
  if crit and x < crit then return M.C.crit end
  if warn and x < warn then return M.C.warn end
  return normal or M.C.text
end

return M
