# Design: Touchstone fireplace Edge LAN driver

Status: draft, 2026-12-20. Audience: reviewers and future contributors.

## Goal

A community SmartThings Edge driver that controls Touchstone Wi-Fi electric
fireplaces (Tuya modules) directly over the local network, with no cloud
dependency at runtime. Distributed on a shared Edge channel. Not WWST-certified.

## Scope

- **v1:** power, flame color, flame brightness, room temperature, and heat
  (level + setpoint) behind an opt-in, for product `rqs9tocjz6k6jlhj`.
- **Later:** more Touchstone variants as owners contribute verified DP maps
  (see `docs/devices/`), child lock, the device's own timer (DP 106) once its
  format is known.
- **Out of scope:** Tuya cloud control, getting local keys for users, devices
  that are not Touchstone fireplaces.

## How it works

1. **Setup.** The user adds the device (Scan Nearby creates a placeholder),
   then enters IP, device ID and local key in the device's settings, and picks
   their **fireplace model**. Edge drivers cannot claim Tuya's UDP broadcast
   ports (6666/6667), so there is no automatic discovery; this is the same
   approach as the Skyfan driver.
2. **Transport.** Tuya local protocol over TCP 6668, version 3.3 for v1 (AES-
   128-ECB with the local key, CRC32, `0x55AA` framing). 3.4/3.5 can come from
   the Skyfan driver later if a variant needs it.
3. **State.** Poll status on an interval and after each command; read pushes
   while a connection is open. A DP missing from a report means "unknown", not
   false (DP 108 only appears after it changes).
4. **Commands.** Map capability commands to DP writes, then read state back
   to confirm. Retry a small number of times; mark the device offline after
   repeated failures.
5. **Variant profiles.** Each supported product ID has a Lua table (DP numbers,
   value maps, ranges) and a SmartThings profile. The LAN protocol does not
   report the product ID, so the user's **model** setting selects the table.

## Safety model

A stranger's heater runs this code, so heat is treated differently from
everything else.

| Rule | Why |
|---|---|
| **No model selected → read-only.** The driver shows status but sends nothing. | The same DP number means different things on different variants (DP 107 is heat-disable here, child lock on another Sideline). |
| **Heat is opt-in.** An "Allow heat control" setting, off by default. When off, heat commands are refused and heat is shown read-only. | The user decides whether a hub automation may turn on a heater. |
| **Every heat-on has a driver auto-off.** A "Heat auto-off after" setting: default 2 h, maximum 8 h (the fireplace's own timer range). When it expires the driver sets heat off (DP 5 = `"0"`), and it re-arms if heat is turned on any other way while the hub is watching. | The device's own timer (DP 106) is write-only with an unknown format, so the driver cannot use or verify it yet. |
| **Heat-on always sends a setpoint.** | The setpoint persists on the device (it was left at 88 °F, the maximum). |
| **The driver never sets heat-disable (DP 107) on its own.** | Changing it would silently change how the owner's remote behaves. |
| **Keys stay out of logs.** The local key is never logged, including at debug level. | Logs are shared in forum threads. |

What the driver auto-off cannot cover: if the hub is offline or loses the
device, it cannot turn heat off. The fireplace's own protections still apply:
thermal cutoff, heater off at 88 °F room temperature, and heat never resuming
after a power cycle. The README must say this plainly.

## SmartThings model

| Function | Capability | Component |
|---|---|---|
| Power | `switch` | main (category Switch) |
| Room temperature | `temperatureMeasurement` | main |
| Flame brightness L1–L5 | `switchLevel` (20/40/60/80/100 %) | flame |
| Flame color (9 named colors) | custom `flameColor` ("Color") | flame |
| Heat on/off | `thermostatMode` (`off`, `heat`) | heater |
| Heat setpoint | `thermostatHeatingSetpoint` (68–88 °F) | heater |
| Heat level Low/High | custom `heatLevel` ("Heat level") | heater |

Custom capabilities live in the owner's SmartThings namespace
(`capabilities/*.json`); the driver reads the namespace from
`drivers/touchstone-fireplace/src/custom_caps.lua`. Child lock is left out: the stock `lock`
capability would show up in Alexa/Google as a door lock.

### Heat behavior (implemented in `drivers/touchstone-fireplace/src/heat.lua`)

- Settings: **Allow heat control** (default off), **Heat auto-off** in minutes
  (default 120, 1–480), **Heat setpoint at start** (default 70 °F).
- Heat on (from mode, or by choosing Low/High while off) sends power on, the
  level (Low by default) and the start setpoint, in one write.
- Changing Low/High while heating changes only the level.
- Heat off is always accepted, even with heat control turned off.
- Auto-off runs only while heat control is allowed. It counts from when the
  driver first sees heat on (from SmartThings, the remote or the panel), is
  stored persistently, and survives driver restarts.
- With heat control off, the driver shows heat state but never turns heat on
  and never runs auto-off: the owner's remote keeps full control.

## Testing

- Unit tests for protocol encode/decode against captured frames.
- Edge integration tests (mocked socket) for each variant table and for every
  safety rule: read-only without a model, heat refused without opt-in,
  auto-off fires, setpoint always sent, key never logged.
- Manual heat tests only with the owner in the room.

## Decisions

| Date | Decision |
|---|---|
| 2026-12-20 | Community driver on a shared channel; no WWST for now. |
| 2026-12-20 | Local LAN only; no Tuya cloud at runtime. |
| 2026-12-20 | Protocol 3.3 for v1. |
| 2026-12-20 | Driver-side heat auto-off; device timer deferred until DP 106 is decoded. |
| 2026-12-20 | Flame color stays a named list (custom `flameColor`). No `colorControl` wheel: 5 of the 9 presets are two separate colors, which a single hue can't represent. |
| 2026-12-20 | Heat auto-off: default 2 h, maximum 8 h. |
| 2026-12-20 | License: MIT, to match the reused code. |
| 2026-12-20 | Reuse Skyfan driver code where it fits, with attribution (MIT; its bundled lockbox AES library is also MIT). |

## Open questions

- Whether the "model" setting should be validated against the DPs a device
  reports (e.g. refuse a model whose DPs don't appear).
- Whether to expose child lock through a custom capability.
- Whether the device should show heat controls at all when heat control is off.
