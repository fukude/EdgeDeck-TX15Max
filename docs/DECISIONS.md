# Design decisions

The TX15 Max design is settled in rounds of questions (the `grill-me` skill in
`.claude/skills/`). Each decision gets an ID so code, docs and later rounds can
refer to it. Facts about the radio and firmware live in `TX15MAX_PLAN.md`.

## Before round 1 (2026-12-14)

- **D1 TX15 Max only.** Drop the TX16S and TX16S MK3 layouts and the EdgeTX 2.11
  legacy LVGL path.
- **D2 Rewrite where needed.** Keep what works, redo what the TX15 or the bugs
  demand. Logs are the priority. Never risk the radio: no RF, mixer or model
  changes, and every call stays well inside EdgeTX's CPU budget.

## Round 1 (2026-12-14)

- **D3 Firmware.** EdgeTX 2.12.6 and 3.0. Features only 3.0 has (CPU-load reading,
  haptic strength) are used only when present. 2.11 is not supported.
- **D4 Full screen only.** EdgeDeck is designed for the whole 480×320 screen, set
  up as an *App mode* layout. In any smaller zone it shows a short note saying so.
  The EdgeTX top bar is hidden in App mode, so EdgeDeck shows the radio battery,
  the clock and the model name itself.
- **D5 One EdgeTX model per quad.** Setup steps: `RADIO_SETUP.md`.
- **D6 Logs live in `/LOGS/EdgeDeck/`**, outside the widget folder, so installing
  or removing a widget version never touches them.
- **D7 One log file for all quads**: an append-only CSV with a header row and a
  model column, readable in a spreadsheet. The widget only ever adds lines; it
  never rewrites the file (rewriting is what loses upstream's logs, bug B1).
- **D8 One log entry per battery pack**: from the first arm until the pack is
  unplugged, including how many times the quad was armed.
- **D9 Four screens**: FLY (preflight checks while disarmed, live data while
  armed), PACK (this pack so far), LOG (history, this quad or all quads), GPS
  (only for models with a GPS sensor).
- **D10 Git.** Work on `main`; commit and push after every round so the repo
  always shows the current state.

### Fleet (facts from the user, round 1)

| Quad | Video | GPS | Packs |
| --- | --- | --- | --- |
| DarwinFPV BabyApe III Pro (3.5") | analog | yes | LiHV, 4S |
| BetaFPV Meteor75 Pro | ? | no | LiHV |
| BetaFPV Air65 | analog | no | LiHV |
| Custom 85 mm | analog | no | LiHV |

One quad flies a DJI O4 Wide air unit. Current sensors: unknown. Telemetry
discovery: not done yet. Radio-side, analog and DJI quads look the same: both send
Betaflight telemetry through the ELRS receiver.
