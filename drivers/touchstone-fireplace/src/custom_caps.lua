--- IDs of this driver's custom capabilities. The namespace is assigned by
--- SmartThings when the first custom capability is created in the owner's
--- account (capabilities/*.json, created with the SmartThings CLI).
local NAMESPACE = "reasonghost62682"

return {
  FLAME_COLOR = NAMESPACE .. ".flameColor",
  HEAT_LEVEL = NAMESPACE .. ".heatLevel",
}
