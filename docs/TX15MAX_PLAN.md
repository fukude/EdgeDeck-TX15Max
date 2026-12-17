# EdgeDeck for RadioMaster TX15 Max: research notes and port plan

Status 2026-12-15: research done, desktop test rig built, upstream bugs reproduced
(§5), design settled (decisions D1–D43 in `DECISIONS.md`), logging core and the
four screens built, rig-tested and run in the TX15 simulator (B1–B5 and B10 fixed
there); alerts built 2026-12-17. It starts on a real TX15 Max, not flown yet. Facts marked
**[src]** were read from EdgeTX / ExpressLRS source code; **[web]** come from
reviews and forum threads; **[est]** are estimates that must be measured (Phase 0)
before acting on them.

---

## 1. The short version

1. **Screen.** The TX15 Max uses 480×320 pixels on a 3.5" panel (≈165 PPI). The TX16S
   uses 480×272 on 4.3" (≈128 PPI). You get 48 more pixel rows, but everything
   is **~22 % smaller physically**. EdgeDeck would run without scaling, but it leaves
   a ~48 px empty band on FLY, and its touch targets shrink to 4–5 mm tall.
2. **Buttons.** The TX15 sends the *same logical keys* as the TX16S: SYS, MDL, TELE,
   PAGE▲, PAGE▼, RTN, ENTER and a rotary encoder **[src]**. Only their physical
   placement differs. Input code barely needs porting. The bigger win is real
   physical-key navigation, so the small touch targets matter less.
3. **Processing power.** The TX15 runs an STM32H750 with 8 MB SDRAM **[src]**, but the Lua limit is an
   **instruction count** (~20,000 Lua VM instructions per `refresh()` call,
   *shared* with all LVGL label callbacks) **[src]**, not a time limit. A faster
   chip does **not** allow more Lua work per frame. It only finishes the same work
   sooner. Lua memory is capped at 6 MB, the same as the TX16S **[src]**.
4. **Firmware.** Both EdgeTX 2.12.6 (latest stable) and 3.0.0-rc1 run **Lua 5.3 with
   32-bit numbers** **[src]**.
5. **Bugs already in upstream that matter to you.** There are five (details in §5). Two are high severity:
   - The log code may hit the CPU limit and kill the widget when the log gets long.
     In the worst case it could truncate `sessions.log` **[est]**.
   - The packet-rate display is wrong for ELRS 4.x and for parts of 3.x **[src]**.
6. **Your fleet.** The TX15's internal module is an LR1121, which has **no FLRC
   modes** **[src]**. With typical SX1280 2.4 GHz receivers you are limited to
   LoRa rates, max 500 Hz. F500/F1000/D-modes need an external module.
7. **Plan.** First build a desktop rig that enforces EdgeTX's real CPU limit
   (Phase 0). Then fix safety bugs, then do the TX15 layout, then add log features.

---

## 2. Hardware comparison

| | TX16S / MK2 | TX15 Max |
| --- | --- | --- |
| Screen | 4.3", 480×272, ≈128 PPI | 3.5" IPS, 480×320, ≈165 PPI, 600 nit **[web]** |
| MCU / RAM | STM32F429 | STM32H750XB, 8 MB SDRAM **[src]** |
| Lua memory cap | 6 MB + 2 MB bitmaps **[src]** | 6 MB + 2 MB bitmaps **[src]** |
| Lua per-call budget | ~20k instructions | ~20k instructions (same code) **[src]** |
| Menu keys | SYS, MDL, TELE, PGUP, PGDN, RTN, ENTER | SYS, MDL, TELE, PAGEUP, PAGEDN, EXIT(RTN), ENTER **[src]** |
| Rotary encoder | yes | yes (aluminium wheel on Max) **[src][web]** |
| Extra controls | 6-pos, 2 sliders | 6 RGB customizable switches SG–SL above the screen, 2 pots, no sliders, latching + momentary shoulder switches **[src][web]** |
| RGB LEDs | none | 6 switch LEDs + 2×10 gimbal-ring LEDs (Max) **[src]** |
| Other | | IMU (ICM-42607), PWM haptic, cooling fan, mic **[src][web]** |
| Internal RF | (varies) | ELRS LR1121, 2.4 GHz **or** 900 MHz, up to 1 W, JR bay **[web]** |
| Storage | microSD | 4 GB onboard flash *or* microSD (SD disables onboard) **[web]** |
| EdgeTX | 2.11+ | TX15 target in 2.12.x; RadioMaster lists 3.0.0+ **[web]**. Use the latest stable for TX15 with the matching **c480x320** SD pack. |

The TX16S MK3 (800×480, H7) is a third profile that upstream already supports
through a scaled 480×288 canvas.

---

## 3. EdgeTX runtime facts that constrain the design

All of these were read from the EdgeTX `v2.12.6` and `v3.0.0-rc1` sources **[src]**.

**Lua 5.3, 32-bit build (`LUA_32BITS`).** Integers are int32 and floats are float32.
- `string.format("%d", 3.5)` throws an error. `tostring(80.0)` gives `"80.0"`.
- GPS coordinates held as float32 are good to ≈0.4 m at 48° N. The `%.7f`
  digits are cosmetic.

**CPU limit.** A debug hook fires every 200 VM instructions. After 101 hits, the
script gets `"CPU limit"`, so the budget is ≈20,200 instructions per call to `refresh()`,
`background()`, `create()` or `update()`.
- `LuaWidget::foreground()` calls `refresh()` and then `callRefs()`, which evaluates
  every LVGL `text=function…`/`color=function…` callback. It does this **without
  resetting the counter**, so those callbacks spend the same budget.
- Any error that escapes sets `scriptDisabled = true`. The widget stays dead with
  "ERROR in refresh()" until the model is reloaded.
- RC output and mixer are unaffected, because Lua runs below RC priority.
- `pcall` cannot really contain a CPU-limit error. After the first error, the hook
  re-raises on *every line* until the script returns to the top.

**When code runs.**
- `refresh()` runs only while the widget is on screen. `background()` runs when it is not,
  including while you are inside radio menus.
- Both run once per GUI loop. The display renders at most ~33 fps.
- Widgets stop while a standalone tool such as the ELRS Lua is open, so there is a
  logging gap there.

**Per-model instances.** Each model has its own screens and widget options, but every
model shares the widget's code *and its files*. One `sessions.log` therefore
collects every quad.

**Keys in full-screen.**
- PAGE▲/▼, SYS, MDL and TELE are delivered to the widget as key events.
- Rotary, ENTER and RTN drive LVGL focus. That is how LOG row selection works today.
- Long-press RTN exits full-screen.

**Useful additions in 3.0** (not in 2.12):
- `getCpuLoad()` and `lvgl.getPerf()` for self-monitoring.
- A `playHaptic` intensity parameter.
- `getSwitchInfo()`.
- A Lua *user-data* section in the model YAML.
- LVGL memory-leak fixes.

**File API.** `io.open/read/write/seek/close`, plus `rename()`, `del()`, `fstat()`
and `dir()` (since 2.11). Atomic rewrite via a temp file plus `rename()` is possible.

**RGB LED API.** `setRGBLedColor(id,r,g,b)` followed by `applyRGBLedColors()`.
- IDs 0–19 are the gimbal rings.
- IDs 20–25 are the switch LEDs. The firmware refuses these if that switch is configured.
- 3.0 adds `setCFSLedColor()` overrides.

**Known crash precedents** (EdgeTX issue tracker) **[web]**:
- **#7819**: TX16S MK3 went into Emergency Mode in flight while a heavy Lua dashboard ran at
  ~95 % CPU (8 fps, 125 ms/frame). Root cause was never confirmed, but it is the
  "overloaded radio" scenario to avoid.
- **#7119** (fixed 2.11.5+): many LVGL objects with function callbacks caused errors
  in `update()`.
- **#8127** (3.0 milestone): H7 lock-up into Emergency Mode when a Lua script exits with an
  `lvgl.textEdit` keyboard open. Rule: **never use textEdit.**
- **#8007** (open): `lvgl.dialog` use-after-free can hard-crash the radio. Rule: **never use
  lvgl.dialog.**

---

## 4. What EdgeDeck does on a TX15 today (static analysis)

Path selection: `compat.highRes` = false (480 < 720), so no scaling. `compat.staticLvgl`
= true on 2.12+, so labels are built static and updated with `:set()` on every refresh.
The canvas is 480×320.

| Area | What happens | Why it matters |
| --- | --- | --- |
| FLY layout | Cards end at y=226, footer starts at y=278: a ~48 px empty band | Looks broken, wastes the extra space |
| PRE layout | GPS/READY row grows from 66 to 114 px | Unbalanced, but usable |
| LQ sparkline | Static 1 px grey bars on any 2.12+ radio (live updates disabled) | The 60 s LQ graph shows nothing on a TX15 |
| Tab buttons | 54×32 px = **8.3 × 4.9 mm** (TX16S: 10.7 × 6.3 mm) | Easy to mis-tap, especially cold or with gloves |
| MUTE button | 40×26 px = **6.2 × 4.0 mm** | The one button you want to hit first time |
| RESET SESSION | Single tap, no confirm | One mis-tap wipes the live stats |
| Text | Same pixel fonts, 22 % smaller; stats and log detail use SMLSIZE | Hard to read in sunlight at arm's length |
| Keys | PAGE keys only page the LOG list | You can't change tabs without touch |
| Per-frame load | Every tracked label callback runs every refresh, unthrottled, each doing `pcall(getValue)` / `getFieldInfo` chains | **[rig]** Full screen: 3.6–5.0k instructions per steady refresh, 5–7k on a tab change, **14.9k** opening LOG with 100 lines. Zone view: 7.9–8.2k per refresh. GPS QR build: 9.4k worst frame over ~180 frames |

---

## 5. Bugs and risks in upstream (also affect the TX16S)

**[rig]** = reproduced by running the unmodified upstream widget in the desktop rig
(`tests/run.sh confirm_upstream`, see `docs/TESTING.md`), TX15 profile, EdgeTX 2.12.6.

| # | Sev. | Problem | Effect | Fix |
| --- | --- | --- | --- | --- |
| B1 | **Critical** **[rig]** | On the first disarm after power-up, `commitSession → loadSessions` parses the *whole* `sessions.log`, sorts it and rewrites it, all inside one call. Cost: ~5.8k instructions with an empty log, ~19.7k with 25 lines, ~31k with 45+. Every step is wrapped in `pcall`, so the "CPU limit" error is swallowed and the rest of the call runs unlimited: the widget never visibly fails. | **Silent log loss.** 27–34 lines: survives. **35–39 lines: the limit lands inside the rewrite after `"w"` has emptied the file; 36→21, 38→9, 39→3 lines left (refresh; ±1 line between runs).** 40+ lines: parsing stops at ~42, so everything older is deleted and the log never grows past ~45 (the 100-session cap is never reached). The interrupted write also leaves its file handle unclosed. | Append-only log (one `io.write` per commit). Parse in chunks across refresh calls, like the QR job. Never rewrite the main log. **Fixed in the core:** append-only `flights.csv` plus checkpoint and recovery; chunked reading comes with the LOG screen. |
| B2 | **High** **[src] [rig]** | `rfmdRate` maps the ELRS `RFMD` index to Hz using the 3.x enum, and index 10+ is wrong even for 3.x (10 is D250, not 1000 Hz). ELRS 4.x renumbered completely: 900 MHz = 0–11, 2.4 GHz = 20–36, dual = 100–101. | A 4.x 2.4 GHz 500 Hz link shows "29 Hz". The logged rate column is wrong. | Version-aware table (§9). RFMD ≥ 20 implies 4.x; values below 20 are read as 3.x, since the TX15 Max's 2.4 GHz module never sends a 4.x value below 20. **Fixed in the core** (`core/link.lua`). |
| B3 | Medium **[rig]** | Session close (~30 s), STAT switch (~5 s) and "forget" timers count *calls*, not time. Rig: the "30 s" close took 9 s at 33 Hz refresh, 15 s at 20 Hz, 30 s at 10 Hz | Real durations change with refresh rate: visible vs background, in menus, F4 vs H7 | Use `getTime()` timestamps. **Fixed in the core:** every timer uses `getTime()`; a rig test flies the same pack at 33 Hz and 10 Hz. |
| B4 | Medium **[rig]** | Cell auto-detect accepts at most 4.25 V/cell | Full LiHV 5S (21.75 V) is detected as 6S and 6S (26.1 V) as 7S. The wrong count sticks for the flight, so per-cell values and alerts are wrong. 1S, 2S, 3S and 4S LiHV stay undetected (0 cells, PRE says CHECK) until the pack sags below 4.25 V/cell. | Per-model `Cells` option (0 = auto). Smarter auto-detect: 4.35 V upper bound, lock on the first stable reading. **Fixed in the core:** 4.40 V/cell bound (LiHV plus tolerance), decided at rest and locked per pack. |
| B5 | Medium **[rig]** | Log rows carry no model name | All quads mix in one list; you can't review one craft | Add a model column (`model.getInfo().name`). **Fixed in the core.** |
| B6 | Low **[rig]** | `ACCENT` is an undefined global in the QR-building view | nil colour (cosmetic) | Use `wgt.options.AccentColor` |
| B7 | Low | RSSI thresholds tuned for 250 Hz LoRa (-108 dBm) | Wrong margin at 500 Hz (-105) or 900 MHz 50 Hz (-120) | Margin-based alerts (Phase 4) |
| B8 | Low **[rig]** | `gps_last.txt` is rewritten every 2 s while a fix exists (30 truncating rewrites per minute in the rig) | ~1,800 small writes per hour to onboard flash/SD | Save on movement > N m, every 10–15 s, and always on link loss and disarm |
| B9 | Low | README links a missing `CHANGELOG.md`; repo ships `docs/.DS_Store` | Housekeeping | Add the changelog, delete the file |
| B10 | Medium **[src] [rig]** | Betaflight marks a disarmed quad with `*` (ready), `!` (arming blocked) or `?` (GPS rescue not ready) after the mode name. Upstream only knows `*` and `!` | A disarmed GPS quad waiting for satellites (`AIR?`, `ANGL?`) counts as armed: a session opens and bench time is logged as flight time | Treat any of `*`, `!`, `?` as disarmed; `!FS!` (failsafe) keeps the current state. **Fixed in the core**, including a stale `FM` after a battery swap. |

---

## 6. Ground rules (how we avoid hurting anyone's radio)

1. **Read-only toward the radio.** No `model.set*`, no mixer or RF changes, no
   `crossfireTelemetryPush/Pop`. `Pop` *consumes* frames that the ELRS Lua and other
   scripts need. Files are written only under `/LOGS/EdgeDeck/` (logs, D6) and `/WIDGETS/EdgeDeck/`.
2. **Budget.** The worst-case call, including LVGL callbacks, must stay **≤ 50 % of the
   cap (~10k instructions)**, proven by the Phase 0 rig. Heavy jobs (log parse,
   QR, compaction) are chunked with a per-call instruction allowance.
3. **No structural rebuilds while armed** unless the user pressed something.
   AutoTab stays off by default.
4. **No known-risky LVGL features on H7:** `lvgl.dialog`, `textEdit`/keyboard,
   object creation after build. pos/size callbacks only if Phase 0 and bench
   tests clear them.
5. **Throttle the UI.** Re-evaluate dynamic labels at ≤ 5 Hz and call `:set()`
   only when a value changed. Telemetry itself updates at about that rate.
6. **Fail visibly, never loop.** Keep upstream's one-shot safe mode; wrap every
   EdgeTX call in `pcall`.
7. **Append-only file formats.** New CSV columns go at the end. Old logs still
   load, and older EdgeDeck versions ignore the extra columns. Never rewrite in place;
   always use a temp file plus `rename()`.
8. **Opt-in for shared hardware state** (LEDs, haptic intensity), and restore it
   on exit.
9. **Order of testing:** desktop rig → Companion simulator (TX15 profile) → radio
   on the bench, props off → flying.

---

## 7. Roadmap

### Phase 0: verification rig (no radio needed)

**Status 2026-12-14:** rig built (`tests/rig/`, `docs/TESTING.md`), upstream bugs
reproduced (§5). Scenario tests for the new core are in `tests/core_test.lua`
(connect, arm, flight, swap, link loss, GPS, a 5,000-row log, damaged files).
Companion simulator (2.12.6, TX15): scripted runs (`tests/sim/`) put a whole
replayed flight and a power-cut recovery through the real firmware; the log
matched the rig (`docs/TESTING.md`). **2026-12-15:** the four screens are built;
`tests/ui_test.lua` covers them on the rig and `tests/sim/tour.ps1` walks them in
the simulator with keys and taps. Still open: 3.0 profile runs, the wheel (not
scriptable in the simulator so far), and everything on the real radio.

Phases 1–3 below were written for porting upstream. They are superseded by the
rewrite (D2) and its build order (D33: core, then screens, then alerts); the
TX16S/MK3 items no longer apply (D1).

- Install desktop Lua 5.3. Add a hook that mirrors EdgeTX: count every 200
  instructions, fail after 101, and run LVGL callbacks under the same counter
  the way `callRefs()` does.
- Extend the rig's tests (originally `tests/edgetx_widget_harness.lua`) with:
  - 480×320 and radio id `tx15` on fw 2.12.6 / 3.0;
  - scripted telemetry scenarios: connect, arm, flight, disarm, battery swap, link loss, GPS on/off;
  - generated logs of 100 and 1,000 lines plus corrupted lines;
  - a report of **max instructions per call per tab**.
- Measure B1 first. If the estimate holds, it is the top fix.
- Visual and touch checks in EdgeTX Companion's simulator with the TX15 profile. It
  does not enforce real CPU or memory, which is why the rig exists.
- Nice to have: dump the built LVGL tree to an SVG so 480×320 layouts can be
  reviewed without a radio.

### Phase 1: safety and correctness (behaviour otherwise unchanged)
- B1 append-only, chunked log; B3 time-based timers; B2 ELRS rate table; B4 `Cells`
  option; B6 accent; B8 GPS write rate.
- Label throttling and change-only `:set()` (rule 5).
- TX16S and MK3 keep working. The harness covers all three resolutions.

### Phase 2: TX15 layout and input
- Choose the layout profile by resolution (480×320), not only by "width ≥ 720".
- Tab bar ~46 px tall with ~80 px wide tabs. MUTE, RESET and QR at least 48 px tall (~7.5 mm).
- Hero values in DBLSIZE; SMLSIZE only for captions.
- FLY uses the extra rows for a live LQ / RSSI-margin graph, if Phase 0 shows a safe
  way to update it.
- Physical keys:

  | Key | Action |
  | --- | --- |
  | PAGE▼ / PAGE▲ | Next / previous tab |
  | Rotary | Scroll the LOG list |
  | ENTER | Open detail |
  | RTN | Back |
  | TELE | Jump to FLY (optional) |

  SYS and MDL stay unhandled.
- RESET SESSION needs a long-press.

### Phase 3: logs for a mixed fleet (your priority)
- New columns, appended at the end:
  - model name, cell count;
  - **resting pack V at first link** (was it charged?) and **after the final disarm** (sag recovery, a pack-health trend);
  - arm count;
  - **link-loss events while armed**;
  - min downlink LQ (`TQly`), min `RSNR`, **min RSSI margin**;
  - rate label and band; average current (mAh ÷ time).
- LOG tab: filter *this model* / *all*. Per-model day summary: packs, air time, mAh.
- Leave high-rate time series to EdgeTX's built-in **SD Logs** special function
  (C code, ~0 Lua cost, one CSV per model in `/LOGS`). EdgeDeck stays the per-pack
  summary layer and can point at that day's log file.

### Phase 4: using the H7 sensibly
- **Link-margin alerts.** Margin = RSSI − sensitivity(rate) (§9). Warn at 10 dB, critical
  at 5 dB. This works across 2.4 GHz, 900 MHz and any packet rate, so one threshold suits
  every quad.
- **Load governor** (3.0). Read `getCpuLoad()`. Above ~70 %, halve the label refresh rate
  and drop non-essential labels. A debug overlay shows the current load.
- **LEDs** (opt-in). Gimbal rings red while armed on the bench; pack colour after
  landing. Bling LEDs and unused switch LEDs only, restored on exit.
- **Haptic intensity** (3.0): stronger for critical alerts.
- **GPS.** The QR encodes a `geo:lat,lon` URI so phones open a maps app (fits the
  existing Version 2-L QR). Always save the last position before link loss.

### Phase 5: bring-up when the TX15 Max arrives
1. Back up the radio, then update EdgeTX through the H7/UF2 procedure. Use the matching
   c480x320 SD pack.
2. Bench test with props off: keys, touch hit rates, readability outdoors, sensor
   discovery per model, the RFMD value each quad reports, a battery swap, a link loss.
3. Two-hour soak with telemetry and a 100+ line log. Watch for "CPU limit" and
   (on 3.0) `getCpuLoad()`.
4. Fly only after that, one model at a time.

---

## 8. Notes for this fleet (analog quads + DJI O4 quad, one radio)

- **Radio-side telemetry is identical** for the analog quads and the DJI O4 quad. It is Betaflight
  CRSF through the ELRS receiver; DJI sends nothing to the radio. The `FM` sensor
  (arm detection) is on by default; `telemetry_disabled_mode` must stay OFF. (Upstream
  docs say `set crsf_telemetry_mode = NATIVE`: that setting does not exist in
  Betaflight **[src]**.)
- **One EdgeTX model per quad** (with ELRS Model Match) is the best fit: per-model
  thresholds and `Cells`, and the model name in the log. Run *Discover sensors* once
  per model.
- **LR1121 internal module:** no FLRC. If any quad currently runs F500/F1000/D-modes,
  it must move to a LoRa rate (≤ 500 Hz on SX1280 receivers) or use an external
  module in the JR bay.
- **Whoops** often have no current sensor, so the `Curr > 1 A` arm fallback never
  fires. `FM` telemetry is required. 1S LiHV packs hit bug B4.

---

## 9. ELRS RFMD reference (from source)

ELRS reports `RFMD` = `enum_rate` **[src]**. Sensitivity (dBm) is the receiver's
expected minimum, taken from the LR1121/SX1280/SX127x tables in `common.cpp`.
Implemented in `EdgeDeck/core/link.lua`.

4.x values missing below (4, 8, 9, 20, 22, 25, 26) are defined in the enum but
no radio chip offers them in 4.1.0, so they have no sensitivity; EdgeDeck shows
their name and no margin. For 3.x, rates that exist on both bands use the
2.4 GHz sensitivity (50 Hz: -115, not 900 MHz's -120); 900-only rates use the
900 MHz value (25 Hz -123, 100 Hz -117, 200 Hz -112, D50 -112, 200 Full -111,
FSK 900 -101). Other 3.x rates match the 4.x values for the same mode.

**ELRS 4.x** (4.1.0):

| RFMD | Mode | Hz | Sens. |
| ---: | --- | ---: | ---: |
| 0 | 900 LoRa | 25 | -123 |
| 1 | 900 LoRa | 50 | -120 |
| 2 | 900 LoRa | 100 | -117 |
| 3 | 900 LoRa 8ch (100 Full) | 100 | -112 |
| 5 | 900 LoRa | 200 | -112 |
| 6 | 900 LoRa 8ch (200 Full) | 200 | -111 |
| 7 | 900 LoRa | 250 | -111 |
| 10 | 900 LoRa DVDA (D50) | 50 | -112 |
| 11 | 900 FSK 8ch (K1000 Full) | 1000 | -101 |
| 21 | 2.4 LoRa | 50 | -115 |
| 23 | 2.4 LoRa 8ch (100 Full) | 100 | -112 |
| 24 | 2.4 LoRa | 150 | -112 |
| 27 | 2.4 LoRa | 250 | -108 |
| 28 | 2.4 LoRa 8ch (333 Full) | 333 | -105 |
| 29 | 2.4 LoRa | 500 | -105 |
| 30 / 31 | 2.4 FLRC DVDA (D250 / D500) | 250 / 500 | -104 |
| 32 / 33 | 2.4 FLRC (F500 / F1000) | 500 / 1000 | -104 |
| 34 / 35 / 36 | 2.4 FSK (K250D / K500D / K1000), LR1121 only | 250 / 500 / 1000 | -103 |
| 100 / 101 | Dual-band LoRa (100 Full / 150) | 100 / 150 | -112 |

**ELRS 3.x** (3.5.5):

| RFMD | Mode |
| ---: | --- |
| 0–9 | 4, 25, 50, 100, 100 Full, 150, 200, 250, 333 Full, 500 Hz (matches upstream's table) |
| 10 | D250 |
| 11 | D500 |
| 12 | F500 |
| 13 | F1000 |
| 14 | D50 |
| 15 | 200 Full |
| 16 | K500D (FSK 2.4) |
| 17 | K1000 (FSK 2.4) |
| 18 | FSK 900 1000 |
| 19 | FSK 900 1000 Full |

---

## 10. Decisions needed

**Superseded:** decisions are now settled in rounds and recorded in `DECISIONS.md`
(D1: TX15 only; D3: 2.12.6 and 3.0; D5: one model per quad). The list below is kept
for history.

1. **Scope:** TX15-only, or one codebase with TX16S/MK3/TX15 layout profiles?
   *Recommended:* profiles. It costs little and keeps an upstream merge path open.
2. **Firmware target:** stable 2.12.6, or 3.0 once released? *Recommended:* 2.12.6 baseline,
   with 3.0 extras behind feature checks.
3. **Model setup:** one EdgeTX model per quad? *Recommended:* yes.
4. **ELRS version** on your receivers (3.x or 4.x). This sets the RFMD default.
5. **Optional features:** LEDs, haptic intensity, TELE→FLY shortcut. Yes or no to each.

---

## Sources

- EdgeTX source, tags `v2.12.6` and `v3.0.0-rc1`:
  - `radio/src/targets/tx15/{hal.h,CMakeLists.txt}`
  - `radio/src/boards/rm-h750/board.h`
  - `radio/src/lua/{widgets.cpp,lua_widget.cpp,lua_lvgl_widget.cpp,api_general.cpp,api_filesystem.cpp}`
  - `radio/src/thirdparty/Lua/src/luaconf.h`
  - `radio/src/gui/colorlcd/{mainview/widgets_container.cpp,libui/window.cpp,LvglWrapper.cpp}`
- ExpressLRS source, tags `4.1.0` and `3.5.5`: `src/include/common.h`, `src/src/common.cpp`,
  `src/src/rx_main.cpp`.
- Oscar Liang, RadioMaster TX15 Max review: https://oscarliang.com/radiomaster-tx15-max/
- Unmanned Tech, TX15 explained: https://www.unmannedtechshop.co.uk/blogs/knowledge-base/radiomaster-tx15-review-h7-touchscreen-radio-explained
- RadioMaster TX15 Max product page: https://radiomasterrc.com/products/tx15-max-radio-controller-elrs-m2
- Yaapu on TX15 Max (480×320 assets): https://discuss.ardupilot.org/t/yaapu-crashing-on-tx15-max/141166
- EdgeTX Lua docs: https://luadoc.edgetx.org/latest/api-overview/script-types/widget-scripts/
- EdgeTX issues/PRs: [#7119](https://github.com/EdgeTX/edgetx/pull/7119),
  [#7819](https://github.com/EdgeTX/edgetx/issues/7819),
  [#8127](https://github.com/EdgeTX/edgetx/pull/8127),
  [#8007](https://github.com/EdgeTX/edgetx/pull/8007)
- EdgeTX 3.0.0-rc1 release notes: https://github.com/EdgeTX/edgetx/releases/tag/v3.0.0-rc1
