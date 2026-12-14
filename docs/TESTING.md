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
