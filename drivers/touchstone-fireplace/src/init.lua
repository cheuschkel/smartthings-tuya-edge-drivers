--- Touchstone Wi-Fi fireplace (Tuya) — SmartThings Edge LAN driver.
---
--- Controls: power, flame brightness, flame color, room temperature, and
--- heat (off/on, Low/High, setpoint) behind an opt-in with a driver auto-off.
--- Safety rules live in heat.lua; see docs/design.md.
---
--- Never log the local key.

local Driver = require "st.driver"
local capabilities = require "st.capabilities"
local log = require "log"

local TuyaClient = require "tuya_client"
local Variants = require "variants"
local Heat = require "heat"
local Custom = require "custom_caps"

local flameColor = capabilities[Custom.FLAME_COLOR]
local heatLevel = capabilities[Custom.HEAT_LEVEL]

local PROFILE = "touchstone-fireplace.v1"
local FIRST_DNI = "touchstone-fireplace-1"
local POLL_TIMER = "poll_timer"
local AUTO_OFF_TIMER = "auto_off_timer"
local HEAT_STARTED = "heat_started" -- persisted: survives driver restarts
local FAILURES = "poll_failures"
local LAST_DPS = "last_dps"
local LAST_EMITTED = "last_emitted"
local OFFLINE_AFTER = 3
local VERIFY_DELAY = 1.5

local PLACEHOLDER_KEY = "0000000000000000"
local PLACEHOLDER_ID = "00000000000000000000"

-- Settings ----------------------------------------------------------------

local function settings(device)
  local p = device.preferences or {}
  local s = {
    ip = p.ipAddress,
    device_id = p.deviceId,
    key = p.localKey,
    model = p.model,
    poll_interval = tonumber(p.pollInterval) or 30,
    heat = Heat.prefs(p),
  }
  s.variant = Variants.get(s.model)
  s.configured = s.ip ~= nil and s.ip ~= "" and s.ip ~= "192.168.1.100"
    and s.key ~= nil and #s.key == 16 and s.key ~= PLACEHOLDER_KEY
    and s.device_id ~= nil and s.device_id ~= "" and s.device_id ~= PLACEHOLDER_ID
  return s
end

-- Events -----------------------------------------------------------------

--- Emits only when the value changed since the last emit in this driver run.
local function emit(device, component_id, event)
  local last = device:get_field(LAST_EMITTED) or {}
  local key = component_id .. "/" .. event.capability.ID .. "/" .. event.attribute.NAME
  -- event.value is {value = ..., unit = ...}
  local v = event.value or {}
  local sig = type(v.value) == "table" and require("dkjson").encode(v.value) or tostring(v.value)
  sig = sig .. "|" .. tostring(v.unit)
  if last[key] == sig then
    return
  end
  last[key] = sig
  device:set_field(LAST_EMITTED, last)
  local component = device.profile.components[component_id]
  if component then
    device:emit_component_event(component, event)
  end
end

local function emit_supported(device, s)
  if not s.variant then
    return
  end
  device:set_field(LAST_EMITTED, nil)
  emit(device, "heater", capabilities.thermostatMode.supportedThermostatModes({ "off", "heat" }, { visibility = { displayed = false } }))
  local r = s.variant.setpoint_f
  emit(device, "heater", capabilities.thermostatHeatingSetpoint.heatingSetpointRange({ value = { minimum = r.min, maximum = r.max, step = 1 }, unit = "F" }, { visibility = { displayed = false } }))
end

local function emit_state(device, s, dps)
  local v = s.variant
  if not v then
    return -- no model selected: connectivity only, nothing interpreted
  end
  local d = v.dp

  if dps[d.power] ~= nil then
    emit(device, "main", dps[d.power] and capabilities.switch.switch.on() or capabilities.switch.switch.off())
  end

  local unit = Heat.unit(v, dps)
  local current = dps[unit == "f" and d.temp_current_f or d.temp_current_c]
  if current ~= nil then
    emit(device, "main", capabilities.temperatureMeasurement.temperature({ value = current, unit = unit:upper() }))
  end

  local step = tonumber(dps[d.flame_brightness])
  if step then
    emit(device, "flame", capabilities.switchLevel.level(math.floor(step * 100 / v.flame_brightness_steps + 0.5)))
  end

  local color = dps[d.flame_color]
  for _, c in ipairs(v.flame_colors) do
    if color ~= nil and c.value == tostring(color) then
      emit(device, "flame", flameColor.color(c.name))
    end
  end

  if dps[d.heat_level] ~= nil then
    local heating = Heat.is_heating(v, dps)
    emit(device, "heater", capabilities.thermostatMode.thermostatMode(heating and "heat" or "off"))
    local name = v.heat_levels[tostring(dps[d.heat_level])]
    if name then
      emit(device, "heater", heatLevel.heatLevel(name))
    end
  end

  local setpoint = dps[unit == "f" and d.temp_set_f or d.temp_set_c]
  if setpoint ~= nil then
    emit(device, "heater", capabilities.thermostatHeatingSetpoint.heatingSetpoint({ value = setpoint, unit = unit:upper() }))
  end
end

-- Device I/O ------------------------------------------------------------

local poll -- forward declaration

--- Writes DPs given by name. No checks here: callers decide what's allowed.
local function send(device, s, writes, what)
  local dps = {}
  for name, value in pairs(writes) do
    local dp = s.variant.dp[name]
    if not dp then
      log.error(string.format("%s: model has no '%s' data point; not sending %s", device.label, name, what))
      return false
    end
    dps[dp] = value
  end
  if next(dps) == nil then
    return true
  end
  log.info(string.format("%s: sending %s", device.label, what))
  local ok, err = TuyaClient.set_dps(s.ip, s.key, s.device_id, dps)
  if not ok then
    log.warn(string.format("%s: %s failed: %s", device.label, what, tostring(err)))
  end
  device.thread:call_with_delay(VERIFY_DELAY, function() poll(device) end)
  return ok
end

-- Auto-off ---------------------------------------------------------------

local function cancel_auto_off(device)
  local t = device:get_field(AUTO_OFF_TIMER)
  if t then
    device.thread:cancel_timer(t)
    device:set_field(AUTO_OFF_TIMER, nil)
  end
end

--- Called after every status read.
local function check_auto_off(device, s, dps)
  if not s.variant then
    return
  end
  local started = device:get_field(HEAT_STARTED)
  local new_started, action, wait = Heat.auto_off(s.variant, dps, s.heat, started, os.time())
  if new_started ~= started then
    device:set_field(HEAT_STARTED, new_started, { persist = true })
    if new_started then
      log.info(string.format("%s: heat is on; auto-off in %d min", device.label, s.heat.auto_off_min))
    end
  end
  if action == "none" then
    cancel_auto_off(device)
  elseif action == "off" then
    cancel_auto_off(device)
    log.warn(string.format("%s: auto-off: heat has been on for %d min, turning it off", device.label, s.heat.auto_off_min))
    send(device, s, Heat.off_writes(s.variant), "heat off (auto-off)")
  elseif action == "arm" and not device:get_field(AUTO_OFF_TIMER) then
    device:set_field(AUTO_OFF_TIMER, device.thread:call_with_delay(math.max(1, wait), function()
      device:set_field(AUTO_OFF_TIMER, nil)
      poll(device) -- re-reads state, then check_auto_off turns heat off if still due
    end))
  end
end

-- Polling ----------------------------------------------------------------

poll = function(device)
  local s = settings(device)
  if not s.configured then
    log.warn(string.format("%s: enter IP, device ID and local key in the device settings", device.label))
    return
  end
  local dps, err = TuyaClient.query_status(s.ip, s.key, s.device_id)
  if not dps then
    local failures = (device:get_field(FAILURES) or 0) + 1
    device:set_field(FAILURES, failures)
    log.warn(string.format("%s: status read failed (%d): %s", device.label, failures, tostring(err)))
    if failures >= OFFLINE_AFTER or tostring(err):find("local key", 1, true) then
      device:offline()
    end
    return
  end
  device:set_field(FAILURES, 0)
  device:online()

  -- Some DPs (e.g. child lock) only appear after they change: merge, never
  -- treat a missing DP as false.
  local merged = device:get_field(LAST_DPS) or {}
  for k, val in pairs(dps) do
    merged[k] = val
  end
  device:set_field(LAST_DPS, merged)

  if not s.variant then
    log.info(string.format("%s: reachable. Pick your fireplace model in settings to enable controls", device.label))
    return
  end
  emit_state(device, s, merged)
  check_auto_off(device, s, merged)
end

local function start_polling(device)
  local existing = device:get_field(POLL_TIMER)
  if existing then
    device.thread:cancel_timer(existing)
  end
  cancel_auto_off(device)
  local s = settings(device)
  emit_supported(device, s)
  device.thread:call_with_delay(1, function() poll(device) end)
  device:set_field(POLL_TIMER, device.thread:call_on_schedule(s.poll_interval, function() poll(device) end, "poll"))
end

-- Commands ---------------------------------------------------------------

--- Returns settings if commands may be sent, else logs why and re-reads.
local function writable(device, what)
  local s = settings(device)
  if not s.configured then
    log.warn(string.format("%s: not configured; ignoring %s", device.label, what))
    return nil
  end
  if not s.variant then
    log.warn(string.format("%s: no fireplace model selected, so the driver is read-only; ignoring %s", device.label, what))
    poll(device)
    return nil
  end
  return s
end

local function refused(device, what, why)
  log.warn(string.format("%s: %s refused: %s", device.label, what, why))
  device:set_field(LAST_EMITTED, nil) -- re-emit so the app snaps back
  poll(device)
end

local function handle_on(_, device)
  local s = writable(device, "power on")
  if s then send(device, s, { power = true }, "power on") end
end

local function handle_off(_, device)
  local s = writable(device, "power off")
  if s then send(device, s, { power = false }, "power off") end
end

local function handle_set_level(_, device, command)
  local s = writable(device, "flame brightness")
  if not s then return end
  local steps = s.variant.flame_brightness_steps
  local pct = math.max(1, math.min(100, tonumber(command.args.level) or 100))
  local step = math.max(1, math.min(steps, math.ceil(pct * steps / 100)))
  send(device, s, { flame_brightness = tostring(step) }, "flame brightness " .. step)
end

local function handle_set_color(_, device, command)
  local s = writable(device, "flame color")
  if not s then return end
  for _, c in ipairs(s.variant.flame_colors) do
    if c.name == command.args.color then
      send(device, s, { flame_color = c.value }, "flame color " .. c.name)
      return
    end
  end
  refused(device, "flame color", "unknown color '" .. tostring(command.args.color) .. "'")
end

local function heat_on(device, level)
  local what = "heat on" .. (level and (" " .. level) or "")
  local s = writable(device, what)
  if not s then return end
  local writes, why = Heat.on_writes(s.variant, device:get_field(LAST_DPS) or {}, s.heat, level)
  if not writes then
    return refused(device, what, why)
  end
  send(device, s, writes, what)
end

local function heat_off(device)
  local s = writable(device, "heat off")
  if s then send(device, s, Heat.off_writes(s.variant), "heat off") end
end

local function handle_thermostat_mode(_, device, command)
  local mode = command.args.mode
  if command.command == "heat" then mode = "heat" elseif command.command == "off" then mode = "off" end
  if mode == "heat" then
    heat_on(device, nil)
  elseif mode == "off" then
    heat_off(device)
  else
    refused(device, "thermostat mode", "unsupported mode '" .. tostring(mode) .. "'")
  end
end

local function handle_set_heat_level(_, device, command)
  heat_on(device, command.args.heatLevel)
end

local function handle_set_setpoint(_, device, command)
  local s = writable(device, "heat setpoint")
  if not s then return end
  if not s.heat.allow then
    return refused(device, "heat setpoint", "heat control is turned off in the device settings")
  end
  local dps = device:get_field(LAST_DPS) or {}
  local unit = Heat.command_unit(command.args.setpoint) -- the app may send C
  local writes, why = Heat.setpoint_writes(s.variant, dps, command.args.setpoint, unit)
  if not writes then
    return refused(device, "heat setpoint", why)
  end
  send(device, s, writes, "heat setpoint " .. tostring(command.args.setpoint))
end

local function handle_refresh(_, device)
  device:set_field(LAST_EMITTED, nil)
  poll(device)
end

-- Lifecycle --------------------------------------------------------------

local function device_init(_, device)
  start_polling(device)
end

local function device_added(_, device)
  log.info(string.format("%s added: enter IP, device ID, local key and model in its settings", device.label))
end

local function info_changed(_, device, _, args)
  local old = args and args.old_st_store and args.old_st_store.preferences or {}
  local p = device.preferences or {}
  for _, k in ipairs({ "ipAddress", "deviceId", "localKey", "model", "pollInterval",
                       "allowHeat", "heatAutoOffMinutes", "heatStartSetpoint" }) do
    if old[k] ~= p[k] then
      device:set_field(FAILURES, 0)
      device:set_field(LAST_DPS, nil)
      start_polling(device)
      return
    end
  end
end

local function device_removed(_, device)
  local existing = device:get_field(POLL_TIMER)
  if existing then
    device.thread:cancel_timer(existing)
  end
  cancel_auto_off(device)
end

local function discovery(driver, _, _)
  for _, device in ipairs(driver:get_devices()) do
    if device.device_network_id:find("^touchstone%-fireplace%-") then
      return -- one placeholder only; more fireplaces come later
    end
  end
  local ok, err = driver:try_create_device({
    type = "LAN",
    device_network_id = FIRST_DNI,
    label = "Touchstone Fireplace",
    profile = PROFILE,
    manufacturer = "Touchstone",
    model = "Wi-Fi Fireplace",
    vendor_provided_label = "Touchstone Fireplace",
  })
  if not ok and not tostring(err):find("DNI already exists") then
    log.error("could not create device: " .. tostring(err))
  end
end

local driver = Driver("touchstone-fireplace", {
  discovery = discovery,
  lifecycle_handlers = {
    init = device_init,
    added = device_added,
    infoChanged = info_changed,
    removed = device_removed,
  },
  capability_handlers = {
    [capabilities.switch.ID] = {
      [capabilities.switch.commands.on.NAME] = handle_on,
      [capabilities.switch.commands.off.NAME] = handle_off,
    },
    [capabilities.switchLevel.ID] = {
      [capabilities.switchLevel.commands.setLevel.NAME] = handle_set_level,
    },
    [flameColor.ID] = {
      [flameColor.commands.setColor.NAME] = handle_set_color,
    },
    [capabilities.thermostatMode.ID] = {
      [capabilities.thermostatMode.commands.setThermostatMode.NAME] = handle_thermostat_mode,
      [capabilities.thermostatMode.commands.heat.NAME] = handle_thermostat_mode,
      [capabilities.thermostatMode.commands.off.NAME] = handle_thermostat_mode,
    },
    [heatLevel.ID] = {
      [heatLevel.commands.setHeatLevel.NAME] = handle_set_heat_level,
    },
    [capabilities.thermostatHeatingSetpoint.ID] = {
      [capabilities.thermostatHeatingSetpoint.commands.setHeatingSetpoint.NAME] = handle_set_setpoint,
    },
    [capabilities.refresh.ID] = {
      [capabilities.refresh.commands.refresh.NAME] = handle_refresh,
    },
  },
})

driver:run()
