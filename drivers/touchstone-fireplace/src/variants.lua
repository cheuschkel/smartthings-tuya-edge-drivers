--- Data-point tables per verified fireplace variant, keyed by Tuya product ID.
--- The LAN protocol does not report the product ID, so the user's "model"
--- setting picks the table. With no model selected the driver is read-only.
---
--- Add a variant only from a verified map in docs/devices/<product-id>.md.

local Variants = {}

Variants["rqs9tocjz6k6jlhj"] = {
  name = "Touchstone 9-color fireplace (Sideline Deluxe 86276)",
  dp = {
    power = "1",
    temp_set_c = "2",
    temp_current_c = "3",
    heat_level = "5",
    temp_unit = "13",
    temp_set_f = "14",
    temp_current_f = "15",
    flame_color = "101",
    flame_brightness = "102",
    timer = "106",        -- write-only, format unknown: not used
    heat_disable = "107", -- never written by this driver
    child_lock = "108",   -- not exposed in v1
  },
  flame_brightness_steps = 5, -- "1".."5"
  -- Values "1".."9" are the C1..C9 codes on the display. Names confirmed by
  -- the owner of a 86276, 2026-12-20. Two-color names are alphabetical.
  flame_colors = {
    { value = "1", name = "Orange" },
    { value = "2", name = "Green" },
    { value = "3", name = "Blue" },
    { value = "4", name = "White" },
    { value = "5", name = "Green + Orange" },
    { value = "6", name = "Blue + Orange" },
    { value = "7", name = "Orange + White" },
    { value = "8", name = "Blue + Green" },
    { value = "9", name = "Green + White" },
  },
  heat_levels = { ["1"] = "low", ["2"] = "high" }, -- "0" = heat off
  heat_off = "0",
  setpoint_f = { min = 68, max = 88 },
  setpoint_c = { min = 20, max = 30 },
}

function Variants.get(model)
  if model == nil or model == "none" then
    return nil
  end
  return Variants[model]
end

return Variants
