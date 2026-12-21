"""Cross-check the driver's Lua Tuya 3.3 codec against tinytuya (test key only)."""
import json, subprocess, sys, os
import tinytuya
from tinytuya.core import pack_message, unpack_message, TuyaMessage, encrypt
from tinytuya.core.crypto_helper import AESCipher

KEY = b"0123456789abcdef"
here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(here)
libs = sys.argv[1]
env = dict(os.environ, LUA_PATH=f"{root}/drivers/touchstone-fireplace/src/?.lua;{root}/drivers/touchstone-fireplace/src/?/init.lua;{libs}/?.lua;{libs}/?/init.lua;;")

def lua(*a):
    return subprocess.run(["lua", f"{here}/protocol_crosscheck.lua", *a], env=env, capture_output=True, text=True, check=True).stdout

# 1) Lua encodes a CONTROL frame -> tinytuya parses and decrypts it.
frame = bytes.fromhex(lua("encode"))
msg = unpack_message(frame, no_retcode=True)
assert msg.cmd == 7 and msg.seqno == 42 and msg.crc_good, msg
payload = msg.payload
assert payload[:3] == b"3.3" and payload[3:15] == b"\0" * 12, payload[:15]
plain = AESCipher(KEY).decrypt(payload[15:], use_base64=False, decode_text=False)
body = json.loads(plain)
assert body["dps"] == {"1": True, "101": "7"}, body
print("lua -> tinytuya: OK", body["dps"])

# 2) tinytuya builds a device-style status reply (0x0a, with retcode) -> Lua decodes it.
reply = {"devId": "testdevice0000000000aa", "dps": {"1": True, "5": "1", "101": "6", "102": "1", "107": False}}
enc = AESCipher(KEY).encrypt(json.dumps(reply).encode(), use_base64=False, pad=True)
for label, pl in [("retcode+cipher", b"\0\0\0\0" + enc), ("plain cipher", enc)]:
    raw = pack_message(TuyaMessage(7, 0x0a, 0, pl, 0, True, 0x55AA, None), hmac_key=None)
    out = lua("decode", raw.hex())
    cmd, js = out.split(" ", 1)
    assert int(cmd) == 0x0a and json.loads(js)["dps"] == reply["dps"], out
    print(f"tinytuya -> lua ({label}): OK")

# 3) Wrong key must not decode to a status.
bad = AESCipher(b"fedcba9876543210").encrypt(json.dumps(reply).encode(), use_base64=False, pad=True)
raw = pack_message(TuyaMessage(8, 0x0a, 0, bad, 0, True, 0x55AA, None), hmac_key=None)
out = subprocess.run(["lua", f"{here}/protocol_crosscheck.lua", "decode", raw.hex()], env=env, capture_output=True)
assert b'"dps"' not in out.stdout, out.stdout
print("wrong key rejected: OK")
