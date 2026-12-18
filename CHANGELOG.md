# Changelog

All notable changes to the TX15 Max edition of EdgeDeck. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). This fork starts from
upstream EdgeDeck at commit `c3ebdc0` (V0.1 plus TX16S MK3 support).

## [Unreleased]

The TX15 Max rewrite is complete in its first form: the logging core, the four
screens and the alerts are built, rig-tested and have run in the EdgeTX 2.12.6
TX15 simulator. It runs and logs packs on a real TX15 Max (since 2026-12-15);
the alerts are still to be judged in flight.

### Added
- Alerts (`EdgeDeck/core/alerts.lua`, D49): low pack, weak link and low signal
  margin while armed, by vibration, tones and a banner on FLY. Warnings repeat
  every 15 s, critical alerts every 5 s. Three modes (SOUND, VIBRATE, VISUAL),
  changed by a tap in the header or with a switch and kept in
  `/LOGS/EdgeDeck/alertmode.txt`; a tap on the banner quiets an alert for 30 s.
  Optional spoken numbers. An active alert keeps the screen lit. A fault in the
  alerts cannot stop logging.
- `tests/alert_test.lua`: 19 tests. The rig now rejects fractional numbers in
  `playTone`, `playHaptic` and `playNumber`, as EdgeTX does.
- Setup guide: alerts, and replacing EdgeTX's system sounds.
- Setup guide: SC on CH7 (AUX3), and why CH5 must read −100 while disarmed.
- `extras/SCRIPTS/RGBLED/thrbar.lua`: a throttle bar on the six buttons above the
  screen, as a separate EdgeTX RGB script (D48). EdgeDeck itself controls no LEDs.
- `extras/SCRIPTS/RGBLED/rings.lua`: red stick rings, white while SD is down,
  without touching the buttons. The setup guide wrongly said that EdgeTX's `red`
  script can run next to the throttle bar; it covers the bar.
- A richer look that stays understated (D47): state markers and thin gauges
  instead of coloured text, the lowest V/cell and LQ and the flight mode while
  armed, and a voltage trace of the whole pack on FLY and BAT
  (`EdgeDeck/ui/trace.lua`). The trace is only drawn, never logged, and a fault
  in it cannot stop logging.
- The four screens (`EdgeDeck/ui/`), in the App mode layout with a header
  (model, radio battery, clock) and a tab bar. Hold ENTER for full screen;
  then PAGE switches screens and TELE jumps to FLY. Arming jumps to FLY.
  - FLY: before arming, one status line (READY, ARMING BLOCKED, WAITING FOR
    GPS, NO TELEMETRY, FAILSAFE) and checks for pack, link, GPS and logging;
    while armed, large V/cell, armed time and LQ with margin, current, mAh
    and TX power, and a banner for link loss and failsafe.
  - BAT: this pack's numbers, a pack number slider (0–30), note buttons (OK,
    CRASH, TEST, BAD PACK) and a long-press END PACK, refused while armed.
  - LOG: today's and all-time totals, four packs per page, newest first, a
    filter for this quad or all quads, and a detail view with every value.
    The log is read backwards in the background, so the newest packs show at
    once even with thousands of rows.
  - GPS: satellites, altitude, speed, distance from home, the last position
    with its age, and a QR code with a Google Maps link. The last position is
    kept per quad in `/LOGS/EdgeDeck/gps-<model>.txt`.
- Pack number and note columns are filled from BAT.
- Saving while armed: the open pack is saved every 60 s, so a radio switched
  off mid-air loses at most the last minute. A pack number or note is saved
  3 s after the last change.
- Decisions D34–D43 (build notes for the screens) in `docs/DECISIONS.md`.
- `tests/ui_test.lua`: 21 tests of what each screen shows, taps and holds,
  and cost, including a 5,000-row log read in the background. The rig's LVGL
  now rejects what EdgeTX's `lvgl.build` rejects and models the frozen screen
  described under Fixed. Shared test setup moved to `tests/world.lua`.
- `tests/sim/tour.ps1`: walks the simulator through every screen with keys and
  taps. Screenshots in `docs/screens/`.
- Logging core (`EdgeDeck/core/`): telemetry snapshot every 200 ms
  (`sensors.lua`), ELRS 3.x and 4.x packet rates with receiver sensitivity and
  signal margin (`link.lua`), LiHV-aware cell count and 2 s voltage average
  (`pack.lua`), arm detection and one log row per battery pack (`session.lua`),
  append-only `/LOGS/EdgeDeck/flights.csv` with checkpoint and recovery after
  the radio is switched off mid-pack (`logstore.lua`). Behaviour details:
  `docs/ARCHITECTURE.md`, "How the core behaves".
- New `EdgeDeck/main.lua`: settings in their final order, one shared app for
  all EdgeDeck instances. In a zone smaller than the screen it asks for the
  App mode layout.
- `tests/core_test.lua`: 37 scenario tests through whole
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
- The temporary preview screen is replaced by the four screens. Lessons from
  it carried over: nothing important in the top-left corner, where EdgeTX
  draws its menu button in App mode, and no dark-red text on black.
- Screens and logging load separately: a screen error shows a message and
  logging continues.
- `tests/sim/prep_model.lua` writes EdgeDeck's default settings into the model,
  and an Accent setting of 0 (black) now means the default dark red.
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
- After **Delete all** and **Discover new** on the active model, EdgeDeck kept
  reading the old sensor ids until the radio restarted, and a flight could go
  unlogged. It now looks all sensors up again every 10 s.
- FLY showed a green READY on Betaflight 4.5 and older while the quad refused to
  arm (`!ERR*`, up to 4.4) or had no GPS fix yet (`WAIT*`). It now shows ARMING
  BLOCKED and WAITING FOR GPS. Logging was not affected.
- Documentation: Betaflight has no `crsf_telemetry_mode` setting. The `FM`
  sensor is sent by default; the setting to check is `telemetry_disabled_mode`.
- Upstream bugs fixed by the new core (rig-tested): log rewritten and truncated
  on the first disarm after power-on (B1), wrong ELRS packet rates (B2), timers
  that counted calls instead of time (B3), fully charged LiHV packs not
  detected (B4), no model name in the log (B5), disarmed quads with Betaflight's
  `?` marker counted as armed (B10).

- A frozen radio screen when opening LOG, found in the simulator before it was
  ever committed. A field list named `RIGHT` hid the `RIGHT` alignment
  constant, `lvgl.build` raised an error inside a parent box, and EdgeTX then
  kept building into a deleted object. Screens are now built only at the top
  level, and the rig catches both parts.

### Removed
- `docs/.DS_Store`.
- `EdgeDeck/qrgen.lua` (upstream's Lua QR generator): EdgeTX draws QR codes
  itself since 2.11.
