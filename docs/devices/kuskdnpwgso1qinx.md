# OmniBreeze "Tower Fan-5M-F" — product ID `kuskdnpwgso1qinx`

| | |
|---|---|
| Seen on | OmniBreeze Tower Fan 5M-F |
| Tuya category | `fs` (fan) |
| Protocol | **3.4** (session key + HMAC-SHA256) |
| tuya-local | `omnibreeze_5speed_towerfan.yaml` (same DP map) |
| Status | Cloud model read 2026-12-20; **local watch pending** |

Sources: Tuya cloud thing model (`GET /v2.0/cloud/thing/{id}/model`) and
device status (`GET /v1.0/devices/{id}`), both 2026-12-20, compared with
tuya-local's YAML. Names translated from Chinese. A read-only local watch
(`tools/watch_dps.py ... 3.4`) while the owner presses buttons is still to
be done: until then, the "Confirmed by" column says "Model" for most DPs.

## Data points

| DP | Code | Access | Type | Values | Meaning | Confirmed by |
|---|---|---|---|---|---|---|
| 1 | `switch` | rw | bool | | Power | Model, cloud status |
| 2 | `mode` | rw | enum | `"0"`–`"3"` | Mode. tuya-local: `0` normal, `1` nature, `2` sleep, `3` smart. The model gives no names | Model (names unconfirmed) |
| 3 | `fan_speed` | rw | int | 1–5, step 1 | Speed. The cloud status calls it `fan_speed_percent` but the values are 1–5 | Model, cloud status |
| 5 | `switch_horizontal` | rw | bool | | Side-to-side oscillation | Model, cloud status |
| 13 | `fan_beep` | rw | bool | | Key tone | Model, cloud status |
| 15 | `light` | rw | bool | | Display ("屏显", screen display) on/off | Model, cloud status |
| 21 | `temp_current` | ro | int | 32–99 °F | Room temperature, °F | Model, cloud status (70) |
| 22 | `countdown_set` | rw | enum | `cancel`, `1h`…`12h` | Off timer | Model, cloud status |

## Behavior notes

- DP 2 (`mode`) was absent from the cloud status list while every other DP
  was present: it may only be reported after it changes (like the
  fireplace's child lock). The driver merges DPs and never treats a missing
  one as a value.
- The cloud reported a public IP for the fan while it was still on the mesh
  network; its LAN IP must come from a local scan.

## What the driver uses

Power (DP 1), speed (DP 3, 1–5; `fanSpeed` 0 = power off), oscillation
(DP 5, as `fanOscillationMode` `horizontal`/`off`), mode (DP 2, custom
capability `reasonghost62682.fanPreset`) and room temperature (DP 21).
Key tone, display and timer are not exposed in v1.
