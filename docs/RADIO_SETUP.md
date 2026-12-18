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
the module moved back to 3.x or the receivers updated to 4.x. Receivers built
into a flight controller (SPI receivers, common on whoops) get their ExpressLRS
version from Betaflight; ExpressLRS 4 on those needs Betaflight 2026.06.

**Moving the module back to 3.x** (our fleet, D45). Use the
[ExpressLRS Configurator](https://github.com/ExpressLRS/ExpressLRS-Configurator/releases)
on the PC:

1. On the radio: long-press **SYS**, page to **Hardware**, and set **Serial
   ports → USB-VCP** to **CLI**.
2. Connect the radio by USB and choose **USB Serial (VCP)**. Windows should show
   an STMicroelectronics virtual COM port; if it shows a warning triangle,
   install ST's VCP driver (linked from the
   [ExpressLRS guide](https://www.expresslrs.org/quick-start/transmitters/rm-internal/)).
3. In the Configurator: **Official Releases**, version **3.6.4**; device
   **RadioMaster TX15 2.4/900 TX** (RadioMaster's dual-band transmitters);
   flashing method **EdgeTXPassthrough**.
4. Options: the **regulatory domain** your receivers use (the old radio's
   ExpressLRS tool shows it next to the version, for example ISM2G4 or CE LBT),
   and the **binding phrase** if the receivers have one.
   In the EU, pick the 2.4 GHz domain **EU CE 2400** (listen before talk) as
   well: without it the build is the ISM2G4 one, which is not the variant meant
   for CE countries. ExpressLRS offers it on dual-band modules after 3.5.6.
5. **Flash**, and wait for the green success bar. Unplug, then check the
   version in **SYS → ExpressLRS**.

Alternatively, build the firmware in the Configurator with the **WiFi** method
and upload `firmware.bin` at `http://10.0.0.1` (**SYS → ExpressLRS → WiFi
Connectivity → Enable WiFi**, network `ExpressLRS TX`, password `expresslrs`).
The module's settings (packet rate and so on) start from defaults afterwards.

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

### Channels (our fleet, D46)

CH1–4 come from the sticks in AETR order once **Default channel order** is
AETR. In **MDL → Mixes**:

| Channel | Mix lines | Result |
| --- | --- | --- |
| CH5 (AUX1, arm) | Source **MAX**, weight −100; then source **MAX**, weight +100, switch **SD↓**, multiplex **Replace** | 1000 µs unless SD is fully down, then 2000 µs |
| CH6 (AUX2, modes) | Source **SA**, weight 100 | SA up 1000 µs, middle 1500 µs, down 2000 µs |
| CH7 (AUX3, free) | Source **SC**, weight 100 | SC up 1000 µs, middle 1500 µs, down 2000 µs |

How to enter them in EdgeTX 2.12 (`model_mixes.cpp`, `mixer_edit.cpp`):

1. **First line:** tap the wide **+** button under the list and pick **CH5**.
   In the editor set **Source** to **MAX** (filter **Other**) and **Weight** to
   −100 (tap the weight, then **+/-**). Leave with RTN.
2. **Second line:** tap the CH5 line and choose **Insert after**. Set **Source**
   **MAX**, **Weight** 100, **Switch** **SD↓**. Tap the wide gear button at the
   bottom of the editor and set **Multiplex** to **Replace**. Leave with RTN.
3. **CH6:** **+** button, **CH6**, **Source** **SA** (filter **Switches**),
   **Weight** 100. **CH7** the same way with **SC**.
4. Check in the channel monitor (long-press TELE): CH5 jumps to +100 only with
   SD fully down; CH6 shows −100 / 0 / +100 for SA up / middle / down,
   and CH7 the same for SC. CH5 must read **−100** while disarmed, not 0.

**Roll and yaw swapped?** The model was created while the radio was still on its
reset channel order, RETA: CH1 then carries the rudder and CH4 the aileron, while
pitch and throttle are right. Changing the default order later does not change
existing models (`model_init.cpp`). In **MDL → Mixes**, edit CH1 and set
**Source** to the input **Ail** (filter **Inputs**), then CH4 to the input
**Rud**. Do the same on every copy of that model. In the channel monitor, roll
must move only CH1, pitch CH2, throttle CH3 and yaw CH4.

ExpressLRS sends CH5 as on/off, and everything above the exact centre
(1500 µs) counts as on (`CRSF_to_BIT`, ExpressLRS 3.6.4). SD's middle position
must therefore not count as armed; the two lines above make sure it cannot. A
CH5 that reads 0 while disarmed still works, but without any reserve: give the
first line weight −100 and the second **Replace**. In Betaflight's **Modes** tab,
with the quad connected and props off:

| Mode | Channel | Range |
| --- | --- | --- |
| ARM | AUX1 | 1700–2100 |
| HORIZON | AUX2 | 900–1300 |
| ANGLE | AUX2 | 1300–1700 |
| AIR MODE | AUX2 | 1700–2100 |

Flip each switch and watch the mode light up before saving.

### Binding, and when a receiver will not enter bind mode

The [ExpressLRS binding guide](https://www.expresslrs.org/quick-start/binding/):
a receiver **flashed with a binding phrase on a version older than 3.4.0 never
enters bind mode by power cycling**, however often it is tried; from 3.4.0 on it
does (three times on, LED lit, off within 2 s; a quick double blink means bind
mode). Our receivers date from the Pocket on 3.1, and the BabyApe ignored the
power cycles. Way 1 connected it (2026-12-15, module on 3.6.4). Ways out, easiest
first:

1. **Same phrase on the radio.** If the receivers were flashed with a phrase,
   flash the TX15's module with that phrase (Configurator, *Binding phrase*
   field). Every quad then connects without being touched. The Configurator
   refuses phrases under 6 characters; the module's own web page does not
   (ExpressLRS 3.6.4, `scan.js`): **SYS → ExpressLRS → WiFi Connectivity →
   Enable WiFi**, join `ExpressLRS TX` (password `expresslrs`), open
   `http://10.0.0.1`, **Options** tab, type the phrase (capitals matter),
   **Save**, **Reboot**. Reflashing the module later clears it.

   **No `ExpressLRS TX` network to be seen?** If home WiFi details were entered
   in the Configurator when flashing, the module joins that network instead of
   opening its own. Open `http://elrs_tx.local` from a device on the home
   network, or use the IP address the router lists for it. It opens its own
   network only when joining fails, after about 30 s.
2. **New phrase on the receiver.** Its web page (wait about 60 s with the radio
   off until the LED blinks fast, join `ExpressLRS RX`, password `expresslrs`,
   open `http://10.0.0.1`) has a binding phrase field from 3.0 on. Saving it
   failed on the BabyApe with an error about a missing file, so:
3. **Reflash the receiver over WiFi** with 3.6.4 and the phrase: build the
   firmware in the Configurator for the receiver's exact target (the web page
   shows the device), then upload `firmware.bin` on the web page's update tab.
   The radio's module gets the same phrase.

From 3.4.0 on, Betaflight 4.5 or newer can also start bind mode (Receiver tab,
**Bind Receiver**, or `bind_rx` in the CLI).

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

### Copying the finished model to the next quad

A copy keeps everything, including the receiver number and the first quad's
sensors, so change these on each copy (props off):

1. Long-press **MDL**, tap the finished model, **Duplicate model**. Tap the copy
   and choose **Select model**.
2. **MDL → Setup**: new **Name**, and under **Internal RF** the next free
   **Receiver No.**
3. **MDL → Telemetry → Delete all** (the copied sensors are the first quad's). The
   button sits below the sensor list and is hidden while the list is empty; then
   there is nothing to delete.
4. Power the quad. Once it connects, press **Discover new**, wait ten seconds,
   then **Stop**.
5. **SYS → ExpressLRS**: check the packet rate, because ExpressLRS stores its
   settings per receiver number and a new number starts from defaults. Then set
   **Model Match** to **On** while the quad is connected.

### Checking a quad without Betaflight

EdgeDeck's FLY screen shows Betaflight's flight mode while disarmed, so the mode
switch can be checked without a cable: `HOR`, `ANGL` (`STAB` up to Betaflight
4.5), and `AIR` or `ACRO`. Seeing a flight mode and a pack voltage there also
shows that both telemetry settings in section 2 are right. A quad with GPS shows
`WAIT` instead of the mode until it has a fix (Betaflight 4.5 and older).

**Failsafe test, every quad, props off:** arm, raise the throttle a little and
switch the radio off. The motors must stop within a few seconds.

## 2. Telemetry: what EdgeDeck reads

Everything EdgeDeck shows comes from telemetry sensors that EdgeTX discovers.

**Betaflight side.** Betaflight only sends telemetry with **Telemetry** switched on
(**Receiver** tab, or `feature TELEMETRY` and `save` in the CLI). Many boards ship
with it on. Check two more things in the Betaflight CLI:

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

**Only link sensors (`RQly`, `1RSS`, `RFMD` …), no `RxBt` and `FM`?** The radio
makes the link sensors itself; the other two come from Betaflight. Run **Discover
new** again for 30 seconds with the quad on battery. If they still do not appear,
switch on **Telemetry** in Betaflight. Seen on our Air65 (2026-12-15). The Air65's
board has no USB socket: it connects through BETAFPV's small Type-C to SH1.0
adapter.

### A quad whose USB port is dead

Without **Telemetry** in Betaflight, `RxBt` and `FM` never appear, and it cannot
be switched on without USB: Betaflight's OSD menu has no entry for it, and the
receiver's WiFi link to Betaflight needs Telemetry on as well (`rx/crsf.c`,
`telemetry/crsf.c`, 4.5.1).

- **EdgeDeck still logs its flights** when the widget's **ArmSwitch** is set to
  the arm switch (**SD↓** here): date, armed time, arms, link quality, signal and
  drops, without voltage and cell count. It counts a flight whenever the switch is
  down, even if Betaflight refused to arm. For the battery, use the OSD's voltage
  and its warnings.
- **Flight modes:** check them in the goggles' OSD. If SA gives the wrong modes,
  change the CH6 mix in that quad's model to match the ranges Betaflight already
  has.

**If `RxBt` and `FM` do appear**, Telemetry is on, and Betaflight Configurator can
connect over the receiver's WiFi (receivers with an ESP chip, ExpressLRS 3.0 and
later): radio off, wait about 60 s until the receiver opens `ExpressLRS RX`
(password `expresslrs`; a receiver that knows the home WiFi joins that), then
connect to `tcp://10.0.0.1:5761` with the port set to manual. The CLI does not
work this way. Not tried on our quads yet.

## 3. Putting EdgeDeck on the screen

*EdgeDeck is in development: it has run in the EdgeTX 2.12.6 simulator and, since
2026-12-15, starts on a real TX15 Max. No flight has been logged on the radio yet.*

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

**The widget's settings.** To open them: leave full screen (hold RTN), press
**TELE**, tap **Setup widgets**, tap EdgeDeck, then **Widget settings**. They are
stored per model. The defaults are right for every quad here; leave the
form as it is. A duplicated model takes its settings along.

| Setting | Leave at | Meaning |
| --- | --- | --- |
| Cells | 0 | Detects the cell count per pack, LiHV included |
| CellWarn / CellCrit | 0 / 0 | 3.50 / 3.30 V per cell, on 1S 3.30 / 3.10 V. To set your own, enter hundredths of a volt: 350 is 3.50 V |
| LQWarn / LQCrit | 80 / 50 | Link quality in % |
| MarginWarn / MarginCrit | 10 / 5 | Signal margin in dB |
| ArmSwitch | none | Only for a quad without the `FM` sensor |
| ModeSwitch | none | Optional: each time this switch turns on, the alert mode moves on by one |
| Voice | off | Also speak the number ("3.4 volts") in SOUND mode |
| Accent | dark red | Highlight colour |

**Alerts.** They work while armed, with the thresholds above; 0 switches a link
alert off.

| Alert | Tones | Banner |
| --- | --- | --- |
| Pack low | a falling pair | PACK LOW, then LAND NOW |
| Link weak (LQ or signal margin) | short high pips | LINK / SIGNAL WEAK, then CRITICAL |

A warning is one long vibration every 15 s, critical is three short ones every 5 s.
Tap the word in the header to change the mode: **SOUND** (vibration and tones),
**VIBRATE**, **VISUAL** (screen only). The mode is the same for all quads and stays
after a restart. Tap a banner to quiet that alert for 30 s; it returns sooner if it
gets worse. A lost link and the radio's own battery stay EdgeTX's alarms.

Try them once on the bench, props off: with a pack below 4.3 V per cell set
**CellWarn** to 430 (4.30 V), arm, and
feel and hear the warning. Then set it back to 0.

**Updating EdgeDeck.** Delete the `EdgeDeck` folder in `/WIDGETS/` and copy the
new one there, so no old compiled files stay behind. Logs (`/LOGS/EdgeDeck/`) and
the settings (in the model) are kept.

## 4. Extra: throttle bar on the buttons

[`extras/SCRIPTS/RGBLED/thrbar.lua`](../extras/SCRIPTS/RGBLED/thrbar.lua) lights
the six buttons above the screen with the throttle stick: three at 50 %, six at
100 %, with the next one fading in. It is separate from EdgeDeck, which controls
no LEDs, and it changes no channel. Checked in the EdgeTX 2.12.6 simulator, not
yet seen working on the radio.

1. Copy `thrbar.lua` to `/SCRIPTS/RGBLED/` on the radio.
2. **MDL → Setup → Customizable Switches**: set the type of **SW1** to **SW6** to
   **None**. They then no longer work as switches in this model. To keep one as a
   switch, leave its type and turn on **Allow Lua override** for both its colours.
   Repeat for every model.
3. Long-press **SYS → Global Functions**, add one: trigger **ON**, function **RGB
   leds**, value **thrbar**, repeat **On**, enabled.

The colour is in the script's `local R, G, B = 160, 0, 0` line.

**Do not run EdgeTX's `red`, `white` and similar scripts next to it.** They paint
all 26 LEDs, the buttons included once these are set to **None**, and Global
Functions run after a model's own functions, so they cover the bar. For coloured
stick rings use [`rings.lua`](../extras/SCRIPTS/RGBLED/rings.lua) instead: red, and
white while SD is down, on the 20 ring LEDs only.

**For one model only** (as on our Meteor75), leave the Global Functions alone and
set these in that model:

1. **MDL → Setup → Enabled Features**: **Global functions** to **OFF**. This turns
   off *every* global function for this model, so a later one (SD logs, for
   example) has to be added to the model itself.
2. **MDL → Special Functions**: trigger **ON**, **RGB leds**, **rings**, **On**, and a
   second one with **thrbar**.
3. The six buttons to **None**, as above.

## 5. Extra: your own sounds

EdgeTX plays its system sounds from `/SOUNDS/en/SYSTEM/` (`en` is the voice
language). To replace one, keep a copy of the old file and put yours there under
the same name. Format: WAV, 16 bit, mono, 32 kHz; with ffmpeg:

```sh
ffmpeg -i mysound.mp3 -ac 1 -ar 32000 -c:a pcm_s16le hello.wav
```

| File | Plays |
| --- | --- |
| `hello.wav` | at power-on |
| `bye.wav` | at power-off |
| `telemok.wav`, `telemko.wav` | telemetry back, telemetry lost |
| `lowbatt.wav` | the radio's battery is low |
| `thralert.wav`, `swalert.wav` | throttle or switch warning at start |

Leave the last three rows as spoken words: in flight you need to know at once what
they mean. Key beeps are not files; their length, pitch and volume are in **Radio
Setup**. A sound with a short name in `/SOUNDS/en/` can also be played by a
Special or Global Function (**Play Track**). Use only sounds you may use; this
repo contains none.
