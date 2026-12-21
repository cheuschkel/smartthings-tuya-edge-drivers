# Touchstone "9-color Fireplace" — product ID `rqs9tocjz6k6jlhj`

| | |
|---|---|
| Seen on | Touchstone Sideline Deluxe Gold 60" recessed, model 86276 (2024) |
| Tuya category | `qn` (heater) |
| Wi-Fi module | `GM-EF21011` |
| Protocol | 3.3 |
| Status | **Verified** on one unit, 2026-12-20 |

Sources: Tuya cloud thing model (`GET /v2.0/cloud/thing/{id}/model`), plus a
read-only watch of local status while the owner pressed buttons on the remote
and in the Smart Life app. Nothing was written to the device during mapping.

## Data points

| DP | Code | Access | Type | Values | Meaning | Confirmed by |
|---|---|---|---|---|---|---|
| 1 | `switch` | rw | bool | | Whole-unit power (flames, heat, everything) | Remote power off/on |
| 2 | `temp_set` | rw | int | 20–30 °C | Heat setpoint in °C | Model only |
| 3 | `temp_current` | ro | int | 0–50 °C | Room temperature in °C | Status |
| 5 | `level` | rw | enum | `"0"` off, `"1"` Low (750 W), `"2"` High (1500 W) | Heat level | Remote heat button |
| 13 | `temp_unit_convert` | rw | enum | `c`, `f` | Display unit | Status |
| 14 | `temp_set_f` | rw | int | 68–88 °F | Heat setpoint in °F | Remote heat button |
| 15 | `temp_current_f` | ro | int | 32–122 °F | Room temperature in °F | Status |
| 101 | `FLAMECOLOUR` | rw | enum | `"1"`–`"9"` | Flame color; equals the `C1`–`C9` code on the display | Remote color button |
| 102 | `FLAMELIGHT` | rw | enum | `"1"`–`"5"` | Flame brightness `L1`–`L5`; the button wraps 5 → 1 | Remote brightness button |
| 106 | `TIMER` | **write-only** | raw | max 128 bytes | Countdown / schedule. Never reported; format unknown | Model only |
| 107 | `HeatDisable` | rw | bool | | Blocks heat when true. Not exposed in the Smart Life app | Model only |
| 108 | `Lock` | rw | bool | | Child lock. Only reported after it changes | Smart Life app |

### Flame colors (named by the owner, 2026-12-20)

| Value | Display | Colors |
|---|---|---|
| `"1"` | C1 | Orange |
| `"2"` | C2 | Green |
| `"3"` | C3 | Blue |
| `"4"` | C4 | White |
| `"5"` | C5 | Green + Orange |
| `"6"` | C6 | Blue + Orange |
| `"7"` | C7 | Orange + White |
| `"8"` | C8 | Blue + Green |
| `"9"` | C9 | Green + White |

## Behavior worth knowing

- **Power off clears heat.** Turning DP 1 off also sets DP 5 to `"0"` in the
  same report. Turning power back on leaves DP 5 at `"0"`: heat never resumes
  by itself after a power cycle. Flame color and brightness are remembered.
- **Remote heat button cycles:** off → Low → High → setpoint 68, 69 … 88 °F →
  off. The setpoint stays where it was left (it stayed at 88 °F).
- **Changing the heat level resets the setpoint to 68 °F.** Seen from the
  driver 2026-12-20: heat on at Low with 70 °F, then a write of only DP 5 =
  `"2"` (High); the next report had DP 14 = 68. Matches the remote, whose
  setpoint cycle restarts at 68 after High.
- **Only the active unit's setpoint changes.** With the display in °F, DP 14
  changed and DP 2 did not.
- **Some DPs are silent until they change.** DP 108 was missing from status
  until toggled. The driver must not treat a missing DP as `false`.
- **Built-in protection** (from the manual): a thermal cutoff, and the heater
  turns off (and Wi-Fi disconnects, display `P4`) at a room temperature of
  88 °F or more. The heater only runs while the flames are on.
- **Room temperature reads low on one install.** 2026-12-20 ~04:30Z, no heat
  for a while: fireplace DP 15 = 66 °F while a SmartThings motion sensor in the
  same room read 71.9 °F (other basement sensors 68–73 °F). One reading only.
  If it holds, the built-in thermostat runs longer than its setpoint suggests
  and the 88 °F cutoff trips later. Recessed install; the sensor is inside the
  unit.
- **Not in this model:** ember bed or log lights, flame speed, sounds.

## Open questions

- Format of DP 106 (timer). The app's schedule writes are not visible in
  Tuya's cloud device log.
- How DP 107 (heat-disable) interacts with DP 5 and the remote's heat button.
- Whether DP 108 (child lock) blocks the panel, the remote, or both.
