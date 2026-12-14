# EdgeDeck TX15 Max: architecture

**Status: planned.** This describes the TX15 Max rewrite. The code in `EdgeDeck/`
is still upstream's until the rewrite lands; upstream's own technical notes are
kept in [`upstream/README_technical.md`](upstream/README_technical.md).
User-facing behaviour comes from [`DECISIONS.md`](DECISIONS.md) (decision IDs
like D7 below). Internal structure is open to change as the rewrite meets the
test rig and then the radio.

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
`loadScript()`.

| Module | Job |
| --- | --- |
| `main.lua` | Widget entry: options, `create`/`update`/`refresh`/`background`, the tick. |
| `sensors.lua` | Resolves telemetry sensor IDs once with `getFieldInfo()` (re-resolved on link-up and every 10 s while missing), then reads by ID. One snapshot per 200 ms tick instead of name lookups per label. |
| `link.lua` | ELRS `RFMD` → packet rate and receiver sensitivity, for ELRS 3.x and 4.x (RFMD ≥ 20 means 4.x 2.4 GHz). Signal margin = RSSI − sensitivity. |
| `pack.lua` | LiHV-aware cell detection at connect, locked per pack (D11); 2 s voltage average; warning/critical state per model thresholds (D12). |
| `session.lua` | Arm state (D21: FM markers `*` `!` `?` = disarmed, `!FS!` = failsafe while armed; then the per-model arm switch; then current > 1 A), pack session start/end (D8, D16), per-pack min/max trackers, checkpoint on disarm. |
| `logstore.lua` | `flights.csv` append, checkpoint file, crash recovery at boot, newest-first reader that reads the file backwards in chunks. |
| `alerts.lua` | Alert evaluation with hysteresis, repeat timing, mute and alert modes (D13), delivery through `playHaptic`/`playTone`/`playNumber`. |
| `jobs.lua` | Cooperative jobs (log indexing, QR, recovery) that do bounded work per call, sized by `getUsage()` feedback. |
| `ui/*.lua` | Screen shell (tabs, header with model, radio battery, clock) and the four screens FLY, BAT, LOG, GPS (D9, D24). |
| `qrgen.lua` | Incremental QR generator from upstream (GPS screen). |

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
| `/LOGS/EdgeDeck/current.csv` | rewritten after each disarm | The open pack's row so far. Appended to `flights.csv` at the next boot if the radio was switched off before the pack ended. |
| `/LOGS/EdgeDeck/gps-<model>.txt` | on moving > 20 m, at most every 15 s, and on link loss or disarm | Last known position for that quad. Written as `.new`, old file deleted, then renamed, so a power cut leaves one of the two intact. |

A row is identified by its start date, start time and model. Recovery checks the
end of `flights.csv` for that combination before appending, so a power cut
between "append row" and "delete checkpoint" cannot duplicate a row.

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
