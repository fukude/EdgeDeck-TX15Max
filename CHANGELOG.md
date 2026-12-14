# Changelog

All notable changes to the TX15 Max edition of EdgeDeck. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). This fork starts from
upstream EdgeDeck at commit `c3ebdc0` (V0.1 plus TX16S MK3 support).

## [Unreleased]

The widget code in `EdgeDeck/` is still upstream's, unchanged. Everything below
is groundwork for the TX15 Max rewrite.

### Added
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

### Changed
- README rewritten for the TX15 Max edition. Upstream's technical README moved
  to `docs/upstream/README_technical.md`.
- CONTRIBUTING and SECURITY updated for this fork.

### Fixed
- Documentation: Betaflight has no `crsf_telemetry_mode` setting. The `FM`
  sensor is sent by default; the setting to check is `telemetry_disabled_mode`.

### Removed
- `docs/.DS_Store`.
