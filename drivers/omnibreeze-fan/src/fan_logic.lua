--- Pure mapping between Tuya DPs and SmartThings values (no SmartThings
--- libraries here, so tests/fan_spec.lua can run it in plain Lua).

local M = {}

M.OSC_ON = "horizontal" -- a tower fan swings side to side
M.OSC_OFF = "off"
M.SUPPORTED_OSC = { M.OSC_OFF, M.OSC_ON }

--- State read from merged DPs. Fields are nil when their DP is missing.
--- `speed` is 0 while the fan is off (fanSpeed convention).
function M.state(v, dps)
  local d = v.dp
  local s = {}
  if dps[d.power] ~= nil then
    s.power = dps[d.power] == true
  end
  local speed = tonumber(dps[d.speed])
  if s.power == false then
    s.speed = 0
  elseif speed then
    s.speed = speed
  end
  if dps[d.oscillate] ~= nil then
    s.oscillation = dps[d.oscillate] == true and M.OSC_ON or M.OSC_OFF
  end
  local preset = dps[d.preset]
  if preset ~= nil then
    for _, p in ipairs(v.presets) do
      if p.value == tostring(preset) then
        s.preset = p.name
      end
    end
  end
  local t = tonumber(dps[d.temp_current])
  if t then
    s.temperature = t
  end
  return s
end

local function speed_value(v, n)
  if v.speed_type == "string" then
    return tostring(n)
  end
  return math.tointeger(n) or n
end

--- DP writes (by name) for fanSpeed's setFanSpeed. 0 = off; above the top
--- speed is clamped to it.
function M.speed_writes(v, requested)
  local n = math.floor(tonumber(requested) or -1)
  if n < 0 then
    return nil, "invalid speed " .. tostring(requested)
  end
  if n == 0 then
    return { power = false }
  end
  n = math.max(v.speed_min, math.min(v.speed_max, n))
  return { power = true, speed = speed_value(v, n) }
end

function M.oscillation_writes(_, mode)
  if mode == M.OSC_ON then
    return { oscillate = true }
  elseif mode == M.OSC_OFF then
    return { oscillate = false }
  end
  return nil, "unsupported oscillation mode '" .. tostring(mode) .. "'"
end

function M.preset_writes(v, name)
  for _, p in ipairs(v.presets) do
    if p.name == name then
      return { preset = p.value }
    end
  end
  return nil, "unknown mode '" .. tostring(name) .. "'"
end

--- Maps write names to DP ids. Returns dps or nil, error.
function M.to_dps(v, writes)
  local dps = {}
  for name, value in pairs(writes) do
    local dp = v.dp[name]
    if not dp then
      return nil, "model has no '" .. name .. "' data point"
    end
    dps[dp] = value
  end
  return dps
end

function M.preset_names(v)
  local names = {}
  for i, p in ipairs(v.presets) do
    names[i] = p.name
  end
  return names
end

return M
