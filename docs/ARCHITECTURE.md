# EdgeDeck TX15 Max: architecture

**Status: core, screens and alerts built (2026-12-17).** Sensors, arm detection,
pack sessions, the log file, crash recovery and alerts are in `EdgeDeck/core/`;
the four screens FLY, BAT, LOG and GPS are in `EdgeDeck/ui/`. All pass the rig's
scenario tests and have run in the EdgeTX 2.12.6 TX15 simulator (real
firmware: a whole flight, a power-cut recovery, every screen by touch and
keys; results in [`TESTING.md`](TESTING.md)). It starts on a real TX15 Max
(2026-12-15); it logs packs there, and the alerts are
still to be judged in flight. Upstream's code is
frozen in `tests/upstream/EdgeDeck/` for the bug report, and its own
technical notes are in [`upstream/README_technical.md`](upstream/README_technical.md).
User-facing behaviour comes from [`DECISIONS.md`](DECISIONS.md) (decision IDs
like D7 below). Internal structure is open to change as the rewrite meets the
simulator and then the radio.

## Constraints

Measured or read from source, not assumed. Details and sources are in
[`TX15MAX_PLAN.md`](TX15MAX_PLAN.md).

- **Instruction budget.** EdgeTX stops any widget call after 20,200 Lua VM
  instructions. `refresh()` and the LVGL property callbacks evaluated right
  after it share one budget; `create()`, `update()` and `background()` get their
  own. Raising the CPU speed does not raise this limit.
- **A swallowed "CPU limit" is worse than a crash.** If a `pcall` inside the
  widget catches it, the rest of the call runs with no limit and with whatever
  work was cut off left half-done. That is how upstream loses logs (bug B1).
  Therefore no single call may ever need more than the budget; long work is
  split across calls by design, not caught after the fact.
- **Design ceiling: 10,000 instructions per call**, half the limit, for the
  worst case including callbacks. The desktop rig enforces it in tests.
- **Lua 5.3 with 32-bit numbers.** Integers are int32, floats are float32 (about
  7 significant digits). Timestamps stay integers; coordinates are stored as
  text with 6 decimals.
- **Memory**: 6 MB Lua heap plus 2 MB for bitmaps (TX15 board `rm-h750`).
- **Calls**: `refresh()` runs only while EdgeDeck is visible; `background()`
  runs otherwise, including while EdgeTX menus are open. Both drive the same
  tick. Screen updates are capped at about 33 per second.
- **App mode corner**: until the widget is full screen, EdgeTX draws its menu
  button over the top-left corner (about 46 × 45 px, seen in the simulator).
  Nothing that must be read or touched goes there (`CORNER_W`, `CORNER_H`).
- **Sensors must be discovered**: EdgeTX creates a telemetry sensor only while
  "Discover new" is on in the model's Telemetry page. Without them EdgeDeck
  has the link (`getRSSI()`) but no voltage, current or FM.
- **Input**: keys and touch reach the widget only in full screen (D4). The six
  function buttons SG–SL are switches, not keys. A widget can read one through
  a `Switch` option and `getSwitchValue()`, read-only.
- **Files**: FatFs. `"w"` truncates, `"a"` appends, other modes are read-only;
  `rename()` fails if the target exists. There is no in-place edit.
- **Budget feedback**: for LVGL widgets `getUsage()` returns the previous frame's
  usage, not the live count. It can steer how much work the next frame does,
  but cannot stop the current one.
- **Optional APIs** (`getCpuLoad()`, haptic strength, `getSwitchInfo()`) are
  checked for existence, not inferred from the version number. `getCpuLoad()`
  is documented as 3.0 but is already present in 2.12.6.

## Rules (from the plan's ground rules)

1. Read-only toward the radio: no model, mixer, RF or LED changes (D17), no
   `crossfireTelemetryPush/Pop`.
2. Files are written only under `/LOGS/EdgeDeck/` (D6) and `/WIDGETS/EdgeDeck/`.
3. The main log is append-only (D7). No code path opens it with `"w"`.
4. No structural rebuild of the screen while armed unless the pilot asked for
   it. Arming on FLY only switches which layout is visible; arming on another
   screen rebuilds once, for the jump to FLY the pilot chose in D27.
5. No `lvgl.dialog`, no `textEdit` keyboard, no LVGL objects created after the
   screen is built (EdgeTX issues #8007, #8127).
6. No LVGL getter callbacks for live values. Labels are updated with `:set()`,
   at most 5 times per second, and only when the text or colour changed.
7. Every EdgeTX call that can fail is wrapped; one failure shows a visible
   error state once and never retries in a loop.
8. The LVGL rules below.

## LVGL rules

Learned in the EdgeTX 2.12.6 simulator and its source
(`radio/src/lua/api_colorlcd_lvgl.cpp`, `lua_lvgl_widget.cpp`). The rig
enforces each one, so a test fails instead of a radio.

- **Build at the top level only.** Everything is built with `lvgl.build(tree)`;
  no boxes, no `lvgl.build(box, tree)`. The nested form sets a temporary
  parent and restores it only when the build finishes. After an error inside
  it (one wrong property is enough), everything built later goes into that
  box; once the box was deleted, the simulator's UI froze for good, keys
  included. The rig remembers a failed nested build and fails every later
  build.
- **Never build into a container cleared in the same frame.** `lvgl.clear(obj)`
  drops the Lua references of all of `obj`'s children at the end of the
  frame, including children built after the clear: their buttons stop
  responding. EdgeDeck only uses `lvgl.clear()` for the whole widget, which
  takes effect at once. The rig models the deferred clear.
- **Property types are checked when building.** `align`, `x`, `font` and the
  like must be numbers; a wrong type raises "bad argument #-1 to 'build'"
  (see the first rule for why that matters). The rig checks the types EdgeTX
  checks. Never name a local `LEFT`, `RIGHT`, `CENTER` or a font: it hides
  the EdgeTX constant (it happened: a table named `RIGHT` became an
  alignment).
- **Buttons record, `refresh()` acts.** A button's `press`/`longpress` and a
  slider's `set` run inside EdgeTX's event handling, outside `refresh()`. They
  only store what was asked; the next `refresh()` does it, inside the
  instruction budget.
- **Changing a screen rebuilds the whole widget**: `lvgl.clear()`, then one
  `lvgl.build()` of the header, the screen and the tab bar (about 60 objects,
  at most about 4,800 instructions for FLY with both its layouts). It happens
  on a tab change, on opening or leaving the LOG detail view, and on "Update
  QR".
- **Widget options can be 0.** A model whose widget was set up outside the
  EdgeTX UI stores 0 for every option, so the accent colour 0 means "use the
  default".

## Module layout

All under `/WIDGETS/EdgeDeck/`. `main.lua` loads the others once with
`loadScript()`, the first time a widget instance is created. Built modules are
marked ✓.

| Module | Job |
| --- | --- |
| `main.lua` ✓ | Widget entry: options, `create`/`update`/`refresh`/`background`, the tick. One app per Lua state, shared by all EdgeDeck instances, so two instances never sample or log twice. Loads the core and the screens separately: if a screen file fails to load, logging still runs. |
| `core/sensors.lua` ✓ | Resolves telemetry sensor IDs once with `getFieldInfo()` (re-resolved on link-up and every 10 s while missing), then reads by ID. One snapshot per 200 ms tick. |
| `core/link.lua` ✓ | ELRS `RFMD` → packet rate name and receiver sensitivity, for ELRS 3.x and 4.x. Signal margin = RSSI − sensitivity. |
| `core/pack.lua` ✓ | LiHV-aware cell count (D11); 2 s voltage average; per-cell thresholds (D12). |
| `core/session.lua` ✓ | Arm state (D21), pack start/end (D8, D16), per-pack trackers for the log columns (D14), checkpoints, pack number and note (D15). |
| `core/logstore.lua` ✓ | `flights.csv` append, checkpoint files, recovery at start-up. Keeps the last 16 appended rows for the LOG screen. |
| `core/logread.lua` ✓ | Reads `flights.csv` backwards in 1 KB chunks into an index of byte offsets, with totals; reads single rows by offset (LOG screen). |
| `core/gpsstore.lua` ✓ | Last known GPS position per model on the card (D26). |
| `ui/kit.lua` ✓ | Layout constants, palette (D28), node constructors, change-only view helpers, number formatting. |
| `ui/trace.lua` ✓ | Voltage trace of the current pack for FLY and BAT: at most 48 points, reused tables, called in its own `pcall` so it can never stop logging (D47). |
| `ui/shell.lua` ✓ | Header (model, alert mode, radio battery, clock), tab bar, building, input (PAGE keys, TELE, RTN, button actions), D27. |
| `ui/fly.lua` ✓ | FLY (D23): disarmed status and preflight checks; armed tiles, the alert banner and the link-lost banner. |
| `ui/bat.lua` ✓ | BAT (D24): this pack's numbers, pack number slider, note buttons, hold-to-confirm END PACK. |
| `ui/log.lua` ✓ | LOG (D25): totals, four rows per page, this quad / all quads, detail view. |
| `ui/gps.lua` ✓ | GPS (D26): satellites, altitude, speed, distance from home, last position, QR code. |
| `core/alerts.lua` ✓ | Alerts for pack voltage, LQ and signal margin: levels with hold time and hysteresis, repeat timing, the three modes, snoozing (D13, D22, D49), delivery through `playHaptic`/`playTone`/`playNumber`. Called in its own `pcall`: a fault stops only the alerts, and the header then says NO ALERTS. |

Upstream's Lua QR generator (`qrgen.lua`) is gone: the GPS screen uses EdgeTX's
own `lvgl.qrcode` (since 2.11.0), which is drawn in C and costs no Lua
instructions.

## Screens and input

- **Layout.** 480 × 320: header 44 px (model, radio battery, clock), content
  228 px, tab bar 48 px with FLY, BAT, LOG, GPS. Touch targets are 44–47 px
  high and at least 56 px wide (D34). Screens give positions relative to the
  content area. Screenshots from the simulator are in [`screens/`](screens/).
- **Full screen or not.** In App mode EdgeDeck fills the screen but keys and
  touch belong to EdgeTX until the widget goes full screen (hold ENTER). Not
  full screen, the tab bar is replaced by the current screen's name and "Hold
  ENTER to switch screens".
- **Input in full screen.** Touch and the wheel act on buttons (turn to focus,
  ENTER to press). PAGE> and <PAGE cycle the screens (GPS skipped without a
  GPS sensor), TELE jumps to FLY, RTN leaves the LOG detail view. Holding RTN
  leaves full screen (EdgeTX).
- **Automatic switching.** Arming jumps to FLY (D27). Nothing else changes
  the screen by itself.
- **Pack number and note** (BAT) go into the open pack and are saved with the
  next checkpoint, 3 s after the last change, so dragging the slider does not
  write the card at every step.
- **Alert mode.** The word in the header (SOUND, VIBRATE, VISUAL) is a button.
  On FLY an alert's banner takes the trace's place; on other screens the FLY
  tab turns amber or red. EdgeTX uses the first touch on a dark screen only to
  wake it, so an active alert keeps the screen lit
  (`lcd.resetBacklightTimeout()`, as a key press does; a backlight the pilot
  set to "off" stays off).
- **END PACK** needs a long press and is refused while armed; a short press
  explains. It logs the open pack at once and starts a new one.

## How the core behaves

Details that go beyond the decisions, settled while building the core. Each is
covered by a test in `tests/core_test.lua`.

- **Link up** means `getRSSI() > 0`. ELRS keeps sending link statistics after
  it loses the receiver, but with LQ 0, and EdgeTX then stops "streaming":
  every telemetry value reads 0 until the link returns. The logged LQ is read
  from `RQly` (`getRSSI()` caps at 99).
- **Stale values after a reconnect.** When the link returns, EdgeTX still holds
  each sensor's last value until a new one arrives, so right after a battery
  swap the voltage and `FM` can still be the old pack's (`FM` = "ACRO" after a
  crash would read as armed). Battery readings (voltage, current, capacity:
  one CRSF frame) are used only after `getSourceValue()` reports a fresh
  voltage since link-up; `FM` likewise. Without `getSourceValue()`, a 3 s
  settle time is used instead.
- **Pack start and swaps.** A pack is created at link-up and logged only if it
  is armed at least once. When the link returns within 20 s, the first second
  of fresh voltage decides: at least 0.15 V/cell above the last resting
  voltage (0.30 V/cell if the link was lost under load), or more cells than
  before, means a new pack; otherwise it is the same pack.
- **Voltages in the log.** Start: the resting 2 s average just before the first
  arm. Lowest: the lowest 2 s average while armed. End: the 2 s average once
  the quad has rested 3 s after its last disarm; empty if it never rested.
- **Capacity** (`Capa`) restarts at 0 when the flight controller reboots, for
  example when the same pack is unplugged and plugged back. A drop of more
  than 5 mAh is treated as a reboot and the earlier count is carried over.
- **Arm detection fallbacks.** `!FS!` keeps the current state (armed stays
  armed, disarmed stays disarmed) and counts one failsafe if armed. Current
  above 1 A arms after 0.4 s; below 0.5 A for 3 s disarms.
- **Link lost while armed** counts a link drop and pauses the armed timer. If
  the link returns and the quad is still armed, the gap is counted as armed
  time; if it returns disarmed, or never, armed time ends at the loss.
- **Checkpoints** are written at the first arm, every 60 s while armed, after
  every disarm, when the link is lost while armed, and 3 s after the last
  change of pack number or note. Recovery runs once, at the first tick after
  EdgeDeck starts. If the radio is switched off mid-flight, the recovered row
  misses at most the last minute. A checkpoint is one ~200-byte file written
  and renamed: a few SD sectors a minute while flying, a few milliseconds of
  card time, and almost no Lua instructions (file calls are C).
- **Model change** (a new widget instance on another model): the previous
  model's pack is logged immediately and sensor IDs are resolved again.
- **Errors.** An error in the core stops EdgeDeck's own work once and shows the
  message; EdgeTX does not disable the widget, and logged rows stay on the
  card. An error while drawing the screen is shown once and logging carries
  on. `pcall` is used only at these two boundaries, and after an error nothing
  more runs in that call (a swallowed `CPU limit` cannot run on unchecked).
- **Cost.** With both scenario suites the most expensive single call is about
  5,400 instructions (limit 20,200, ceiling 10,000): a LOG frame while a
  5,000-row log is read. Logging alone stays under 1,500; building FLY with
  both layouts takes about 4,800. File operations are C calls and cost almost
  nothing in instructions; appending reads only the last 2 KB of
  `flights.csv`, whatever its size.

## How the alerts behave

Covered by `tests/alert_test.lua`.

- **Only while armed with the link up.** The bench stays quiet, and a lost link
  is EdgeTX's own alarm. Without an arm signal (no `FM`, no Arm switch, no
  current sensor) there are no alerts, and FLY says so before arming.
- **Levels.** The pack uses the 2 s average (D12) without further delay. LQ and
  margin must stay bad for 0.8 s. A level ends after 3 s clearly better: 0.05
  V/cell, 5 % LQ or 2 dB above its threshold.
- **Rhythm.** A signal at critical level also counts for the warning level, so a
  value moving between the two does not signal more often than the faster of
  the two rhythms. LQ and margin share one voice; pack and link signals are at
  least 2 s apart.
- **Vibration units.** `playHaptic(length, pause)` counts the length in 10 ms and
  the pause in 5 ms steps (`radio/src/haptic.h`); the EdgeTX documentation says
  milliseconds. Vibrations and tones from a script ignore the radio's quiet
  modes, so EdgeDeck's own mode is the switch for them.

## The tick

Every `refresh()` or `background()` call:

1. If 200 ms have passed since the last sample: read the sensor snapshot, update
   link, pack and session state, the last GPS position, and the alerts.
   All timers use `getTime()` (10 ms ticks), never call counts (bug B3).
2. In `refresh()` only: apply pending key, touch and button input; rebuild
   the screen if it changed; let the screen do its background work (the LOG
   reader: 3 chunks, or 1 in a frame that also samples or updates labels);
   push changed label values to LVGL (at most every 200 ms).

## Files on the SD card

| Path | Written | Content |
| --- | --- | --- |
| `/LOGS/EdgeDeck/alertmode.txt` | 2 s after the pilot changed the alert mode | One word: `sound`, `vibrate` or `visual`. Missing or damaged means `sound`. |
| `/LOGS/EdgeDeck/flights.csv` | one append per finished pack | Header row, then one row per pack (D14). First column is the row format version. |
| `/LOGS/EdgeDeck/current.csv` | at the first arm, every 60 s while armed, after each disarm, on link loss while armed, 3 s after a pack number or note change | The open pack's row so far. Appended to `flights.csv` at the next start if the radio was switched off before the pack ended. |
| `/LOGS/EdgeDeck/current.tmp` | just before `current.csv` | The new checkpoint, written in full, then `current.csv` is deleted and this file renamed. A power cut always leaves one complete checkpoint; recovery prefers this file when it is complete. |
| `/LOGS/EdgeDeck/gps-<model>.txt` | at the first fix, then on moving > 20 m at most every 15 s, and on link loss or disarm | Last known position for that quad: `lat,lon,YYYY-MM-DD HH:MM:SS`. Written as `.new`, old file deleted, then renamed, so a power cut leaves one of the two intact. At most 4 writes a minute, only while a GPS quad moves. |

A row is identified by its start date, start time and model. Recovery checks the
end of `flights.csv` for that combination before appending, so a power cut
between "append row" and "delete checkpoint" cannot duplicate a row.

### `flights.csv` columns (format 1)

Empty means "not measured" (no such sensor, or never in that state). Lowest /
highest values are taken while armed with the link up.

| Column | Meaning |
| --- | --- |
| `fmt` | Row format version, `1`. |
| `date`, `time` | Radio clock at the pack's first arm (`YYYY-MM-DD`, `HH:MM:SS`). Date empty if the clock is unset (year before 2025, D32). |
| `model` | EdgeTX model name (commas and quotes replaced by spaces). |
| `cells` | Cell count: detected at rest, or the model's `Cells` setting. |
| `armed_s`, `arms` | Total armed seconds and number of arms on this pack. |
| `mah` | Capacity used (Betaflight `Capa`), carried over flight-controller reboots. |
| `vcell_start`, `vcell_min`, `vcell_end` | Volts per cell: at rest before the first arm, lowest 2 s average under load, at rest after the last disarm. |
| `amps_max`, `amps_avg` | Current while armed. |
| `lq_min_pct`, `rssi_min_dbm`, `margin_min_db` | Lowest LQ, RSSI (better antenna) and signal margin. |
| `link_drops`, `failsafes` | Links lost while armed; entries into Betaflight failsafe (`!FS!`). Failsafes empty without an `FM` sensor. |
| `rate`, `tpwr_max_mw` | Last ELRS packet rate (for example `500Hz`, `F1000`); highest TX power. |
| `pack`, `note` | Pack number (1–30) and note (`OK`, `crash`, `test`, `bad pack`) from the BAT screen. |
| `lat`, `lon` | Home: position at the first armed GPS fix, 6 decimals. |
| `alt_max_m`, `speed_max_kmh`, `dist_max_m` | Highest GPS altitude as Betaflight reports it, highest ground speed, farthest distance from home. |

Open: whether the TX15 keeps its clock while switched off (no source found yet).
If it can lose the time, rows need a fallback so they still sort correctly.

## Reading the log

The LOG screen never parses the whole file in one call (bug B1). `core/logread.lua`:

- `fstat()` gives the size when LOG first opens; the reader then reads
  backwards in 1 KB chunks (about ten rows, about 1,000 instructions), three
  per refresh, so the newest packs show at once and the totals fill in.
- For every well-formed row it keeps the byte offset (and a second list for
  this quad's rows) and adds the armed time to the totals for today and all
  time. Header, damaged and cut-off lines are skipped.
- Pages read their four rows by offset (a small cache keeps them); the detail
  view reads one row.
- Rows appended later come from `logstore`'s list of recent appends, so the
  file is not scanned again. The index is kept until the model changes.
- 5,000 rows (476 KB): read in about 10 s at 20 refreshes per second, worst
  frame about 5,400 instructions; the index takes about 160 KB in 64-bit
  desktop Lua, so roughly 80 KB on the radio.

## Testing

See [`TESTING.md`](TESTING.md). Every module runs in the desktop rig under the
real instruction limit. `tests/core_test.lua` drives whole flights (connect,
arm, fly, disarm, battery swap, link loss, radio switched off mid-pack) and
checks the log contents and the worst-case cost per call. `tests/ui_test.lua`
does the same for the four screens: it reads what is on screen, taps buttons by
name, and the rig rejects anything EdgeTX's `lvgl.build` would reject (unknown
or wrongly typed parameters, nested builds after an error, buttons whose
callbacks a deferred clear removed). After that: EdgeTX Companion's simulator
with the TX15 profile, then the radio on the bench with props off.
