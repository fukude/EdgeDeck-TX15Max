# Upstream EdgeDeck on a simulated TX15 (480x320, EdgeTX 2.12.6)

Generated 2026-12-14 with `tests/run.sh confirm_upstream` against the unmodified
upstream widget (commit c3ebdc0). Re-run it to reproduce.

Budget: EdgeTX raises CPU limit at 20200 instructions per call; design target 10000.

## B1: first disarm with an existing log

| lines before | call | instructions | CPU limit hit | lines after | expected | widget disabled |
| ---: | --- | ---: | --- | ---: | ---: | --- |
| 0 | refresh | 5715 | false | 1 | 1 | no |
| 10 | refresh | 11079 | false | 11 | 11 | no |
| 25 | refresh | 19591 | false | 26 | 26 | no |
| 30 | refresh | 22932 | true | 31 | 31 | no |
| 36 | refresh | 24731 | true | 22 | 37 | no |
| 38 | refresh | 24731 | true | 10 | 39 | no |
| 39 | refresh | 24731 | true | 3 | 40 | no |
| 45 | refresh | 31037 | true | 45 | 46 | no |
| 100 | refresh | 30686 | true | 43 | 101 | no |
| 0 | background | 3277 | false | 1 | 1 | no |
| 10 | background | 8641 | false | 11 | 11 | no |
| 25 | background | 17153 | false | 26 | 26 | no |
| 30 | background | 20045 | false | 31 | 31 | no |
| 36 | background | 22448 | true | 23 | 37 | no |
| 38 | background | 22448 | true | 12 | 39 | no |
| 39 | background | 22448 | true | 5 | 40 | no |
| 45 | background | 21065 | true | 45 | 46 | no |
| 100 | background | 28403 | true | 43 | 101 | no |

Second disarm in the same session, log already loaded: 9106 instructions, limit hit: false.

## B2: RFMD to packet rate

| ELRS | RFMD | real mode | upstream shows |
| --- | ---: | --- | ---: |
| 4.x | 29 | 2.4 LoRa 500 Hz | 29 |
| 4.x | 27 | 2.4 LoRa 250 Hz | 27 |
| 4.x | 24 | 2.4 LoRa 150 Hz | 24 |
| 4.x | 33 | 2.4 F1000 | 33 |
| 4.x | 36 | 2.4 K1000 (LR1121) | 36 |
| 4.x | 7 | 900 LoRa 250 Hz | 250 |
| 3.x | 9 | 500 Hz | 500 |
| 3.x | 10 | D250 | 1000 |
| 3.x | 12 | F500 | 12 |
| 3.x | 13 | F1000 | 13 |

## B3: link-loss session close (CFG.session.closeLossTicks = 300 calls)

| call rate | seconds until session closed |
| --- | ---: |
| refresh 20 Hz | 15.1 |
| refresh 33 Hz | 9.0 |
| background 10 Hz | 30.1 |

## B4: cell-count detection from RxBt

| pack | voltage | detected cells |
| --- | ---: | ---: |
| 1S LiPo full | 4.20 | 1 |
| 1S LiHV full | 4.35 | 0 |
| 1S storage | 3.85 | 1 |
| 2S LiHV full | 8.70 | 0 |
| 3S LiHV full | 13.05 | 0 |
| 4S LiPo full | 16.80 | 4 |
| 4S LiHV full | 17.40 | 0 |
| 4S storage | 15.40 | 4 |
| 5S LiHV full | 21.75 | 6 |
| 6S LiPo full | 25.20 | 6 |
| 6S LiHV full | 26.10 | 7 |
| 6S storage | 23.10 | 6 |

## B5: log line format

Written line: `20260614-100001,20,399,100,-60,16.40,14.0,0,0,0,100,29,,` (model name in file: no)

## B6: ACCENT global

`ACCENT` defined in the widget's environment after load: no

## B10: armed state from the FM sensor

| FM | real state | upstream: armed | session opened |
| --- | --- | --- | --- |
| `AIR*` | disarmed | false | false |
| `AIR!` | disarmed | false | false |
| `AIR?` | disarmed | true | true |
| `ANGL?` | disarmed | true | true |
| `AIR` | armed | true | true |

## B8: gps_last.txt writes with a GPS fix

Truncating rewrites of gps_last.txt in 60 s: 30

## Frame cost per tab (full screen, TX15)

| tab | rebuild call | steady refresh (max over 10 s) | LVGL objects |
| --- | ---: | ---: | ---: |
| PRE | 6287 | 5043 | 37 |
| FLY | 7016 | 4536 | 77 |
| STAT | 5362 | 3606 | 45 |
| LOG (100 lines) | 14909 | 4035 | 90 |
| GPS | 4983 | 3868 | 32 |

Zone widget (not full screen), steady refresh max: 7937 instructions.

GPS QR: toggle 4233 instructions; generation took 182 frames, max 9347 per frame; limit hits 0.
