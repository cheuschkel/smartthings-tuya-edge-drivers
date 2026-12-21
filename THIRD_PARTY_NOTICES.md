# Third-party code

## Skyfan driver (ST-SmartHome)
`drivers/touchstone-fireplace/src/tuya_protocol.lua`, `drivers/touchstone-fireplace/src/tuya_client.lua` and
`drivers/touchstone-fireplace/src/crc32.lua` are adapted from
github.com/ST-SmartHome/smartthings-drivers (`skyfan-driver`).
MIT License, Copyright (c) 2026 ST-SmartHome.

## lockbox
`drivers/touchstone-fireplace/src/lockbox/` is the lockbox crypto library as bundled by the Skyfan
driver. MIT License, Copyright (c) 2015 James L. Full text in
`drivers/touchstone-fireplace/src/lockbox/LICENSE`.

## OmniBreeze fan driver
`drivers/omnibreeze-fan/src/tuya34.lua` contains a SHA-256/HMAC adapted from
the Skyfan driver's `tuya35.lua` (MIT, Copyright (c) 2026 ST-SmartHome, as
above). Its 3.4 protocol logic was written from tinytuya
(github.com/jasonacox/tinytuya, MIT License, Copyright (c) 2021 Jason Cox);
no tinytuya code is copied. `drivers/omnibreeze-fan/src/tuya_client.lua`
follows the structure of the Skyfan-derived fireplace client.
`drivers/omnibreeze-fan/src/lockbox/` is an identical copy of the lockbox
library above (`tests/run_all.sh` checks that the copies match).
