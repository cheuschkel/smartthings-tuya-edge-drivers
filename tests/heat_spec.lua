-- Plain-Lua tests for drivers/touchstone-fireplace/src/heat.lua (no SmartThings libraries needed).
-- Run from the project root: lua tests/heat_spec.lua
package.path = "drivers/touchstone-fireplace/src/?.lua;" .. package.path
local Heat = require "heat"
local Variants = require "variants"
local V = Variants.get("rqs9tocjz6k6jlhj")

local passed, failed = 0, 0
local function check(name, cond)
  if cond then passed = passed + 1 else failed = failed + 1; print("FAIL: " .. name) end
end
local function eq(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if b[k] ~= v then return false end end
  for k, v in pairs(b) do if a[k] ~= v then return false end end
  return true
end

local off_state = { ["1"] = true, ["5"] = "0", ["13"] = "f", ["14"] = 88 }
local low_state = { ["1"] = true, ["5"] = "1", ["13"] = "f", ["14"] = 70 }
local allow = Heat.prefs({ allowHeat = true })
local deny = Heat.prefs({})

-- Opt-in
local w, why = Heat.on_writes(V, off_state, deny, nil)
check("heat refused without opt-in", w == nil and why:find("turned off", 1, true))
check("default prefs: not allowed, 120 min, 70 F", not deny.allow and deny.auto_off_min == 120 and deny.start_setpoint_f == 70)
check("off always allowed", eq(Heat.off_writes(V), { heat_level = "0" }))

-- Heat on sends power, Low and the start setpoint (not the stale 88)
w = Heat.on_writes(V, off_state, allow, nil)
check("heat on: power + low + start setpoint", eq(w, { power = true, heat_level = "1", temp_set_f = 70 }))
w = Heat.on_writes(V, off_state, allow, "high")
check("heat on at high", eq(w, { power = true, heat_level = "2", temp_set_f = 70 }))
w = Heat.on_writes(V, low_state, allow, "high")
check("level change while on: no setpoint change", eq(w, { power = true, heat_level = "2" }))
w = Heat.on_writes(V, low_state, allow, nil)
check("heat on while already on: no writes", eq(w, {}))
w, why = Heat.on_writes(V, off_state, allow, "turbo")
check("unknown level refused", w == nil and why:find("unknown", 1, true))

-- Setpoints: clamped, unit-aware
check("setpoint clamp high", eq(Heat.setpoint_writes(V, off_state, 95, "f"), { temp_set_f = 88 }))
check("setpoint clamp low", eq(Heat.setpoint_writes(V, off_state, 50, "f"), { temp_set_f = 68 }))
local c_state = { ["1"] = true, ["5"] = "0", ["13"] = "c" }
check("setpoint F->C display", eq(Heat.setpoint_writes(V, c_state, 72, "f"), { temp_set_c = 22 }))
w = Heat.on_writes(V, c_state, allow, nil)
check("heat on in C sends C setpoint", eq(w, { power = true, heat_level = "1", temp_set_c = 21 }))
check("start setpoint setting is used", Heat.on_writes(V, off_state, Heat.prefs({ allowHeat = true, heatStartSetpoint = 75 }), nil).temp_set_f == 75)

-- Heating detection
check("heating when level 1", Heat.is_heating(V, low_state))
check("not heating when level 0", not Heat.is_heating(V, off_state))
check("not heating when power off", not Heat.is_heating(V, { ["1"] = false, ["5"] = "1" }))
check("level as number still works", Heat.is_heating(V, { ["1"] = true, ["5"] = 2 }))

-- Auto-off
local started, action, wait = Heat.auto_off(V, low_state, allow, nil, 1000)
check("auto-off arms at first sight", started == 1000 and action == "arm" and wait == 7200)
started, action, wait = Heat.auto_off(V, low_state, allow, 1000, 1000 + 3600)
check("auto-off keeps start time", started == 1000 and action == "arm" and wait == 3600)
started, action = Heat.auto_off(V, low_state, allow, 1000, 1000 + 7200)
check("auto-off fires at deadline", action == "off")
started, action = Heat.auto_off(V, off_state, allow, 1000, 2000)
check("auto-off clears when heat off", started == nil and action == "none")
started, action = Heat.auto_off(V, low_state, deny, 1000, 99999)
check("no auto-off writes without opt-in", started == nil and action == "none")
local p5 = Heat.prefs({ allowHeat = true, heatAutoOffMinutes = 5 })
started, action, wait = Heat.auto_off(V, low_state, p5, nil, 0)
check("short auto-off for testing", wait == 300)
check("auto-off capped at 8 h", Heat.prefs({ heatAutoOffMinutes = 9999 }).auto_off_min == 480)
check("auto-off at least 1 min", Heat.prefs({ heatAutoOffMinutes = 0 }).auto_off_min == 1)

-- App sends setpoints in C even for an F device (bug seen 2026-12-20)
check("command unit: 24.44 is C", Heat.command_unit(24.444444444444446) == "c")
check("command unit: 76 is F", Heat.command_unit(76) == "f")
check("app 24.44 C -> 76 F", eq(Heat.setpoint_writes(V, off_state, 24.444444444444446, Heat.command_unit(24.444444444444446)), { temp_set_f = 76 }))
check("app 21.67 C -> 71 F", eq(Heat.setpoint_writes(V, off_state, 21.666666666666668, Heat.command_unit(21.666666666666668)), { temp_set_f = 71 }))
check("app 20.56 C -> 69 F", eq(Heat.setpoint_writes(V, off_state, 20.555555555555557, Heat.command_unit(20.555555555555557)), { temp_set_f = 69 }))
check("app 31.1 C -> 88 F (clamped)", eq(Heat.setpoint_writes(V, off_state, 31.1, Heat.command_unit(31.1)), { temp_set_f = 88 }))
check("F value passes through", eq(Heat.setpoint_writes(V, off_state, 72, Heat.command_unit(72)), { temp_set_f = 72 }))
check("C value to C display", eq(Heat.setpoint_writes(V, c_state, 22.2, Heat.command_unit(22.2)), { temp_set_c = 22 }))

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
