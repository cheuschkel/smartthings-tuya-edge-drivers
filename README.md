# SmartThings Edge LAN drivers for Tuya devices

Community [SmartThings Edge](https://developer.smartthings.com/docs/devices/hub-connected/get-started)
drivers that control Tuya-based Wi-Fi devices directly over your local
network. Your SmartThings hub talks to the device itself: no Tuya cloud at
runtime, and it keeps working when the internet is down.

These are community drivers, not certified by SmartThings, Tuya or the device
makers. Use them at your own risk.

| Driver | Devices | Status |
|---|---|---|
| [Touchstone fireplace](drivers/touchstone-fireplace/) | Touchstone Wi-Fi electric fireplaces (verified: Sideline Deluxe 86276) | Working: power, flames, heat with auto-off |
| [OmniBreeze fan](drivers/omnibreeze-fan/) | OmniBreeze Wi-Fi tower fan 5M-F | **Untested on a real fan** (offline tests pass) |

## What you need

- A SmartThings hub that runs Edge drivers, on the same local network as the
  device.
- The device paired in the **Smart Life** (or Tuya Smart) app on a 2.4 GHz
  network, with a reserved IP address.
- The device's **local key** and **device ID**. The usual way is
  [tinytuya](https://github.com/jasonacox/tinytuya)'s wizard with a free Tuya
  IoT developer project. Edge drivers can't do this for you.

Each driver's README has its setup steps and limits. **The fireplace is a
heater: read its safety section before turning on heat control.**

## How it's built

- [docs/design.md](docs/design.md) — design, safety model and decisions.
- [docs/devices/](docs/devices/) — verified data-point maps, one per Tuya
  product ID, with how each data point was confirmed.
- `tests/run_all.sh` — offline tests: the Lua Tuya protocol code is checked
  byte for byte against tinytuya, plus the heat-safety and mapping rules.

## Adding a device

Data-point maps come from the Tuya cloud's device model plus a read-only
watch of the device while someone presses its buttons (`tools/watch_dps.py`).
Never by sending commands to an unknown device. If you have a model that
isn't listed, open an issue with its Tuya product ID.

## Credits and license

MIT License, see [LICENSE](LICENSE). Tuya protocol code is adapted from the
MIT-licensed Skyfan driver by ST-SmartHome; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Data-point research
cross-checked with [tuya-local](https://github.com/make-all/tuya-local) and
[tinytuya](https://github.com/jasonacox/tinytuya).
