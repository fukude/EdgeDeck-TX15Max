# Setting up the radio and quads for EdgeDeck

For a RadioMaster TX15 Max on EdgeTX 2.12, flying Betaflight quads over ExpressLRS.
Menu names are taken from the EdgeTX 2.12.6 and ExpressLRS 4.1 source code. They
have not been checked on a real TX15 yet, and EdgeTX 3.0 may word some of them
differently.

Do the steps once per quad. Each takes a few minutes.

## 1. One EdgeTX model per quad

EdgeDeck keeps cell count, alert thresholds and log entries per EdgeTX model, and
the model name is what the log shows. One model shared by several quads mixes
their logs and settings.

1. Finish one quad's model first: name, arm switch, modes, rates.
2. Press **MDL** to open **Manage Models**. Select that model and choose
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
3. Open **SYS → Tools → ExpressLRS** and set **Model Match** to **On**. The radio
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
2. Open **Model → Telemetry** and press **Discover new**.
3. Wait about ten seconds until no new sensors appear, then press **Stop**.

You should see at least `RxBt`, `FM`, `1RSS`, `RQly`, `RSNR`, `RFMD` and `TPWR`.
Quads with a current sensor add `Curr`, `Capa` and `Bat%`. The BabyApe's GPS adds
`GPS`, `Sats`, `Alt`, `GSpd` and `Hdg`.

Do this once per model; the list is saved with the model. EdgeTX never adds
sensors on its own, so on a model that skipped this step EdgeDeck shows the
link but "No arm signal" and logs no voltage. Run discovery again after adding
a GPS or current sensor to a quad.

## 3. Putting EdgeDeck on the screen

*This describes the TX15 version in development; it is not usable yet.*

EdgeDeck is designed for the full 480×320 screen only.

1. Copy the `EdgeDeck` folder to `/WIDGETS/` on the radio's SD card.
2. With the quad's model selected, open the quick menu, choose **UI Setup**, then
   the first screen, and set **Layout** to **App mode**. App mode gives one widget
   the whole screen and hides the EdgeTX top bar and trims.
3. Choose **EdgeDeck** as that screen's widget.
4. On the main screen, **long-press** to give EdgeDeck the keys and touch.
   Hold **RTN** to hand them back to EdgeTX.

Repeat step 2–3 for each model, or set it up once and then duplicate that model.
