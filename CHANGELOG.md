# Changelog

All notable changes to the TX15 Max edition of EdgeDeck. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). This fork starts from
upstream EdgeDeck at commit `c3ebdc0` (V0.1 plus TX16S MK3 support).

## [Unreleased]

The TX15 Max rewrite is under way: the logging core is built, rig-tested and
has run in the EdgeTX 2.12.6 TX15 simulator; the screens and alerts are not
built yet. Nothing has run on a radio.

### Added
- Logging core (`EdgeDeck/core/`): telemetry snapshot every 200 ms
  (`sensors.lua`), ELRS 3.x and 4.x packet rates with receiver sensitivity and
  signal margin (`link.lua`), LiHV-aware cell count and 2 s voltage average
  (`pack.lua`), arm detection and one log row per battery pack (`session.lua`),
  append-only `/LOGS/EdgeDeck/flights.csv` with checkpoint and recovery after
  the radio is switched off mid-pack (`logstore.lua`). Behaviour details:
  `docs/ARCHITECTURE.md`, "How the core behaves".
- New `EdgeDeck/main.lua`: settings in their final order, one shared app for
  all EdgeDeck instances, and a temporary preview screen (link, arm state,
  pack, log status). In a zone smaller than the screen it asks for the App
  mode layout.
- `tests/core_test.lua` (the default suite): 34 scenario tests through whole
  flights, battery swaps, crashes, failsafes, link losses, model changes,
  power cuts at every step of a log write, a damaged log, an unset clock, SD
  errors and a 5,000-row log, each under the instruction limit. Nine planted
  bugs were each caught by at least one test.
- `flights.csv` column reference in `docs/ARCHITECTURE.md`, and
  `examples/flights.example.csv` generated on the rig (made-up positions).
  Upstream's example files moved to `tests/upstream/examples/`.
- Desktop test rig (`tests/rig/`, `tests/run.sh`): runs the widget on Lua 5.3
  under EdgeTX's exact per-call instruction limit, with a simulated SD card,
  telemetry, clock and LVGL. See `docs/TESTING.md`.
- `tests/confirm_upstream.lua` and its report
  `docs/reports/upstream-baseline.md`: upstream bugs reproduced on a simulated
  TX15, including silent log loss on the first disarm after power-on (B1) and
  disarmed GPS quads counted as armed (B10).
- Research and plan (`docs/TX15MAX_PLAN.md`), design decisions
  (`docs/DECISIONS.md`), planned architecture (`docs/ARCHITECTURE.md`) and radio
  setup guide (`docs/RADIO_SETUP.md`).
- `grill-me` and `grilling` skills (MIT, Matt Pocock) in `.claude/skills/`.
- Design rounds 1–4 recorded as decisions D1–D33 (PACK screen renamed BAT; dark,
  understated black/grey/dark-red theme; metric units).
- docs/TESTING.md: EdgeTX Companion 2.12.6 simulator (TX15) for visual checks.
- Simulator runs without clicking (`tests/sim/`): scripts that drive the
  EdgeTX simulator on Windows, a one-pack telemetry log (`flight_4s.csv`) and
  its generator, and a model preparation script. A replayed flight through the
  real firmware logged the same row as the rig (CRSF's 0.1 V / 0.1 A rounding
  aside), and a pack open at a simulated power cut was recovered at the next
  start. Results in `docs/TESTING.md`.
- `tests/run.sh replay <log.csv>`: plays an EdgeTX telemetry log (from the
  radio's `/LOGS` or made for the simulator) through EdgeDeck on the rig and
  prints the `flights.csv` it produces.

### Changed
- Preview screen: title and subtitle moved right of the top-left corner, where
  EdgeTX draws its menu button in App mode; the title is off-white instead of
  the dark-red accent, which was hard to read on black (found in the
  simulator).
- docs/RADIO_SETUP.md: sensor discovery is required once per model; EdgeTX
  never adds sensors on its own.
- README rewritten for the TX15 Max edition. Upstream's technical README moved
  to `docs/upstream/README_technical.md`.
- CONTRIBUTING and SECURITY updated for this fork.
- **Widget settings changed completely** (new names and order). EdgeTX stores
  settings by position, so re-enter them after installing this version.
- Logs moved from `/WIDGETS/EdgeDeck/sessions.log` to
  `/LOGS/EdgeDeck/flights.csv` (CSV, one row per pack, with the model name).
  Upstream's `sessions.log` is not read or changed.
- Upstream's widget and its contract tests moved to `tests/upstream/` (frozen,
  for the bug report); `tests/edgetx_widget_harness.lua` is now
  `tests/upstream_harness.lua`.
- Test rig closer to the radio: unknown sources and all telemetry while the
  link is down read 0, `getRSSI()`, `getSourceValue()` with freshness,
  `getSwitchValue()`, real widget option type numbers, float32 GPS
  coordinates, restart with the same SD card later in the day. Widget code is
  recognised by chunk name instead of folder name. Upstream's report was
  regenerated with it; its conclusions are unchanged.

### Fixed
- Documentation: Betaflight has no `crsf_telemetry_mode` setting. The `FM`
  sensor is sent by default; the setting to check is `telemetry_disabled_mode`.
- Upstream bugs fixed by the new core (rig-tested): log rewritten and truncated
  on the first disarm after power-on (B1), wrong ELRS packet rates (B2), timers
  that counted calls instead of time (B3), fully charged LiHV packs not
  detected (B4), no model name in the log (B5), disarmed quads with Betaflight's
  `?` marker counted as armed (B10).

### Removed
- `docs/.DS_Store`.
