#!/usr/bin/env sh
# Run EdgeDeck's desktop tests with Lua 5.3 (the Lua version EdgeTX uses).
#
#   tests/run.sh                    run all tests (core, ui, alert, thrbar)
#   tests/run.sh ui_test            run one suite
#   tests/run.sh confirm_upstream   run tests/confirm_upstream.lua
#   tests/run.sh replay <log.csv>   play a telemetry log through EdgeDeck (tests/replay.lua)
#
# Lua is looked up in this order: $LUA, .tools/lua53/lua53.exe (Windows,
# see docs/TESTING.md), lua5.3, lua53, lua.
set -eu
cd "$(dirname "$0")/.."

if [ -n "${LUA:-}" ]; then
  :
elif [ -x .tools/lua53/lua53.exe ]; then
  LUA=.tools/lua53/lua53.exe
elif command -v lua5.3 >/dev/null 2>&1; then
  LUA=lua5.3
elif command -v lua53 >/dev/null 2>&1; then
  LUA=lua53
elif command -v lua >/dev/null 2>&1; then
  LUA=lua
else
  echo "No Lua 5.3 found. See docs/TESTING.md." >&2
  exit 2
fi

case "$("$LUA" -v 2>&1)" in
  *"Lua 5.3"*) ;;
  *) echo "warning: $("$LUA" -v 2>&1) is not Lua 5.3; results may differ from the radio" >&2 ;;
esac

if [ "${1:-}" = "replay" ]; then
  shift
  "$LUA" tests/replay.lua "$@"
elif [ $# -gt 0 ]; then
  for t in "$@"; do "$LUA" "tests/$t.lua"; done
else
  "$LUA" tests/core_test.lua
  "$LUA" tests/ui_test.lua
  "$LUA" tests/alert_test.lua
  "$LUA" tests/thrbar_test.lua
fi
