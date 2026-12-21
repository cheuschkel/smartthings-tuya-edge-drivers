# OmniBreeze tower fan: SmartThings Edge LAN driver

Controls an OmniBreeze Wi-Fi tower fan (Tuya, protocol 3.4) directly over your
local network, with no cloud: power, speed 1–5, oscillation, mode
(Normal / Nature / Sleep / Smart), and room temperature.

Verified models: see `docs/devices/` (currently product ID `kuskdnpwgso1qinx`,
Tower Fan 5M-F).

## Setup
1. Pair the fan with the Smart Life app on a **2.4 GHz** network that your
   SmartThings hub is on, and reserve its IP address in your router.
2. Get the fan's local key, e.g. with `python -m tinytuya wizard` and a Tuya IoT
   developer account. Keep it private.
3. Enroll your hub in the driver's channel and install the driver, then in the
   SmartThings app: Add device → Scan nearby. An "OmniBreeze Fan" appears.
4. In the device's settings enter the IP address and local key, then pick your
   fan model. Until a model is picked the driver only reads status.

## Notes
- The local key setting is masked in the mobile app only: it is visible in
  plain text at my.smartthings.com/advanced and through the API.
- If you re-pair the fan in Smart Life, its local key changes: enter the new one.
- The fan allows few local connections at a time; the driver opens one per
  request and closes it.
