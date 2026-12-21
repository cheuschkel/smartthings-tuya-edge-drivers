# Touchstone fireplace: SmartThings Edge LAN driver

Controls a Touchstone Wi-Fi electric fireplace (Tuya, protocol 3.3) directly
over your local network, with no cloud: power, flame brightness, flame color,
room temperature, and heat (off / Low / High, setpoint) behind an opt-in.

Verified models: see `docs/devices/` (currently product ID
`rqs9tocjz6k6jlhj`, the "9-color" fireplace in the Sideline Deluxe 86276).
Other Touchstone models use different data points; see "Other models".

## ⚠️ Heat safety

This is a heater. Read this before enabling heat control.

- Heat control is **off by default**. Turn on **Allow heat control** in the
  device settings to let SmartThings turn the heater on.
- Every time heat comes on, the driver turns it off again after **Heat
  auto-off** minutes (default 120, max 480). This includes heat started from
  the remote or the fireplace's own panel, while heat control is allowed.
- **The auto-off runs on your hub.** If the hub is offline or loses the
  fireplace, it cannot turn the heat off. The fireplace's own protections
  still apply: its overheat cutoff, the heater shutting off at 88 °F room
  temperature (by its own sensor), and heat never resuming after a power cut.
- Turning heat on always sends **Heat setpoint at start** (default 70 °F),
  because the fireplace keeps whatever setpoint was last used.
- The fireplace's built-in temperature sensor sits inside the unit and can
  read several degrees off the real room temperature (on one recessed install
  it read about 6 °F low). For automations, prefer a separate room sensor.
- Don't use SmartThings to run the heater while nobody is home.

## Setup

1. Pair the fireplace with the **Smart Life** app on a **2.4 GHz** network
   that your SmartThings hub is on, and reserve its IP address in your router.
   (The Touchstone app works too, but you'll need Smart Life or Tuya Smart to
   get the local key.) Hold the fireplace's POWER button 10–15 s until the
   display shows `P0` to enter pairing mode.
2. Get the fireplace's device ID and local key, e.g. with
   [tinytuya](https://github.com/jasonacox/tinytuya): `pip install tinytuya`,
   then `python -m tinytuya wizard` with a free Tuya IoT developer project
   linked to your Smart Life account. Keep the key private.
3. Enroll your hub in the driver's channel and install the driver, then in the
   SmartThings app: **Add device → Scan nearby**. A "Touchstone Fireplace"
   appears.
4. In the device's settings, enter the IP address, device ID and local key
   (paste it; don't type it), then pick your **Fireplace model**. Until a
   model is picked, the driver only checks that the fireplace is reachable
   and sends nothing.

## Controls

| Section | Control | Notes |
|---|---|---|
| Fireplace | On/off | Whole unit. Turning it off also turns heat off |
| Fireplace | Temperature | The fireplace's own sensor (see above) |
| Flame | Brightness | 5 steps (20 % each) |
| Flame | Color | 9 presets: Orange, Green, Blue, White, and five two-color mixes |
| Heater | Mode | Off / heat (needs **Allow heat control**) |
| Heater | Heat level | Low (750 W) / High (1500 W). Changing it resets the fireplace's setpoint to 68 °F |
| Heater | Heating temperature | 68–88 °F |

## Notes

- The local key setting is masked in the mobile app only: it is visible in
  plain text at my.smartthings.com/advanced and through the API.
- If you re-pair the fireplace, its local key changes: enter the new one.
- The fireplace's own timer and child lock are not supported yet.

## Other models

Touchstone fireplaces report different Tuya product IDs with different data
points. If yours isn't listed under the model setting, please open an issue
with its product ID (shown by `python -m tinytuya scan`). Don't pick a model
that isn't yours: the same data point can mean different things on different
models.
