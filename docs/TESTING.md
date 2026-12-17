# Testing EdgeDeck without a radio

EdgeDeck runs inside EdgeTX's Lua 5.3 interpreter. The desktop rig in `tests/`
runs the real widget code against a fake EdgeTX, so most problems show up
before anything touches a radio.

## What the rig checks

- **The CPU budget, exactly.** EdgeTX stops a widget call after 20,200 Lua VM
  instructions and raises `CPU limit`. The rig counts every instruction the
  widget executes (`tests/rig/cpu.lua`) and raises the same error at the same
  point. Like the radio, it counts `refresh()` and the LVGL label callbacks
  evaluated right after it against one shared budget.
- **What happens after a CPU-limit error.** On the radio, a `pcall` inside the
  widget swallows the error, and the rest of that call then runs with no limit.
  The rig copies this, so half-finished work (a file rewrite cut short, a
  partly loaded list) shows up in tests.
- **The SD card.** An in-memory card with FatFs rules: `"w"` truncates, `"a"`
  appends, every other mode is read-only, and `rename()` refuses to overwrite.
  Tests can inspect each file and count writes per file.
- **Telemetry and time.** Sensors by name and by `getFieldInfo` id, string
  sensors (`FM`), table sensors (`GPS`), and a clock you advance by hand.
  Numeric telemetry (GPS coordinates included) is rounded to float32, as on
  the radio. Values follow EdgeTX 2.12.6's `api_general.cpp`: unknown sources
  read 0; while telemetry is not streaming (ELRS reports LQ 0 once the
  receiver is lost) every telemetry sensor reads 0 and `getRSSI()` returns 0;
  after the link returns, a sensor keeps its old value until a new one
  arrives, and `getSourceValue()` tells whether it is fresh. Switches
  (`getSwitchValue`) can be set by tests.
- **The screen.** An LVGL mock that records objects and keeps label text,
  colours and visibility current, so tests can read what is on screen and tap
  or hold a button by name. It follows EdgeTX 2.12.6's `lvgl` code where that
  code has caught us out:
  - `lvgl.build` accepts only the parameters each object type knows, with the
    right types; anything else raises the same `bad argument #-1 to 'build'`.
  - An error inside a build that has a parent object leaves EdgeTX pointing
    at that parent; once the parent is deleted, every later build fails. On
    the simulator this froze the whole radio screen.
  - `lvgl.clear(object)` only takes effect at the end of the frame, and then
    also drops the callbacks of buttons built in that same frame. Pressing
    such a button in a test fails.

## What it cannot check

- Real timing, memory fragmentation, LVGL rendering, and firmware bugs. Those
  need the EdgeTX Companion simulator and then the radio (see the bring-up
  steps in `TX15MAX_PLAN.md`).
- Exact float32 arithmetic. The desktop Lua uses 64-bit numbers; only values
  coming in from telemetry are rounded to float32.
- Memory figures are larger than on the radio (64-bit pointers).

## Visual checks: EdgeTX Companion simulator

The rig cannot show what a screen looks like. EdgeTX Companion 2.12.6 can: its
simulator runs the real EdgeTX firmware for the TX15 (`libedgetx-tx15-simulator.dll`,
started from Companion or with `simulator.exe`) and loads widgets from a folder
used as the SD card. It does not enforce the radio's real CPU speed or memory,
which is why the rig comes first.

Get it from the [EdgeTX releases](https://github.com/EdgeTX/edgetx/releases/tag/v2.12.6)
(`edgetx-cpn-win64-v2.12.6.zip`, SHA-256
`b01a22273fb091083904f25724f937c88a26a1066e683ff80f4b7755381e0366`). On the
development PC it is installed in `C:\Program Files\EdgeTX\Companion 2.12`.

### Simulator runs without clicking (Windows)

`tests/sim/` drives the simulator from scripts, so a whole flight can be run
through the real firmware without anyone at the PC:

| File | Does |
| --- | --- |
| `simtool.ps1` | Captures the simulator's windows and posts clicks and keys to them only (no other window is touched). |
| `fly.ps1` | Opens the Telemetry Simulator, picks CRSF / ELRS, loads a CSV, plays it, and saves screen captures and copies of `/LOGS/EdgeDeck` at set times. |
| `flight_4s.csv` | One 4S pack as an EdgeTX telemetry log (made by `make_flight.lua`): quad off, plugged in, armed 60 s with LQ down to 41 % and a 3 s link loss, disarmed, unplugged. |
| `tour.ps1` | Walks through the screens (not full screen, FLY, BAT, LOG, a LOG detail, the filter, GPS) with key presses and taps, and saves each capture plus a 480 × 320 crop of the radio screen. |
| `prep_model.lua` | Gives a fresh simulator model an App mode screen with EdgeDeck, its default settings, and no start-up warnings. |

One-time setup:

1. `simulator.exe` needs a Companion profile. Without Companion's window,
   create one in the registry: key
   `HKCU\Software\EdgeTX\Companion 2.12\Profiles\profile0`, string values
   `Name` (any), `fwType` = `edgetx-tx15`, `sdPath` = the SD folder.
2. Make an SD folder and copy `EdgeDeck/` to `<sd>/WIDGETS/EdgeDeck/`.
3. Start the simulator once and click through the splash, storage warning and
   stick calibration; it writes `RADIO/radio.yml` and `MODELS/model1.yml`.
   Close it, run `prep_model.lua` on `model1.yml`, start it again:
   ```
   "C:\Program Files\EdgeTX\Companion 2.12\bin\simulator.exe" --profile 0 --radio edgetx-tx15 --sd-path <sd> --start-with sd
   ```
4. **Discover the sensors once.** EdgeTX creates a telemetry sensor only while
   "Discover new" is on in the model's Telemetry page
   (`telemetry_sensors.cpp`, 2.12.6). On a model without sensors EdgeDeck sees
   only the link (`getRSSI()`) and shows "No arm signal". Play the CSV to an
   armed row, press MDL, open the Telemetry tab, press Discover new, wait
   until FM appears, press Stop. The sensors are saved in the model.

Then, with a freshly started simulator:

```
powershell -File tests/sim/fly.ps1 -SimPid <pid> -Sd <sd> -Out <folder>
tests/run.sh replay tests/sim/flight_4s.csv     # the same flight on the rig
powershell -File tests/sim/tour.ps1 -SimPid <pid> -Out <folder>   # the screens
```

`tests/run.sh replay <csv>` plays any EdgeTX telemetry log through EdgeDeck on
the rig, including logs the radio writes to `/LOGS`, and prints the
`flights.csv` it produced.

Click positions in `fly.ps1` assume Windows display scaling at 100 %.
Holding a touch on the simulated screen cannot be produced this way; hold the
simulator's Enter button instead (same long-press action in App mode).

### What the simulator showed (2026-12-14, EdgeTX 2.12.6, TX15)

- EdgeDeck loads in the App mode layout at 480 × 320 with no Lua errors in
  the Debug Output (F6). EdgeTX compiles `core/*.lua` to `.luac` on first load.
- **App mode corner.** Until the widget is full screen, EdgeTX draws its menu
  button over the top-left corner, about 46 × 45 px. Screens keep it clear
  (`CORNER_W`, `CORNER_H` in `ui/kit.lua`). A long press (Enter held) makes the
  widget full screen and removes the button.
- **Dark red text is hard to read on black.** The accent stays for the active
  tab and selection only (D28).
- **A whole pack through the real firmware.** Replaying `flight_4s.csv` gave
  this row; the rig gives the same values except where CRSF rounds (battery
  frames carry volts and amps in 0.1 steps, so 16.63 V arrives as 16.6 V):

  | | cells | armed_s | mah | vcell start / min / end | amps max / avg | lq_min | rssi_min | margin | drops | rate | tpwr |
  | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
  | Simulator | 4 | 60 | 401 | 4.15 / 3.81 / 4.03 | 29.9 / 23.9 | 41 | -97 | 11 | 1 | 250Hz | 250 |
  | Rig | 4 | 60 | 401 | 4.16 / 3.82 / 4.04 | 30.0 / 24.0 | 41 | -97 | 11 | 1 | 250Hz | 250 |

  The simulator also filled the GPS columns (its GPS simulator moved the
  position at the logged speed: 90 km/h top speed, 1,184 m furthest).
- **Checkpoints and recovery on real FatFs.** `current.csv` was written at the
  first arm, at the link loss and at the disarm, and removed once the row was
  in `flights.csv`. Killing the simulator mid-pack and starting it again
  logged that pack at start-up ("1 recovered"). The Debug Output shows
  `luaDelete cannot delete ...current.tmp` when a checkpoint step deletes a
  file that is not there; that is expected and harmless.
- **Link loss** shows as "No link for 1 s" within a second (ELRS LQ 0).

### What the simulator showed (2026-12-15, the four screens)

Captures are in [`screens/`](screens/).

- **All four screens work on the firmware.** Not full screen, then full
  screen; PAGE> to BAT and LOG; tapping a LOG row opens its detail and RTN
  goes back; the filter switches to *This quad*; tapping the GPS and FLY tabs
  switches screens. The Debug Output shows no Lua errors, and the simulator
  used under 0.05 s of CPU time in 2 s while EdgeDeck waited.
- **The flight replay on the screens.** `fly.ps1` with `flight_4s.csv`:
  READY with the pack, link and GPS checks; the armed tiles (LQ turned red
  at 42 %); the LINK LOST banner and its timer; back to READY with the pack
  shown as used. FLY switches between its two layouts by showing and hiding them, not
  by rebuilding, and that worked on the firmware. The row written matched the
  earlier runs, and the last position was saved to `gps-BabyApe.txt`.
- **A frozen screen, found and fixed.** Opening LOG once froze the whole radio
  screen: keys dead, very little CPU. The cause was a table named `RIGHT` in
  `ui/log.lua` that hid the `RIGHT` alignment constant, so one label got a
  table as its alignment and `lvgl.build` raised an error. Because that build
  had a parent box, EdgeTX kept pointing at the box; the error screen then
  deleted the box, and every later build used the deleted object. EdgeDeck now
  builds only at the top level (no parent boxes, see `ARCHITECTURE.md`), and
  the rig now catches both the wrong parameter and the frozen state.
- **Widget settings read as 0.** On a model set up by `prep_model.lua` (not
  through the widget's settings page) every option read 0, and an Accent of 0
  is black. `prep_model.lua` now writes the defaults, and EdgeDeck reads an
  Accent of 0 as its default dark red (D43).
- **Recovery after closing the simulator mid-session.** A session closed with
  a pack still open was logged at the next start, with an empty rest voltage
  (the pack was never unplugged); FLY then showed "1 pack logged since
  start-up".

### What the simulator showed (2026-12-17, the alerts)

`fly.ps1` with a copy of `flight_4s.csv` whose pack sinks to 3.43 and then
3.22 V/cell at the end:

- **Banners.** LINK WEAK and LINK CRITICAL as the LQ fell to 41 %, PACK LOW and
  LAND NOW at the end, the critical ones flashing; with BAT open, the FLY tab
  turned red. The row in `flights.csv` was the same as without alerts, apart
  from the lower voltages.
- **Taps.** The banner snoozed, the header changed the mode and the mode was
  saved. At first the first tap in flight did nothing: EdgeTX uses the first
  touch on a dark screen only to wake it. The same darkness would have hidden
  a VISUAL alert, so alerts now keep the screen lit.
- **Not shown by the simulator:** vibration (it has none), and how tones sound.
- **Which window.** With the Telemetry Simulator and Debug Output open, a
  process's "main window" is not always the radio, and some of our clicks went
  elsewhere. The scripts now name the "Radio Simulator" window.

## Running

Windows (no Lua installed): put the prebuilt Lua 5.3.6 binaries from
[LuaBinaries](https://sourceforge.net/projects/luabinaries/files/5.3.6/Tools%20Executables/)
(`lua-5.3.6_Win64_bin.zip`, MD5 `21ffbc3b2033e5c83630c03f912dadcf`) in
`.tools/lua53/`. The folder is git-ignored; delete it to uninstall.

Linux/macOS: install Lua 5.3 from your package manager (`lua5.3`).

Then, from the repo root:

```sh
tests/run.sh                    # default: core_test, ui_test, alert_test, thrbar_test
tests/run.sh core_test          # logging core: whole flights, scenario by scenario
tests/run.sh ui_test            # the four screens: what they show, taps, cost
tests/run.sh alert_test         # the alerts: when they signal, when they stay quiet
tests/run.sh confirm_upstream   # reproduce the upstream bugs (report on stdout)
tests/run.sh upstream_harness   # upstream's own contract tests, on its frozen code
tests/run.sh replay <log.csv> [cells]   # a telemetry log through EdgeDeck, prints flights.csv
```

`LUA=/path/to/lua5.3 tests/run.sh` overrides the interpreter.

## The suites

- **`core_test`** drives a simulated quad through whole flights: connect, arm,
  fly with voltage sag and current draw, disarm, battery swaps, link losses,
  failsafes, model changes, the radio switched off mid-pack, a damaged log
  file, an unset clock, a missing `/LOGS` folder, SD write errors, a 5,000-row
  log. Each test checks the rows written to `/LOGS/EdgeDeck/flights.csv` and
  that no call came near the instruction limit (ceiling: 10,000 per call).
  The suite fails the run if any test fails.
- **`ui_test`** runs the whole widget, screens included, and checks what each
  screen shows: FLY before and while armed, the alert banner, the jump to FLY
  on arming (and no rebuild while armed), PAGE and TELE, the view when not full
  screen; BAT's numbers, pack number, notes and END PACK; LOG's totals, pages,
  filter, detail view, a pack logged while it is open, damaged lines, an empty
  card, and a 5,000-row log read in the background; GPS's position, distance
  from home and QR code, and the last position kept across a restart.
- **`alert_test`** checks when the alerts signal and when they must not: the
  bench, short sags and LQ dips, values hovering around a threshold, repeat
  times, the three modes and their file, snoozing, spoken numbers, a lost link,
  EdgeDeck in the background, and that a fault in the alerts never stops
  logging.
- **`confirm_upstream`** and **`upstream_harness`** run upstream's widget,
  frozen in `tests/upstream/EdgeDeck/`, for the bug report in
  `docs/reports/upstream-baseline.md`.

Widget code is any chunk the rig loads itself (chunk names start with
`@widget/`); only those instructions are counted, as on the radio, where the
rig's own mocks would be C functions.

**Do the tests catch real bugs?** Set `EDGEDECK_ROOT` to a modified copy of
`EdgeDeck/` to run `core_test` against it. Before the core was committed, nine
deliberate bugs were planted this way, one at a time: no freshness check after
a swap, the `?` marker ignored, packs ending after 2 s, no duplicate check, no
repair of a cut-off last line, capacity lost on a flight-controller reboot,
failsafe read as disarm, a link gap not counted as armed time, `current.tmp`
ignored. Every one made at least one test fail. For the screens, putting back
the `RIGHT` table from the frozen-screen bug makes four `ui_test` tests fail,
and building a screen into a box cleared in the same frame (an earlier design)
fails because its buttons lose their callbacks.
