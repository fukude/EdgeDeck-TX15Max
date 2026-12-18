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
  armed), BAT (this pack so far; named PACK until D24), LOG (history, this quad or all quads), GPS
  (only for models with a GPS sensor).
- **D10 Git.** Work on `main`; commit and push after every round so the repo
  always shows the current state.

## Round 2 (2026-12-14)

Open after this round: key mapping and the six function buttons (asked again in
round 3), arm detection fallback (explained again in round 3), how alert modes
are switched.

- **D11 Cell count**: detected when the quad connects, using LiHV limits (up to
  4.35 V per cell), then locked for that pack. Per-model `Cells` setting overrides
  it (0 = auto).
- **D12 Low-voltage thresholds** per cell and per model. Defaults: warning 3.5 V,
  critical 3.3 V for multi-cell packs; 3.3 V / 3.1 V for 1S. Voltage is averaged
  over 2 seconds so punch-out sag does not trigger alarms.
- **D13 Alerts**: pack voltage, link quality (LQ) and signal margin (RSSI above the
  receiver's limit at the current packet rate). Haptic pulses plus short tones;
  spoken numbers off by default. Warnings repeat every 15 s, critical every 5 s.
  Telemetry-lost and radio-battery alerts stay with EdgeTX. **Must include an easy
  way to mute alarms and switch to visual-only alerts** (for example for night
  flying); details in round 3.
- **D14 Log columns** (one row per pack): date, time, model, cells, armed time, arm
  count, mAh used, per-cell voltage at rest at the start / lowest under load / at
  rest at the end, max and average current, lowest LQ, lowest RSSI, worst signal
  margin, link drops, failsafes, packet rate, max TX power; for GPS quads start
  position, max altitude, max speed, max distance. Missing data stays empty. New
  columns only ever go at the end.
- **D15 Pack number and note**: optional, chosen after landing on the BAT screen.
  Pack number 1–30 with the wheel; note from a fixed list (OK, crash, test, bad
  pack). Both go into that pack's row. *Built as a slider 0–30, see D36.*
- **D16 When a row is written**: once, when the pack's session ends (link gone for
  20 s, or a freshly charged pack appears). A small checkpoint file is updated
  after every disarm; if the radio is switched off first, the row is written at
  the next power-on. The main log is only ever appended to. *Also saved every
  60 s while armed, see D35.*
- **D17 No LEDs.** EdgeDeck never touches the TX15 Max's RGB LEDs (gimbal rings or
  function-button LEDs).
- **D18 Name**: EdgeDeck, folder `/WIDGETS/EdgeDeck`; the README calls it the TX15
  Max edition and credits the original author.
- **D19 Docs**: README rewritten for users of this fork; upstream's technical
  README moved to `docs/upstream/`; `docs/ARCHITECTURE.md` describes the new
  design; `CHANGELOG.md` added. Done in round 2.

## Round 3 (2026-12-14)

- **D20 Keys** in full screen: PAGE▲/▼ switch screens, the wheel scrolls lists,
  ENTER opens details, RTN goes back, TELE jumps to FLY. SYS and MDL do nothing
  inside EdgeDeck (hold RTN to leave first). Touch targets at least 48 px (about
  7 mm; *built as 44–47 px, see D34*). The six function buttons SG–SL stay EdgeTX switches and keep whatever
  job the model gives them; EdgeDeck never receives them as key presses and
  never changes them, but can read one the pilot picks in its settings (D22).
- **D21 Arm detection**, in order: (1) Betaflight's flight-mode sensor: no marker
  means armed; `*`, `!` and `?` mean disarmed; `!FS!` (failsafe) counts as still
  armed. (2) A per-model *Arm switch* setting (the switch position you arm with),
  used only when the flight-mode sensor is missing. (3) Current above 1 A, only
  with a current sensor and neither of the above.
- **D22 Alert modes**: *Normal* (vibration and tones), *Silent* (vibration only),
  *Visual* (screen only: flashing red banner and colours). Switched by tapping
  the mode icon in the header on any screen, or optionally tied to one of the six
  function buttons in the settings. The mode stays until changed and applies to
  all quads. Tapping an active alert banner snoozes that alert for 30 s.
- **D23 FLY screen**. Disarmed: one large status line from Betaflight (READY /
  ARMING BLOCKED / WAITING FOR GPS / NO TELEMETRY), then checks for pack (cells,
  V/cell, full or used), link (LQ, packet rate), GPS satellites (GPS quads) and
  logging (OK or SD problem). Armed: three large tiles (V/cell coloured, armed
  time, LQ), a smaller row (signal margin, current and mAh if available, TX
  power), alert banner at the bottom when needed.
- **D24 BAT screen** (renamed from PACK to keep three-letter names): this pack's
  armed time, arm count, mAh, V/cell at start / lowest / now, lowest LQ, worst
  signal margin, link drops, failsafes; pack-number picker and note buttons
  (D15); a long-press *End pack* button for when automatic detection misses a
  battery swap.
- **D25 LOG screen**: totals for today and all time (packs, flight time); one
  line per pack (date and time, quad, armed time, lowest V/cell, note); toggle
  between this quad and all quads; ENTER or tap opens every recorded value.
- **D26 GPS screen** (GPS quads only): satellites, distance from home (home =
  position at the first armed fix), altitude, speed; last known position with
  its age, saved also when the link drops; a QR code of that position that opens
  in a phone's map app.
- **D27 Automatic screen switching**: arming jumps to FLY from any screen.
  Nothing else switches automatically.

## Round 4 (2026-12-14)

- **D28 Look: dark and understated**, matching the red TX15 Max without shouting.
  Colour appears only when something needs attention; everything else is black,
  grey and off-white. Proposed palette, to be checked on the simulator and the
  radio:

  | Role | Colour |
  | --- | --- |
  | Background | `#0B0B0C` near black |
  | Panels | `#17171A` |
  | Lines, inactive tabs | `#2A2A2F` |
  | Main text and numbers | `#E8E6E3` warm off-white |
  | Labels, secondary text | `#8C8A88` grey |
  | Accent: active tab, selection | `#8E1B24` dark red |
  | Ready (preflight checks only) | `#5E9E6B` muted green |
  | Warning | `#D69A2D` amber |
  | Critical (and the flashing banner) | `#E5484D` bright red, clearly lighter than the accent |

  The accent stays a setting, defaulting to the dark red.
- **D29 Link alert defaults** (per model, changeable): LQ warning 80 %, critical
  50 %; signal margin warning 10 dB, critical 5 dB above the receiver's limit.
- **D30 Voice** (when switched on) speaks the number and unit only ("3.4 volts",
  "45 percent", "4 dB"); words would need extra sound files on the SD card.
- **D31 Units: metric** (m, km/h).
- **D32 Clock fallback**: if the radio's date is unset or before 2025, packs are
  still logged with an empty date, and LOG orders those by position in the file.
- **D33 Build order**: core first (sensors, arm detection, pack sessions, log file
  and crash recovery) with rig tests for arming, battery swaps, link loss and
  switching the radio off mid-pack; then the four screens; then alerts. Each step
  is committed and pushed, with README and changelog kept current.

## Build notes: screens (2026-12-15)

Choices made while building FLY, BAT, LOG and GPS, where the rounds above left
the detail open or the build showed a better way. They can be changed like any
other decision.

- **D34 Touch targets 44–47 px** (amends D20): tabs 47 px high, buttons and LOG
  rows 44–46 px, about 6.5–7 mm. A full 48 px everywhere would fit only three LOG
  rows on a page instead of four. Every target is at least 56 px wide.
  *Confirmed by the user on 2026-12-15.*
- **D35 Saving while armed** (amends D16): the checkpoint file is also rewritten
  every 60 s while armed, and 3 s after the last change to the pack number or
  note. It is one line of about 150 bytes, written as a new file and then
  renamed: one small write a minute while flying, none while idle. If the radio
  is switched off mid-air, at most the last minute of that pack is lost.
- **D36 Pack number and note** (refines D15): the number is a slider from 0 to 30
  (0 means no number), dragged with a finger. The four notes are buttons; tapping
  the active note again clears it. Both can still be changed in the 20 s after
  unplugging, until the row is written.
- **D37 END PACK**: a tap only explains that it needs a hold; a long press ends
  the pack and writes its row. It is refused while armed.
- **D38 LOG list**: four packs per page with `<` and `>` buttons, because the
  PAGE keys switch screens (D20). The wheel moves between the buttons and rows
  and ENTER opens the one in focus (EdgeTX's own focus handling, not yet tried
  with a real wheel). The filter starts on *All quads*. flights.csv is read
  backwards in 1 KB pieces, three per refresh (one when that refresh is also busy
  with telemetry), so the newest packs show at once and the totals fill in. The
  list stays in memory until the model changes; packs logged meanwhile go on top
  without reading the file again.
- **D39 QR code**: drawn by EdgeTX itself (`lvgl.qrcode`, EdgeTX 2.11 and later)
  with a Google Maps link, `https://maps.google.com/?q=lat,lon`. The old Lua QR
  generator (`qrgen.lua`) is removed. A QR code cannot change once drawn, so it
  is redrawn when the screen opens, when *Update QR* is tapped, and when the first
  position arrives (not while armed).
- **D40 Last position on the SD card**: one small file per quad,
  `/LOGS/EdgeDeck/gps-<model>.txt`, written on the first fix, then when the quad
  has moved more than 20 m and 15 s have passed, and on disarm and link loss. At
  most four writes a minute, only while a GPS quad moves.
- **D41 Screen switching details**: PAGE▲/▼ skip GPS on quads without a GPS
  sensor (its tab stays, dimmed). When EdgeDeck is not full screen, the tab bar is
  replaced by the screen's name and *Hold ENTER to switch screens*.
- **D42 Screen errors never stop logging**: the screens load separately from the
  logging core. If a screen fails, EdgeDeck shows the error and keeps logging.
- **D43 Accent 0 means the default**: a model whose widget options were never
  opened has every option at 0, which as a colour is black. EdgeDeck reads 0 as
  the default dark red.

## Radio bring-up (2026-12-15)

The TX15 Max arrived with EdgeTX 2.12.2 and ExpressLRS 4.1.0 (2.4 GHz, 333 Hz)
and no SD card; it uses its 4 GB onboard storage. The old radio was a RadioMaster
Pocket on ExpressLRS 3.1 with no per-quad models, so every receiver runs 3.x.

- **D44 Firmware and reset**: EdgeTX updated to 2.12.6 (latest stable, UF2) before
  anything else, then a factory reset (clear `RADIO/` and `MODELS/`). No
  comparison with the old settings.
- **D45 ExpressLRS 3.x for now**: the TX15's module goes back from 4.1.0 to
  **3.6.4**, the newest 3.x, to match the fleet's receivers. ExpressLRS 4 brings
  more telemetry bandwidth, steadier syncing and better dynamic power, but no
  claimed range or latency gain, and it would mean reflashing every receiver and,
  for whoops with receivers built into the flight controller, Betaflight 2026.06.
  Going below 3.6 would also need the LR1121 chip's own firmware downgraded by
  hand (ExpressLRS 3.6.0 notes). Revisit when the fleet moves to 4.x.
- **D46 Switches, same on every quad**: arm on **SD** (CH5; armed only with SD
  fully down, up and middle are disarmed). Flight modes on **SA** (CH6): up
  Horizon, middle Angle, down Air (acro with airmode). SA–SD are 3-position
  switches; SE latches and SF is momentary. **SC** is on CH7 (AUX3), added
  2026-12-17; its function is chosen per quad in Betaflight.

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

## Interface round (2026-12-15)

- **D47 Richer, still minimal** (asked for by the user after the first day on
  the radio: "a bit richer while still keeping the minimalistic look", no
  clutter). My choices, open to change:
  - Colour moves from the text to small markers and thin gauges: values are
    off-white, a marker at the row's left edge carries the state. Text turns
    amber or red only when something is wrong (refines D28).
  - Gauges for V/cell, LQ and satellites. The voltage gauge runs from the
    critical voltage to 4.20 V; it is not a battery percentage.
  - FLY armed also shows the lowest V/cell and LQ so far, the flight mode, and
    a voltage trace of the whole pack. The trace's bottom edge is the critical
    voltage. The LINK LOST banner takes its place.
  - BAT shows the same trace next to start, lowest and current V/cell.
  - LOG rows have a marker: amber for a pack below the critical voltage or noted
    BAD PACK, red for CRASH. FLY's LOG line adds the last pack's time and lowest
    V/cell.
  - The header shows the radio's battery as a symbol with its voltage.
  - The borders of buttons and the slider's colour come from the EdgeTX theme,
    which EdgeDeck does not change.
- **D48 LED extras stay outside EdgeDeck**: the user wants no LED features in
  EdgeDeck, but asked for a throttle bar on the six buttons. It is a separate
  EdgeTX RGB script in `extras/`, installed only if wanted. The Meteor75 is the
  first model to use it (2026-12-18), with `rings.lua` for the stick rings,
  because EdgeTX's own colour scripts paint over the buttons.
- **D49 Alerts as built** (2026-12-17; D13, D22, D29 and D30 left these open, my
  choices, open to change):
  - Only while armed with the link up.
  - Told apart without looking: the pack is a pair of falling tones, the link
    short high pips; a warning is one long vibration, critical is three short
    ones and twice the tones. LQ and signal margin share the link's signal.
  - The mode is a word in the header (SOUND, VIBRATE, VISUAL), not an icon: D22's
    names *Normal* and *Silent* say less about what they do.
  - A snoozed alert speaks up again before its 30 s are over if it gets worse.
  - An alert keeps the screen lit in every mode; on another screen it colours the
    FLY tab.
  - If the alerts fail, logging goes on and the header says NO ALERTS in red.
