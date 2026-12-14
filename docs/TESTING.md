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
- **The screen.** An LVGL mock that records objects and keeps label text
  current, so tests can assert what is on screen.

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
| `prep_model.lua` | Gives a fresh simulator model an App mode screen with EdgeDeck and no start-up warnings. |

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
  (`CORNER_W`, `CORNER_H` in `main.lua`). A long press (Enter held) makes the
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

## Running

Windows (no Lua installed): put the prebuilt Lua 5.3.6 binaries from
[LuaBinaries](https://sourceforge.net/projects/luabinaries/files/5.3.6/Tools%20Executables/)
(`lua-5.3.6_Win64_bin.zip`, MD5 `21ffbc3b2033e5c83630c03f912dadcf`) in
`.tools/lua53/`. The folder is git-ignored; delete it to uninstall.

Linux/macOS: install Lua 5.3 from your package manager (`lua5.3`).

Then, from the repo root:

```sh
tests/run.sh                    # default: core_test
tests/run.sh core_test          # logging core: whole flights, scenario by scenario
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
ignored. Every one made at least one test fail.
