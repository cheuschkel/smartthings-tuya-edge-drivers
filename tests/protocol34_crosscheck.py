"""Cross-check the fan driver's Lua Tuya 3.4 codec against tinytuya (test key only).

Python plays the device; every expected value comes from tinytuya's own 3.4
code (pack_message/unpack_message, AESCipher, and XenonDevice's session-key
steps). Run: .venv/bin/python -I tests/protocol34_crosscheck.py <lua_libs dir>
"""
import hashlib, hmac, json, os, subprocess, sys
import tinytuya
from tinytuya.core import pack_message, unpack_message, TuyaMessage
from tinytuya.core.crypto_helper import AESCipher
from tinytuya.core import command_types as CT

KEY = b"0123456789abcdef"
here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(here)
libs = sys.argv[1]
src = f"{root}/drivers/omnibreeze-fan/src"
env = dict(os.environ, LUA_PATH=f"{src}/?.lua;{src}/?/init.lua;{libs}/?.lua;{libs}/?/init.lua;;")
lua = subprocess.Popen(["lua", f"{here}/protocol34_crosscheck.lua"], env=env, text=True,
                       stdin=subprocess.PIPE, stdout=subprocess.PIPE)

def recv():
    line = lua.stdout.readline().strip()
    assert line, "lua exited early"
    tag, _, rest = line.partition(" ")
    return tag, rest

def recv_frame(key):
    tag, h = recv()
    assert tag == "FRAME", (tag, h)
    msg = unpack_message(bytes.fromhex(h), hmac_key=key, no_retcode=True)
    assert msg.crc_good, "HMAC from Lua did not verify in tinytuya"
    recv_frame.last = bytes.fromhex(h)
    return msg, AESCipher(key).decrypt(msg.payload, False, decode_text=False)

def send(cmd, plaintext, key, retcode=0, seq=1):
    enc = AESCipher(key).encrypt(plaintext, False) if plaintext else b""
    pl = (b"" if retcode is None else retcode.to_bytes(4, "big")) + enc
    raw = pack_message(TuyaMessage(seq, cmd, retcode, pl, 0, True, 0x55AA, None), hmac_key=key)
    lua.stdin.write(raw.hex() + "\n"); lua.stdin.flush()

# --- handshake: tinytuya's client steps compute what Lua must produce -------
dev = tinytuya.Device("testdevice0000000000aa", "127.0.0.1", KEY.decode(), version=3.4)
msg, nonce = recv_frame(KEY)
assert msg.cmd == CT.SESS_KEY_NEG_START and len(nonce) == 16, msg
print("NEG_START from lua: OK")
remote_nonce = bytes(range(0xA0, 0xB0))
resp = remote_nonce + hmac.new(KEY, nonce, hashlib.sha256).digest()
send(CT.SESS_KEY_NEG_RESP, resp, KEY, retcode=0)

dev.local_nonce, dev.remote_nonce, dev.local_key = nonce, b"", dev.real_local_key
rkey = TuyaMessage(1, CT.SESS_KEY_NEG_RESP, 0, AESCipher(KEY).encrypt(resp, False), 0, True)
step3 = dev._negotiate_session_key_generate_step_3(rkey)
msg, finish = recv_frame(KEY)
assert msg.cmd == CT.SESS_KEY_NEG_FINISH and finish == step3.payload, "FINISH differs from tinytuya"
print("NEG_FINISH matches tinytuya: OK")
dev._negotiate_session_key_generate_finalize()
session = dev.local_key
tag, h = recv()
assert tag == "SESSION" and bytes.fromhex(h) == session, (tag, h)
print("session key matches tinytuya: OK")

# --- status query ------------------------------------------------------------
msg, q = recv_frame(session)
assert msg.cmd == CT.DP_QUERY_NEW and q == b"{}", (msg.cmd, q)
status = {"dps": {"1": False, "2": "0", "3": 2, "5": True, "13": True, "15": True, "21": 72, "22": "cancel"}}
send(CT.DP_QUERY_NEW, json.dumps(status).encode(), session, retcode=0)
tag, rest = recv()
cmd, rc, js = rest.split(" ", 2)
assert tag == "STATUS" and int(cmd) == 0x10 and rc == "0" and json.loads(js) == status["dps"], rest
print("tinytuya status -> lua: OK")

# --- write: Lua frame must equal what tinytuya's _encode_message makes -------
msg, plain = recv_frame(session)
assert msg.cmd == CT.CONTROL_NEW and plain[:15] == b"3.4" + b"\0" * 12, plain[:15]
body = json.loads(plain[15:])
assert body == {"protocol": 5, "t": 1700000000, "data": {"dps": {"1": True, "3": 4}}}, body
dev.seqno = msg.seqno
from tinytuya.core.message_helper import MessagePayload
ref = dev._encode_message(MessagePayload(CT.CONTROL_NEW, plain[15:]))
assert ref == recv_frame.last, "control frame differs from tinytuya's"
print("lua control frame == tinytuya control frame, byte for byte: OK")
send(CT.CONTROL_NEW, b"", session, retcode=0)
tag, rest = recv()
assert tag == "ACK" and rest == f"{0x0d} 0 0", rest
print("empty ack: OK")

# --- push with the version header inside the encryption ----------------------
push = {"dps": {"3": 4}, "t": 1700000001}
send(CT.STATUS, b"3.4" + b"\0" * 12 + json.dumps(push).encode(), session, retcode=None)
tag, rest = recv()
cmd, rc, js = rest.split(" ", 2)
assert tag == "PUSH" and int(cmd) == 8 and json.loads(js) == push["dps"], rest
print("push (header inside encryption, no retcode): OK")

# --- wrong key ---------------------------------------------------------------
send(CT.STATUS, json.dumps(push).encode(), KEY, retcode=0)
tag, rest = recv()
assert tag == "WRONGKEY" and rest.startswith("nil HMAC"), rest
print("frame under the wrong key rejected: OK")

tag, rest = recv()
sha, mac = rest.split()
assert sha == hashlib.sha256(b"abc").hexdigest()
assert mac == hmac.new(b"key", b"The quick brown fox jumps over the lazy dog", hashlib.sha256).hexdigest()
print("sha256/hmac known answers: OK")
assert lua.wait(5) == 0
print("ALL OK")
