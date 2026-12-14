# Testing EdgeDeck without a radio

EdgeDeck runs inside EdgeTX's Lua 5.3 interpreter. The desktop rig in `tests/`
runs the real widget code against a fake EdgeTX, so most problems show up
before anything touches a radio.

## What the rig checks

- **The CPU budget, exactly.** EdgeTX stops a widget call after 20,200 Lua VM
  instructions and raises `CPU limit`. The rig counts every instruction the
  widget executes (`tests/rig/cpu.lua`) and raises the same error at the same
  point. Like the radio, it counts `refresh()` and the LVGL label callbacks
  evaluated right after it against one shared budget.
- **What happens after a CPU-limit error.** On the radio, a `pcall` inside the
  widget swallows the error, and the rest of that call then runs with no limit.
  The rig copies this, so half-finished work (a file rewrite cut short, a
  partly loaded list) shows up in tests.
- **The SD card.** An in-memory card with FatFs rules: `"w"` truncates, `"a"`
  appends, every other mode is read-only, and `rename()` refuses to overwrite.
  Tests can inspect each file and count writes per file.
- **Telemetry and time.** Sensors by name and by `getFieldInfo` id, string
  sensors (`FM`), table sensors (`GPS`), and a clock you advance by hand.
  Numeric telemetry is rounded to float32, as on the radio.
- **The screen.** An LVGL mock that records objects and keeps label text
  current, so tests can assert what is on screen.

## What it cannot check

- Real timing, memory fragmentation, LVGL rendering, and firmware bugs. Those
  need the EdgeTX Companion simulator and then the radio (see the bring-up
  steps in `TX15MAX_PLAN.md`).
- Exact float32 arithmetic. The desktop Lua uses 64-bit numbers; only values
  coming in from telemetry are rounded to float32.
- Memory figures are larger than on the radio (64-bit pointers).

## Running

Windows (no Lua installed): put the prebuilt Lua 5.3.6 binaries from
[LuaBinaries](https://sourceforge.net/projects/luabinaries/files/5.3.6/Tools%20Executables/)
(`lua-5.3.6_Win64_bin.zip`, MD5 `21ffbc3b2033e5c83630c03f912dadcf`) in
`.tools/lua53/`. The folder is git-ignored; delete it to uninstall.

Linux/macOS: install Lua 5.3 from your package manager (`lua5.3`).

Then, from the repo root:

```sh
tests/run.sh                    # default suite
tests/run.sh confirm_upstream   # reproduce the upstream bugs (report on stdout)
```

`LUA=/path/to/lua5.3 tests/run.sh` overrides the interpreter.
