# Setting up the radio and quads for EdgeDeck

For a RadioMaster TX15 Max flying Betaflight quads over ExpressLRS. Ours arrived
in December 2026 with EdgeTX 2.12.2 and ExpressLRS 4.1.0 on its internal module
(2.4 GHz, 333 Hz). Early reviews mention EdgeTX 3.0 and ExpressLRS 3.5.5, so
check yours. Menu names below are taken from the EdgeTX 2.12.6 and ExpressLRS
4.1 source code and have not been checked on a real TX15 yet.

## 0. A new radio: firmware, storage, backup and reset

**Firmware first.** Update to the latest stable EdgeTX before setting anything
up; EdgeDeck is built and tested on 2.12.6. The TX15 (an STM32H7 radio) updates
by copying one UF2 file, which brings the bootloader up to date as well
([EdgeTX manual](https://manual.edgetx.org/installing-and-updating-edgetx/updating-your-stm32h7-radio)):

1. Download `edgetx-firmware-v2.12.6.zip` from the
   [release page](https://github.com/EdgeTX/edgetx/releases/tag/v2.12.6) (SHA-256
   `cd53d4c03c2bc97dc9cf3007b7148a0462193151e333b05045ecc26fe694eb40`) and take
   `tx15-d218bfe.uf2` out of it. The TX15 Max uses the TX15 file.
2. Charge the radio. Switch it off.
3. Hold both horizontal trims inward (towards the middle of the radio) and
   press the power button: the radio starts in its bootloader.
4. Connect it with a USB-A to USB-C cable (not C-to-C). A drive named
   `EDGETX_UF2` appears.
5. Copy the `.uf2` file onto that drive. The radio's screen shows the progress.
   Do not unplug while it runs.
6. When it is done, eject the drive and unplug. The radio restarts with the new
   firmware and bootloader. Check **SYS → Version**.

If the `EDGETX_UF2` drive runs out of space, EdgeTX suggests DFU mode with
Companion 2.12 or later (**Radio → Write Firmware to Radio**), or asking on its
Discord for a recovery file. The update does not touch the storage contents
(settings, models, sounds, scripts).

**Storage.** The TX15 Max has 4 GB of onboard flash (about 3.6 GB usable). No
SD card is needed: the firmware drives the onboard chip exactly like an SD card
(`diskio_sdio.cpp`: SDMMC1 onboard, SDMMC2 for the card slot), with the same
folders (`RADIO`, `MODELS`, `WIDGETS`, `SCRIPTS`, `SOUNDS`, `LOGS`). A microSD
card in the slot replaces the onboard storage while it is inserted, so settings,
models and logs on the onboard flash are not visible then.

**Reaching it from a PC.** Connect a USB-A to USB-C cable (EdgeTX's H7
instructions advise against C-to-C) and choose **USB Storage** on the radio. The
storage appears as a drive.

**Backup.** Copy the whole drive to a folder on the PC before changing
anything. That copy is also the way back if something goes wrong.

**Factory reset.** EdgeTX keeps all radio settings in `RADIO/` and all models in
`MODELS/`; there is no reset menu. To reset:

1. Back up the drive (above).
2. Delete everything inside `RADIO/` and `MODELS/` (keep the folders), eject the
   drive and unplug.
3. Power on. EdgeTX shows three STORAGE warnings (**Unable to read valid radio
   settings**, **Missing or bad radio data**, **Storage preparation**; confirm
   each), creates defaults and asks for calibration:
   sticks and pots centred, ENTER, then every stick to all corners and both pots
   end to end, ENTER.
4. Long-press **SYS** for **Radio Setup** and set:
   - **Date** and **Time** (the log uses them);
   - **Mode**: the reset sets Mode 1 (official EdgeTX builds have no other
     default). Most FPV pilots fly Mode 2, throttle on the left stick;
   - **Default channel order**: the reset sets RETA. Betaflight expects **AETR**.
     New models take their stick channels from this setting, so set it before
     creating models.
5. Optional: compare the new `RADIO/radio.yml` with the backup's, and put back
   any hardware setting the factory had set differently (switch types, pots,
   internal module).

Sounds, scripts and themes on the drive stay as they are.

**Keys in EdgeTX 2.12** (defaults, from `datastructs_radio.cpp`): **MDL** opens
Model Setup (PAGE keys move through its tabs: Mixes, Outputs, Telemetry …),
long **MDL** opens Manage Models, **SYS** opens Tools (ExpressLRS is there), long
**SYS** opens Radio Setup, **TELE** opens Screen 1's setup, long **TELE** opens
the channel monitor. The EdgeTX button at the top left opens the quick menu with
all of these.

**ExpressLRS versions must match.** The first number of the version (3.x, 4.x)
has to be the same on the radio's module and on every receiver, or they never
connect. Our TX15 Max came with 4.1.0 on its module; receivers on 3.x need either
the module moved to 3.5.x or the receivers updated to 4.x. Receivers built into
a flight controller (SPI receivers, common on whoops) get their ExpressLRS
version from Betaflight, so check what your Betaflight version supports before
choosing.

Sections 1–3 are done once per quad; each takes a few minutes.

## 1. One EdgeTX model per quad

EdgeDeck keeps cell count, alert thresholds and log entries per EdgeTX model, and
the model name is what the log shows. One model shared by several quads mixes
their logs and settings.

1. Finish one quad's model first: name, arm switch, modes, rates.
2. Long-press **MDL** to open **Manage Models**. Select that model and choose
   **Duplicate model**. Do this once for each remaining quad.
3. Rename each copy in **Model Setup → Name** after its quad. Keep names short
   and unique, for example `BabyApe`, `Meteor75`, `Air65`, `TS85`. The name goes
   into every log line.
4. Give each model its own receiver number in
   **Model Setup → Internal RF → Receiver No.** (for example 1, 2, 3, 4).

### Optional but recommended: ELRS Model Match

Model Match ties each receiver to one model, so a quad only connects when its own
model is selected. That rules out flying with the wrong rates, or logging a flight
under the wrong name.

1. Select the quad's model on the radio.
2. Power the quad (props off) and wait until it connects.
3. Press **SYS** (Tools), open **ExpressLRS** and set **Model Match** to **On**. The radio
   sends the model's receiver number to the receiver, which stores it.
4. Repeat for each quad with its own model selected.

If a quad no longer connects, check that its model is selected. You can also
switch Model Match off again in the same menu.

## 2. Telemetry: what EdgeDeck reads

Everything EdgeDeck shows comes from telemetry sensors that EdgeTX discovers.

**Betaflight side.** ELRS receivers carry Betaflight telemetry with no extra
setup. Check two things in the Betaflight CLI:

```
get telemetry_disabled_mode    # must be OFF: this is the flight-mode sensor (FM)
get telemetry_disabled_voltage # must be OFF: pack voltage (RxBt)
```

The FM sensor is how EdgeDeck knows whether the quad is armed. While disarmed,
Betaflight adds one character to the mode name: `*` ready to arm, `!` arming
blocked, `?` GPS rescue not ready yet (too few satellites). With no marker, the
quad is armed.

**Current sensor.** If the flight controller has one, set the current meter in
Betaflight's Power & Battery tab and calibrate it. That gives EdgeDeck current
(`Curr`) and used capacity (`Capa`). Many whoop boards have none. EdgeDeck then
leaves mAh columns empty and works from voltage only.

**Radio side.**

1. Select the quad's model and power the quad (props off).
2. Press **MDL**, page to the **Telemetry** tab and press **Discover new**.
3. Wait about ten seconds until no new sensors appear, then press **Stop**.

You should see at least `RxBt`, `FM`, `1RSS`, `RQly`, `RSNR`, `RFMD` and `TPWR`.
Quads with a current sensor add `Curr`, `Capa` and `Bat%`. The BabyApe's GPS adds
`GPS`, `Sats`, `Alt`, `GSpd` and `Hdg`.

Do this once per model; the list is saved with the model. EdgeTX never adds
sensors on its own, so on a model that skipped this step EdgeDeck shows the
link but "No arm signal" and logs no voltage. Run discovery again after adding
a GPS or current sensor to a quad.

## 3. Putting EdgeDeck on the screen

*EdgeDeck is in development: it has run in the EdgeTX 2.12.6 simulator, not
yet on a radio, and it has no alerts yet.*

EdgeDeck is designed for the full 480×320 screen only.

1. Copy the `EdgeDeck` folder to `/WIDGETS/` on the radio's storage (the onboard
   flash, or the SD card if one is inserted). Copy only that folder.
2. With the quad's model selected, press **TELE** (Screen 1's setup) and set
   **Layout** to **App mode**. App mode gives one widget the whole screen and
   hides the EdgeTX top bar and trims.
3. Choose **EdgeDeck** as that screen's widget.
4. On the main screen, hold **ENTER** to give EdgeDeck the keys and touch.
   Hold **RTN** to hand them back to EdgeTX.

Repeat step 2–3 for each model, or set it up once and then duplicate that model.
