#!/bin/sh
# Runs every offline test. Usage: tests/run_all.sh <lua_libs dir>
# lua_libs = SmartThingsEdgeDrivers lua_libs release (api v22), unpacked.
set -e
cd "$(dirname "$0")/.."
LIBS="${1:?give the lua_libs directory}"
echo "== shared files identical in both drivers"
diff -r drivers/touchstone-fireplace/src/lockbox drivers/omnibreeze-fan/src/lockbox
diff drivers/touchstone-fireplace/src/lockbox.lua drivers/omnibreeze-fan/src/lockbox.lua
echo OK
echo "== fireplace: Tuya 3.3 codec vs tinytuya"
.venv/bin/python -I tests/protocol_crosscheck.py "$LIBS"
echo "== fireplace: heat rules"
lua tests/heat_spec.lua
echo "== fan: Tuya 3.4 codec vs tinytuya"
.venv/bin/python -I tests/protocol34_crosscheck.py "$LIBS"
echo "== fan: DP mapping"
lua tests/fan_spec.lua
