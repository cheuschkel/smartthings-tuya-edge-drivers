# SmartThings Edge LAN drivers for Tuya devices

Community SmartThings Edge (Lua) drivers that control Tuya Wi-Fi devices
directly over the local network (no cloud at runtime). Distributed on a
shared Edge channel; not WWST-certified.

Personal setup notes (home network, hub and device IDs, account details) live
in `CLAUDE.local.md`, which is git-ignored. Never move them into this file.

## Layout

- `drivers/touchstone-fireplace/` — Touchstone Wi-Fi fireplaces, Tuya 3.3.
- `drivers/omnibreeze-fan/` — OmniBreeze tower fan, Tuya 3.4.
- `drivers/*/src/variants.lua` — DP tables per Tuya product ID. Model
  "none" = read-only: the driver sends nothing.
- `docs/design.md` — design, safety model, decisions, open questions.
- `docs/devices/<product-id>.md` — verified DP map per variant, with how each
  DP was confirmed. Add a variant to `variants.lua` only from one of these.
- `capabilities/` — custom capability definitions and presentations.
- `tools/watch_dps.py` — read-only DP watcher used for mapping.
- `tests/` — offline tests; `tests/run_all.sh <lua_libs dir>` runs them all.
  lua_libs = the SmartThingsEdgeDrivers `lua_libs` release (API v22),
  unpacked anywhere. Needs Lua and the project's `.venv` with tinytuya.

## Safety rules (heaters run this code)

- Write nothing to a device until its variant's DP map is verified: the same
  DP number means different things on different variants.
- Heat is opt-in per device, always has a driver auto-off (default 2 h,
  max 8 h), always sends a setpoint when turned on, and turning heat off is
  always allowed. The driver never writes heat-disable.
- No heat tests on a real device unless its owner is in the room and agrees.
- Never print, log or commit a Tuya local key or Tuya API credentials. Keys
  live in git-ignored `devices.json` / `tuya-raw.json` / `snapshot.json`.

## Working conventions

- Map DPs from the Tuya cloud thing model (`/v2.0/cloud/thing/{id}/model`)
  plus a read-only watch while someone presses buttons. Never by writing.
- Cross-check protocol code against tinytuya with test keys only.
- SmartThings profile gotchas: "Fireplace" and "Heater" are not valid
  categories; enumeration option labels max 36 chars; `stringType: password`
  only masks a setting in the mobile app (the API and Advanced web show it);
  device settings can only be edited in the mobile app.
- The SmartThings app sends `setHeatingSetpoint` in Celsius even for a
  Fahrenheit device.
- Protocol code is adapted from the MIT-licensed Skyfan driver; keep
  `THIRD_PARTY_NOTICES.md` current when reusing more.
