# Contributing to EdgeDeck (TX15 Max edition)

EdgeDeck runs inside EdgeTX on a radio people fly with. A change that is merely
wrong in a desktop app can, here, cost someone their flight logs or add load to
the radio mid-flight. The rules below exist for that reason.

## Before you change anything

- Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (constraints and rules) and
  [docs/DECISIONS.md](docs/DECISIONS.md) (what has been decided and why).
- Behaviour changes need a decision first. Open an issue, or in Claude Code run
  `/grill-me` in this repo to work the question through, and record the outcome
  in `docs/DECISIONS.md` with the next free D-number.

## Running the tests

You need Lua 5.3, the version EdgeTX uses. See
[docs/TESTING.md](docs/TESTING.md) for Windows and Linux/macOS setup.

```sh
tests/run.sh                    # default suite: core_test
tests/run.sh confirm_upstream   # reproduce the upstream bugs
tests/run.sh upstream_harness   # upstream's own tests, on its frozen code
```

The rig counts every Lua instruction the widget executes and raises EdgeTX's
"CPU limit" error at the same point the radio would. Tests should assert the
worst-case instructions per call, not only the result.

## Rules for code

1. **Read-only toward the radio.** No model, mixer, RF or LED changes; no
   `crossfireTelemetryPush/Pop`.
2. **Stay under 10,000 instructions per call**, worst case, including LVGL
   callbacks: half of EdgeTX's limit. Work that can take longer (reading the
   log) is split across calls.
3. **Never rewrite the flight log.** `/LOGS/EdgeDeck/flights.csv` is only
   appended to. Other files are replaced via a new file plus `rename()`.
4. **No LVGL getter callbacks for live values**, no `lvgl.dialog`, no
   `textEdit`. A screen is built once, at the top level (never into a parent
   object), and rebuilt only when the screen changes (a tap, a key, or the jump
   to FLY on arming) or the user asks for it, never by itself while armed. Live
   values are set by `ui/kit.lua`'s view helpers, only when they change. The
   reasons are in `docs/ARCHITECTURE.md`, "LVGL rules".
5. **Timers use `getTime()`**, never counts of calls.
6. **Wrap EdgeTX calls that can fail**, and never retry a failure in a loop.

## Testing order

1. Desktop rig (`tests/run.sh`).
2. EdgeTX Companion simulator with the TX15 profile, for layout, touch and keys.
3. The radio on the bench, props off, disarmed.
4. Flying.

Say in the pull request how far down this list a change has been tested.

## Project layout

- `EdgeDeck/`: the widget, copied to `/WIDGETS/EdgeDeck/` on the SD card:
  `main.lua`, the logging core in `core/`, and the screens in `ui/`
  (`shell.lua` for the header, tabs and input; one file per screen; shared
  layout and colours in `kit.lua`).
- `tests/`: desktop rig, scenario tests, the log replay tool and the
  upstream bug report generator. `tests/sim/` drives the EdgeTX simulator on
  Windows (see `docs/TESTING.md`). `tests/upstream/` holds upstream's widget,
  frozen, for that report.
- `docs/`: decisions, architecture, plan, setup, testing, reports; `upstream/`
  keeps upstream's technical README.
- `examples/`: example files the widget writes, generated on the rig with
  made-up positions.

## Pull requests

- Keep unrelated refactors out of a fix or feature.
- Update `CHANGELOG.md` under *Unreleased* for anything a user would notice.
- Update the README and `docs/` when behaviour or setup changes.
- Never commit real flight logs or coordinates; use `examples/`.
