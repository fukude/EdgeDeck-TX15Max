# EdgeDeck TX15 Max: architecture

**Status: core built (2026-12-14).** Sensors, arm detection, pack sessions, the
log file and crash recovery are in `EdgeDeck/core/` and pass the rig's scenario
tests; `main.lua` shows a temporary preview screen. Screens and alerts are
still planned. The core has run a whole flight and a power-cut recovery in
the EdgeTX 2.12.6 TX15 simulator (real firmware; results in
[`TESTING.md`](TESTING.md)), but not yet on a radio. Upstream's code is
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
4. No structural rebuild of the screen while armed unless the pilot asked for it.
5. No `lvgl.dialog`, no `textEdit` keyboard, no LVGL objects created after the
   screen is built (EdgeTX issues #8007, #8127).
6. No LVGL getter callbacks for live values. Labels are updated with `:set()`,
   at most 5 times per second, and only when the text or colour changed.
7. Every EdgeTX call that can fail is wrapped; one failure shows a visible
   error state once and never retries in a loop.

## Module layout

All under `/WIDGETS/EdgeDeck/`. `main.lua` loads the others once with
`loadScript()`, the first time a widget instance is created. Built modules are
marked ✓.

| Module | Job |
| --- | --- |
| `main.lua` ✓ | Widget entry: options, `create`/`update`/`refresh`/`background`, the tick. One app per Lua state, shared by all EdgeDeck instances, so two instances never sample or log twice. For now also the temporary preview screen. |
| `core/sensors.lua` ✓ | Resolves telemetry sensor IDs once with `getFieldInfo()` (re-resolved on link-up and every 10 s while missing), then reads by ID. One snapshot per 200 ms tick. |
| `core/link.lua` ✓ | ELRS `RFMD` → packet rate name and receiver sensitivity, for ELRS 3.x and 4.x. Signal margin = RSSI − sensitivity. |
| `core/pack.lua` ✓ | LiHV-aware cell count (D11); 2 s voltage average; per-cell thresholds (D12). |
| `core/session.lua` ✓ | Arm state (D21), pack start/end (D8, D16), per-pack trackers for the log columns (D14), checkpoints. |
| `core/logstore.lua` ✓ | `flights.csv` append, checkpoint files, recovery at start-up. The newest-first reader comes with the LOG screen. |
| `alerts.lua` | Alert evaluation with hysteresis, repeat timing, mute and alert modes (D13), delivery through `playHaptic`/`playTone`/`playNumber`. |
| `jobs.lua` | Cooperative jobs (log indexing, QR) that do bounded work per call, sized by `getUsage()` feedback. |
| `ui/*.lua` | Screen shell (tabs, header with model, radio battery, clock) and the four screens FLY, BAT, LOG, GPS (D9, D24). |
| `qrgen.lua` | Incremental QR generator from upstream (GPS screen). |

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
- **Checkpoints** are written at the first arm, after every disarm, and when
  the link is lost while armed. Recovery runs once, at the first tick after
  EdgeDeck starts. If the radio is switched off mid-flight, the recovered row
  has that flight's arm but not its armed time.
- **Model change** (a new widget instance on another model): the previous
  model's pack is logged immediately and sensor IDs are resolved again.
- **Errors.** An error in the core stops EdgeDeck's own work once and shows the
  message; EdgeTX does not disable the widget, and logged rows stay on the
  card. An error while drawing the screen is shown once and logging carries
  on. `pcall` is used only at these two boundaries, and after an error nothing
  more runs in that call (a swallowed `CPU limit` cannot run on unchecked).
- **Cost.** With the full scenario suite, the most expensive single call is
  about 1,500 instructions (limit 20,200, ceiling 10,000). File operations are
  C calls and cost almost nothing in instructions; appending reads only the
  last 2 KB of `flights.csv`, whatever its size.

## The tick

Every `refresh()` or `background()` call:

1. If 200 ms have passed since the last sample: read the sensor snapshot, update
   link, pack and session state, evaluate alerts. All timers use `getTime()`
   (10 ms ticks), never call counts (bug B3).
2. Give queued jobs their allowance for this call.
3. In `refresh()` only: apply pending key or touch input, then push changed
   label values to LVGL (at most every 200 ms).

A screen is built once when it is opened (`lvgl.clear()` + one `lvgl.build()`)
and only updated after that.

## Files on the SD card

| Path | Written | Content |
| --- | --- | --- |
| `/LOGS/EdgeDeck/flights.csv` | one append per finished pack | Header row, then one row per pack (D14). First column is the row format version. |
| `/LOGS/EdgeDeck/current.csv` | at the first arm, after each disarm, on link loss while armed | The open pack's row so far. Appended to `flights.csv` at the next start if the radio was switched off before the pack ended. |
| `/LOGS/EdgeDeck/current.tmp` | just before `current.csv` | The new checkpoint, written in full, then `current.csv` is deleted and this file renamed. A power cut always leaves one complete checkpoint; recovery prefers this file when it is complete. |
| `/LOGS/EdgeDeck/gps-<model>.txt` | (with the GPS screen) on moving > 20 m, at most every 15 s, and on link loss or disarm | Last known position for that quad. Written as `.new`, old file deleted, then renamed, so a power cut leaves one of the two intact. |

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
| `pack`, `note` | Pack number and note from the BAT screen (comes with the screens). |
| `lat`, `lon` | Home: position at the first armed GPS fix, 6 decimals. |
| `alt_max_m`, `speed_max_kmh`, `dist_max_m` | Highest GPS altitude as Betaflight reports it, highest ground speed, farthest distance from home. |

Open: whether the TX15 keeps its clock while switched off (no source found yet).
If it can lose the time, rows need a fallback so they still sort correctly.

## Reading the log

The LOG screen never parses the whole file in one call (bug B1):

- `fstat()` gives the size; the reader seeks to the end and reads backwards in
  1 KB chunks, splitting lines as it goes, so the newest flights show first.
- A background job builds a compact index (byte offset, model, date) a few
  dozen lines per call, which powers "this quad / all quads" and the page
  count.
- Upstream's ~300 instructions per parsed line make the per-call line allowance
  small (roughly 20 lines at the 10k ceiling). The rig measures and enforces it.

## Testing

See [`TESTING.md`](TESTING.md). Every module runs in the desktop rig under the
real instruction limit; scenario tests drive whole flights (connect, arm, fly,
disarm, battery swap, link loss, radio switched off mid-pack) and assert the
log contents and the worst-case cost per call. After that: EdgeTX Companion's
simulator with the TX15 profile, then the radio on the bench with props off.
