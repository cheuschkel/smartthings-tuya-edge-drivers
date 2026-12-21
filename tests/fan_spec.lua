-- Plain-Lua tests for drivers/omnibreeze-fan/src/fan_logic.lua (no SmartThings
-- libraries needed). Run from the repo root: lua tests/fan_spec.lua
package.path = "drivers/omnibreeze-fan/src/?.lua;" .. package.path
local Fan = require "fan_logic"
local Variants = require "variants"
local v = Variants.get("kuskdnpwgso1qinx")

local passed, failed = 0, 0
local function eq(a, b, what)
  local function ser(x)
    if type(x) ~= "table" then return tostring(x) .. ":" .. type(x) end
    local keys = {}
    for k in pairs(x) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. ser(x[k] ~= nil and x[k] or x[tonumber(k)]) end
    return "{" .. table.concat(out, ",") .. "}"
  end
  if ser(a) == ser(b) then passed = passed + 1 else
    failed = failed + 1
    print("FAIL " .. what .. ": got " .. ser(a) .. " want " .. ser(b))
  end
end

eq(Variants.get("none"), nil, "model none is read-only")
eq(Variants.get(nil), nil, "no model is read-only")

-- state
local dps = { ["1"] = true, ["2"] = "1", ["3"] = 4, ["5"] = true, ["21"] = 72 }
eq(Fan.state(v, dps), { power = true, speed = 4, oscillation = "horizontal", preset = "Nature", temperature = 72 }, "full state")
eq(Fan.state(v, { ["1"] = false, ["3"] = 4 }).speed, 0, "speed 0 while off")
eq(Fan.state(v, { ["5"] = false }).oscillation, "off", "oscillation off")
eq(Fan.state(v, { ["2"] = "9" }).preset, nil, "unknown preset ignored")
eq(Fan.state(v, {}), {}, "missing DPs give no state")
eq(Fan.state(v, { ["3"] = "2" }).speed, 2, "string speed accepted")

-- speed
eq(Fan.speed_writes(v, 0), { power = false }, "speed 0 = off")
eq(Fan.speed_writes(v, 3), { power = true, speed = 3 }, "speed 3")
eq(math.type(Fan.speed_writes(v, 3).speed), "integer", "speed sent as integer")
eq(Fan.speed_writes(v, 9), { power = true, speed = 5 }, "clamped to top speed")
eq(Fan.speed_writes(v, -1), nil, "negative refused")
eq(Fan.speed_writes(v, "x"), nil, "junk refused")

-- oscillation / preset
eq(Fan.oscillation_writes(v, "horizontal"), { oscillate = true }, "osc on")
eq(Fan.oscillation_writes(v, "off"), { oscillate = false }, "osc off")
eq(Fan.oscillation_writes(v, "vertical"), nil, "unsupported osc refused")
eq(Fan.preset_writes(v, "Sleep"), { preset = "2" }, "preset sleep")
eq(Fan.preset_writes(v, "Turbo"), nil, "unknown preset refused")
eq(Fan.preset_names(v), { "Normal", "Nature", "Sleep", "Smart" }, "preset names")

-- DP mapping
eq(Fan.to_dps(v, { power = true, speed = 3 }), { ["1"] = true, ["3"] = 3 }, "to_dps")
eq(Fan.to_dps(v, { nope = 1 }), nil, "unknown write refused")

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
