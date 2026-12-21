--- Heat safety rules, kept free of SmartThings APIs so they can be tested
--- with plain Lua (tests/heat_spec.lua). See docs/design.md, "Safety model".
---
--- Rules:
---   * Heat can only be turned on when the owner has enabled "Allow heat
---     control". Turning heat OFF is always allowed.
---   * Turning heat on always sends a setpoint (the "start setpoint" setting),
---     because the fireplace keeps whatever setpoint was last used.
---   * Whenever heat is on and heat control is allowed, the driver turns it
---     off after the auto-off time, counted from when it first saw heat on.
---   * The driver never writes heat-disable (DP 107).

local Heat = {}

Heat.DEFAULT_AUTO_OFF_MIN = 120
Heat.MAX_AUTO_OFF_MIN = 480
Heat.DEFAULT_START_SETPOINT_F = 70

local function clamp(v, lo, hi)
  return math.max(lo, math.min(hi, v))
end

local function round(x)
  return math.floor(x + 0.5)
end

--- Normalizes the heat-related settings.
function Heat.prefs(p)
  p = p or {}
  local minutes = tonumber(p.heatAutoOffMinutes) or Heat.DEFAULT_AUTO_OFF_MIN
  return {
    allow = p.allowHeat == true,
    auto_off_min = clamp(math.floor(minutes), 1, Heat.MAX_AUTO_OFF_MIN),
    start_setpoint_f = tonumber(p.heatStartSetpoint) or Heat.DEFAULT_START_SETPOINT_F,
  }
end

--- The fireplace's display unit: "f" or "c" (defaults to "f").
function Heat.unit(variant, dps)
  local u = dps and dps[variant.dp.temp_unit]
  return (u == "c") and "c" or "f"
end

--- True when the fireplace reports heat on (power on, level not "0").
function Heat.is_heating(variant, dps)
  local d = variant.dp
  local level = dps[d.heat_level]
  return level ~= nil and tostring(level) ~= variant.heat_off and dps[d.power] ~= false
end

--- The DP writes (by name) for a setpoint, in the fireplace's unit.
--- `value` is in `unit` ("f" or "c").
function Heat.setpoint_writes(variant, dps, value, unit)
  local target = Heat.unit(variant, dps)
  value = tonumber(value)
  if not value then
    return nil, "no setpoint value"
  end
  if unit ~= target then
    value = (target == "c") and (value - 32) * 5 / 9 or value * 9 / 5 + 32
  end
  if target == "c" then
    return { temp_set_c = clamp(round(value), variant.setpoint_c.min, variant.setpoint_c.max) }
  end
  return { temp_set_f = clamp(round(value), variant.setpoint_f.min, variant.setpoint_f.max) }
end

--- The unit of a setpoint sent by a SmartThings command. The app sends
--- setHeatingSetpoint in Celsius even when the device reports Fahrenheit
--- (seen 2026-12-20: 76 F arrived as 24.44). This fireplace's ranges don't
--- overlap (20-30 C, 68-88 F), so anything at or below 40 is Celsius.
function Heat.command_unit(value)
  value = tonumber(value)
  if value and value <= 40 then
    return "c"
  end
  return "f"
end

--- Writes to turn heat on (or change level while on). `level` is "low",
--- "high" or nil (keep the current level, or Low if heat is off).
--- Returns writes-by-name, or nil and the reason it's refused.
function Heat.on_writes(variant, dps, prefs, level)
  if not prefs.allow then
    return nil, "heat control is turned off in the device settings"
  end
  local value
  if level ~= nil then
    for v, name in pairs(variant.heat_levels) do
      if name == level then value = v end
    end
    if not value then
      return nil, "unknown heat level '" .. tostring(level) .. "'"
    end
  end
  local heating = Heat.is_heating(variant, dps)
  if heating and value == nil then
    return {} -- already on, nothing to change
  end
  local writes = { power = true, heat_level = value or (heating and tostring(dps[variant.dp.heat_level])) or "1" }
  if not heating then
    -- Fresh heat-on: always send the start setpoint.
    for k, v in pairs(Heat.setpoint_writes(variant, dps, prefs.start_setpoint_f, "f")) do
      writes[k] = v
    end
  end
  return writes
end

--- Writes to turn heat off. Always allowed.
function Heat.off_writes(variant)
  return { heat_level = variant.heat_off }
end

--- Auto-off bookkeeping. `started` is when heat was first seen on (seconds),
--- or nil. Returns:
---   started  the (possibly new) start time, or nil when heat is off/unmanaged
---   action   "none" | "arm" (schedule a check in `wait` seconds) | "off" (turn heat off now)
---   wait     seconds until the deadline, for "arm"
function Heat.auto_off(variant, dps, prefs, started, now)
  if not prefs.allow or not Heat.is_heating(variant, dps) then
    return nil, "none"
  end
  started = started or now
  local deadline = started + prefs.auto_off_min * 60
  if now >= deadline then
    return started, "off"
  end
  return started, "arm", deadline - now
end

return Heat
