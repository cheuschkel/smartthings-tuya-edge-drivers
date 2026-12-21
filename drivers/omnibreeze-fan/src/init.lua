--- OmniBreeze Wi-Fi tower fan (Tuya protocol 3.4): SmartThings Edge LAN driver.
---
--- Controls: power, speed, oscillation, mode (normal/nature/sleep/smart);
--- reports room temperature. See docs/devices/kuskdnpwgso1qinx.md.
---
--- Never log the local key.

local Driver = require "st.driver"
local capabilities = require "st.capabilities"
local log = require "log"

local TuyaClient = require "tuya_client"
local Variants = require "variants"
local Fan = require "fan_logic"
local Custom = require "custom_caps"

local fanPreset = capabilities[Custom.FAN_PRESET]

local PROFILE = "omnibreeze-fan.v1"
local FIRST_DNI = "omnibreeze-fan-1"
local POLL_TIMER = "poll_timer"
local FAILURES = "poll_failures"
local LAST_DPS = "last_dps"
local LAST_EMITTED = "last_emitted"
local OFFLINE_AFTER = 3
local VERIFY_DELAY = 1.5

local PLACEHOLDER_KEY = "0000000000000000"
local PLACEHOLDER_IP = "192.168.1.100"

local function settings(device)
  local p = device.preferences or {}
  local s = {
    ip = p.ipAddress,
    key = p.localKey,
    model = p.model,
    poll_interval = tonumber(p.pollInterval) or 30,
  }
  s.variant = Variants.get(s.model)
  s.configured = s.ip ~= nil and s.ip ~= "" and s.ip ~= PLACEHOLDER_IP
    and s.key ~= nil and #s.key == 16 and s.key ~= PLACEHOLDER_KEY
  return s
end

-- Events -----------------------------------------------------------------

--- Emits only when the value changed since the last emit in this driver run.
local function emit(device, event)
  local last = device:get_field(LAST_EMITTED) or {}
  local k = event.capability.ID .. "/" .. event.attribute.NAME
  local v = event.value or {}
  local sig = type(v.value) == "table" and table.concat(v.value, ",") or tostring(v.value)
  sig = sig .. "|" .. tostring(v.unit)
  if last[k] == sig then
    return
  end
  last[k] = sig
  device:set_field(LAST_EMITTED, last)
  device:emit_event(event)
end

local function emit_supported(device, s)
  if not s.variant then
    return
  end
  device:set_field(LAST_EMITTED, nil)
  local hidden = { visibility = { displayed = false } }
  emit(device, capabilities.fanOscillationMode.supportedFanOscillationModes(Fan.SUPPORTED_OSC, hidden))
  emit(device, capabilities.fanOscillationMode.availableFanOscillationModes(Fan.SUPPORTED_OSC, hidden))
end

local function emit_state(device, s, dps)
  local st = Fan.state(s.variant, dps)
  if st.power ~= nil then
    emit(device, st.power and capabilities.switch.switch.on() or capabilities.switch.switch.off())
  end
  if st.speed ~= nil then
    emit(device, capabilities.fanSpeed.fanSpeed(st.speed))
  end
  if st.oscillation then
    emit(device, capabilities.fanOscillationMode.fanOscillationMode(st.oscillation))
  end
  if st.preset then
    emit(device, fanPreset.preset(st.preset))
  end
  if st.temperature then
    emit(device, capabilities.temperatureMeasurement.temperature({ value = st.temperature, unit = s.variant.temp_unit }))
  end
end

-- Device I/O ---------------------------------------------------------------

local poll

poll = function(device)
  local s = settings(device)
  if not s.configured then
    log.warn(string.format("%s: enter the IP address and local key in the device settings", device.label))
    return
  end
  local dps, err = TuyaClient.query_status(s.ip, s.key)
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

  -- Some DPs only appear after they change: merge, never treat missing as false.
  local merged = device:get_field(LAST_DPS) or {}
  for k, val in pairs(dps) do
    merged[k] = val
  end
  device:set_field(LAST_DPS, merged)

  if not s.variant then
    log.info(string.format("%s: reachable. Pick your fan model in settings to enable controls", device.label))
    return
  end
  emit_state(device, s, merged)
end

local function start_polling(device)
  local existing = device:get_field(POLL_TIMER)
  if existing then
    device.thread:cancel_timer(existing)
  end
  local s = settings(device)
  emit_supported(device, s)
  device.thread:call_with_delay(1, function() poll(device) end)
  device:set_field(POLL_TIMER, device.thread:call_on_schedule(s.poll_interval, function() poll(device) end, "poll"))
end

-- Commands -------------------------------------------------------------------

local function refused(device, what, why)
  log.warn(string.format("%s: %s refused: %s", device.label, what, why))
  device:set_field(LAST_EMITTED, nil) -- re-emit so the app snaps back
  poll(device)
end

--- Checks settings, maps `writes` to DPs and sends them; then re-reads state.
local function command(device, what, writes, why)
  local s = settings(device)
  if not s.configured then
    log.warn(string.format("%s: not configured; ignoring %s", device.label, what))
    return
  end
  if not s.variant then
    log.warn(string.format("%s: no fan model selected, so the driver is read-only; ignoring %s", device.label, what))
    return poll(device)
  end
  if type(writes) == "function" then
    writes, why = writes(s.variant)
  end
  if not writes then
    return refused(device, what, why)
  end
  local dps, err = Fan.to_dps(s.variant, writes)
  if not dps then
    return refused(device, what, err)
  end
  log.info(string.format("%s: sending %s", device.label, what))
  local ok, send_err = TuyaClient.set_dps(s.ip, s.key, dps)
  if not ok then
    log.warn(string.format("%s: %s failed: %s", device.label, what, tostring(send_err)))
  end
  device.thread:call_with_delay(VERIFY_DELAY, function() poll(device) end)
end

local function handle_on(_, device)
  command(device, "power on", { power = true })
end

local function handle_off(_, device)
  command(device, "power off", { power = false })
end

local function handle_set_speed(_, device, cmd)
  local speed = cmd.args.speed
  command(device, "speed " .. tostring(speed), function(v) return Fan.speed_writes(v, speed) end)
end

local function handle_set_oscillation(_, device, cmd)
  local mode = cmd.args.fanOscillationMode
  command(device, "oscillation " .. tostring(mode), function(v) return Fan.oscillation_writes(v, mode) end)
end

local function handle_set_preset(_, device, cmd)
  local name = cmd.args.preset
  command(device, "mode " .. tostring(name), function(v) return Fan.preset_writes(v, name) end)
end

local function handle_refresh(_, device)
  device:set_field(LAST_EMITTED, nil)
  start_polling(device)
end

-- Lifecycle ------------------------------------------------------------------

local function device_init(_, device)
  start_polling(device)
end

local function device_added(_, device)
  log.info(string.format("%s added: enter IP, local key and model in its settings", device.label))
end

local function info_changed(_, device, _, args)
  local old = args and args.old_st_store and args.old_st_store.preferences or {}
  local p = device.preferences or {}
  for _, k in ipairs({ "ipAddress", "localKey", "model", "pollInterval" }) do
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
end

local function discovery(driver, _, _)
  for _, device in ipairs(driver:get_devices()) do
    if device.device_network_id:find("^omnibreeze%-fan%-") then
      return -- one placeholder only; more fans come later
    end
  end
  local ok, err = driver:try_create_device({
    type = "LAN",
    device_network_id = FIRST_DNI,
    label = "OmniBreeze Fan",
    profile = PROFILE,
    manufacturer = "OmniBreeze",
    model = "Wi-Fi Tower Fan",
    vendor_provided_label = "OmniBreeze Fan",
  })
  if not ok and not tostring(err):find("DNI already exists") then
    log.error("could not create device: " .. tostring(err))
  end
end

local driver = Driver("omnibreeze-fan", {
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
    [capabilities.fanSpeed.ID] = {
      [capabilities.fanSpeed.commands.setFanSpeed.NAME] = handle_set_speed,
    },
    [capabilities.fanOscillationMode.ID] = {
      [capabilities.fanOscillationMode.commands.setFanOscillationMode.NAME] = handle_set_oscillation,
    },
    [fanPreset.ID] = {
      [fanPreset.commands.setPreset.NAME] = handle_set_preset,
    },
    [capabilities.refresh.ID] = {
      [capabilities.refresh.commands.refresh.NAME] = handle_refresh,
    },
  },
})

driver:run()
