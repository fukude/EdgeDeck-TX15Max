# Security and privacy

EdgeDeck is an EdgeTX Lua widget that runs on the radio's SD card. It uses no
network and sends no data anywhere.

## Private data on the SD card

The files EdgeDeck writes can reveal where and when you fly:

- `/LOGS/EdgeDeck/flights.csv`, `current.csv` and `current.tmp`: flight
  history, including the start position of GPS quads.
- `/LOGS/EdgeDeck/gps-<model>.txt` (planned, with the GPS screen): the last
  known position of a GPS quad.
- Upstream EdgeDeck writes `sessions.log` and `gps_last.txt` in
  `/WIDGETS/EdgeDeck/` instead. This fork neither reads nor changes them.

Do not attach real logs or coordinates to public issues. Use the files in
`examples/`, or remove positions and dates first.

## Reporting

For a problem that could harm a radio or a flight (for example a way to make the
widget overload the radio), open an issue with steps to reproduce, without real
logs or coordinates. If it should not be public, contact the repository owner
through GitHub first.
