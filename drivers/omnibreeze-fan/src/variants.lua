--- Data-point tables per verified fan variant, keyed by Tuya product ID.
--- The LAN protocol does not report the product ID, so the user's "model"
--- setting picks the table. With no model selected the driver is read-only.
---
--- Add a variant only from a verified map in docs/devices/<product-id>.md.

local Variants = {}

Variants["kuskdnpwgso1qinx"] = {
  name = "OmniBreeze Tower Fan 5M-F (5 speeds)",
  dp = {
    power = "1",
    preset = "2",
    speed = "3",
    oscillate = "5",
    key_tone = "13",   -- not exposed
    display = "15",    -- not exposed
    temp_current = "21",
    timer = "22",      -- not exposed
  },
  speed_min = 1,
  speed_max = 5,
  speed_type = "integer", -- DP 3 is sent as a number
  presets = {
    { value = "0", name = "Normal" },
    { value = "1", name = "Nature" },
    { value = "2", name = "Sleep" },
    { value = "3", name = "Smart" },
  },
  temp_unit = "F",
}

function Variants.get(model)
  if model == nil or model == "none" then
    return nil
  end
  return Variants[model]
end

return Variants
