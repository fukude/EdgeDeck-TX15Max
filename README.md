# EdgeDeck: TX15 Max edition

A flight dashboard and pack logger for the **RadioMaster TX15 Max**, running as an
EdgeTX Lua widget. It shows what your quad is doing on the radio's 480×320 screen,
warns you by vibration and tones when the pack or the link gets weak, and keeps a
log of every battery pack you fly.

Made for Betaflight quads on ExpressLRS. Analog and DJI quads behave the same here:
both send Betaflight telemetry to the radio through the ELRS receiver.

Based on [EdgeDeck](https://github.com/ehpankaj/EdgeDeck) by
[Pankaj kumar Prajapat](https://github.com/ehpankaj), which targets the TX16S.

## Status: in development, not ready to use

- The design is settled: [docs/DECISIONS.md](docs/DECISIONS.md).
- **Built: the logging core, the four screens and the alerts.** Telemetry, arm
  detection, one log row per battery pack, recovery after the radio is switched
  off mid-pack, the FLY, BAT, LOG and GPS screens, pack numbers and notes, and
  alerts for a low pack and a weak link. It passes 79 tests on a desktop rig
  that simulates the TX15 and EdgeTX's processing limit; the busiest call uses
  about 40 % of it.
- **Run in the EdgeTX simulator; starts on a real TX15 Max (2026-12-15), but no
  flight has been logged on the radio yet.** In EdgeTX 2.12.6's TX15
  simulator (the real firmware on a PC) it logged a replayed 4S flight with
  the same values as the rig, recovered a pack after a simulated power cut,
  and all four screens and the alerts worked with keys and taps
  ([results](docs/TESTING.md#what-the-simulator-showed-2026-12-15-the-four-screens)).
  The simulator neither vibrates nor proves how loud a tone is in the field.
  Don't install it on a radio you fly with yet.
- Upstream's original code is kept in `tests/upstream/` only to document its
  bugs: on a simulated TX15 its first disarm after power-on can silently delete
  older log entries ([report](docs/reports/upstream-baseline.md)). The new
  core never rewrites its log.
- There is no release yet. [CHANGELOG.md](CHANGELOG.md) tracks progress.

## What it does

Everything below is built. None of it has been proven in flight yet.

### Screens

| Screen | What it shows |
| --- | --- |
| **FLY** | Preflight checks while disarmed; large live numbers while armed. |
| **BAT** | This pack so far. After landing you can pick a pack number and a note (OK, crash, test, bad pack). |
| **LOG** | Every pack you flew, newest first, for this quad or all quads, with details for each. |
| **GPS** | Only for quads with GPS: last known position and a QR code for your phone. |

EdgeDeck uses the whole screen (EdgeTX *App mode* layout) and shows the radio
battery, the clock and the model name itself. Hold ENTER to give it the keys
and touch; then PAGE switches screens, TELE jumps to FLY, and every touch
target is at least 44 px high. The wheel and ENTER should work the buttons too
(EdgeTX's own focus handling); that is not tried yet.

Screenshots from the EdgeTX simulator (TX15, real firmware), during a replayed
flight:

| | |
| --- | --- |
| ![FLY before arming](docs/screens/fly_ready.png) | ![FLY while armed](docs/screens/fly_armed.png) |
| ![FLY with the link lost](docs/screens/fly_linklost.png) | ![BAT](docs/screens/bat.png) |
| ![LOG](docs/screens/log.png) | ![One pack in LOG](docs/screens/log_detail.png) |
| ![GPS](docs/screens/gps.png) | ![Not full screen](docs/screens/view_mode.png) |
| ![A warning](docs/screens/alert_warning.png) | ![A critical alert](docs/screens/alert_critical.png) |

The positions are made up by the simulator.

### Alerts

- Pack voltage per cell, averaged over 2 seconds so punch-outs don't trigger it,
  with thresholds set per quad. Cell count is detected automatically, LiHV
  included.
- Link quality, and signal margin: how far the signal is above the receiver's
  limit at the current packet rate.
- Only while armed. Warnings repeat every 15 s, critical alerts every 5 s.
- Vibration plus short tones, different for pack and link; spoken numbers
  optional. Tap the word in the header to change between SOUND, VIBRATE and
  VISUAL (screen only), or put it on a switch. Tap an alert's banner to quiet it
  for 30 s.
- EdgeTX keeps doing its own telemetry-lost and radio-battery alarms.

### Logs

- One file for all quads: `/LOGS/EdgeDeck/flights.csv`, one row per battery
  pack. It opens in any spreadsheet.
- Each row: date, time, quad, cells, armed time, arm count, mAh used, voltage per
  cell (start, lowest under load, end), current, link lows, link drops,
  failsafes, packet rate, TX power, pack number and note, and for GPS quads
  position, altitude, speed and distance.
- The file is only ever added to, never rewritten. It lives outside the widget
  folder, so updating EdgeDeck can't touch it. If the radio is switched off
  before the pack is unplugged, the row is written at the next power-on.
- While you fly, the open pack is saved once a minute: a single line, so the
  SD card and the radio barely notice, and a radio switched off mid-air loses
  at most the last minute.
- Column reference: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#flightscsv-columns-format-1).

## Requirements

- RadioMaster TX15 Max. Other radios are not supported by this fork; use
  [upstream EdgeDeck](https://github.com/ehpankaj/EdgeDeck) on a TX16S.
- EdgeTX 2.12.6 or 3.0.
- An ExpressLRS receiver with telemetry, on a Betaflight flight controller.
- One EdgeTX model per quad, with telemetry sensors discovered:
  [docs/RADIO_SETUP.md](docs/RADIO_SETUP.md).

## Safety

- EdgeDeck only reads telemetry. It never changes model settings, mixers, RF
  settings or LEDs.
- EdgeTX stops a widget that uses too much processing time in one go. EdgeDeck is
  designed to stay below half of that limit at all times, and every change is
  checked against it on a desktop test rig before it goes near a radio.
- If a screen hits an error, EdgeDeck shows the message and keeps logging. If
  the logging itself fails, EdgeDeck stops its own work and shows the message.
  Either way the control link carries on, as it does when EdgeTX disables a
  failed widget. A widget that overloads the radio badly enough can still
  crash it (EdgeTX issue [#7819](https://github.com/EdgeTX/edgetx/issues/7819):
  a TX16S MK3 restarting into Emergency Mode in flight under a heavy dashboard
  at about 95 % CPU), which is why EdgeDeck keeps its work strictly limited.

## Install

Not yet. Installation steps will be here with the first TX15 release.

## For developers

| Document | Contents |
| --- | --- |
| [docs/DECISIONS.md](docs/DECISIONS.md) | Every design decision, numbered. |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | How the rewrite is built, and the limits it must respect. |
| [docs/TX15MAX_PLAN.md](docs/TX15MAX_PLAN.md) | Research: TX15 hardware, EdgeTX internals, ELRS tables, upstream bugs, roadmap. |
| [docs/TESTING.md](docs/TESTING.md) | The desktop rig that runs the widget under EdgeTX's real limits. |
| [docs/RADIO_SETUP.md](docs/RADIO_SETUP.md) | Radio and quad setup. |
| [CONTRIBUTING.md](CONTRIBUTING.md) | How to work on the code. |

The widget is in `EdgeDeck/` (`main.lua`, logging core in `EdgeDeck/core/`,
screens in `EdgeDeck/ui/`).
Run the tests with `tests/run.sh` (needs Lua 5.3; see docs/TESTING.md). Design
questions are worked through with the `grill-me` skill in `.claude/skills/`.

## Credits and license

- [EdgeDeck](https://github.com/ehpankaj/EdgeDeck) by Pankaj kumar Prajapat:
  the original widget. MIT License. (Its Lua QR generator is no longer used:
  the GPS screen draws its QR code with EdgeTX's own.)
- `grill-me` and `grilling` skills by
  [Matt Pocock](https://github.com/mattpocock/skills). MIT License.

This fork is released under the MIT License; see [LICENSE](LICENSE).
