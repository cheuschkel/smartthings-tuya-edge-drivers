--- Tuya local LAN protocol 3.4: framing, session key, AES-128-ECB, HMAC.
---
--- Written from tinytuya's 3.4 implementation (github.com/jasonacox/tinytuya,
--- core/XenonDevice.py and core/message_helper.py) and checked against it by
--- tests/protocol34_crosscheck.py. The SHA-256 is adapted from the Skyfan
--- driver (github.com/ST-SmartHome/smartthings-drivers, skyfan-driver/src/
--- tuya35.lua), MIT License, Copyright (c) 2026 ST-SmartHome.
---
--- Frame (all big-endian):
---   4  prefix   0x000055AA
---   4  sequence
---   4  command
---   4  length   = payload + 32 (HMAC) + 4 (suffix)
---   N  payload  AES-128-ECB(PKCS7(plaintext)); device replies may carry a
---               clear 4-byte retcode first
---   32 HMAC-SHA256(key, prefix..payload)
---   4  suffix   0x0000AA55
--- Unlike 3.3, the "3.4" + 12 zero byte version header (for commands that
--- have one) is INSIDE the encryption, prepended to the JSON.
---
--- Session (one per TCP connection, before any command), key = local key:
---   -> 0x03 SESS_KEY_NEG_START   local nonce (16)
---   <- 0x04 SESS_KEY_NEG_RESP    remote nonce (16) .. HMAC(local_key, local nonce) (32)
---   -> 0x05 SESS_KEY_NEG_FINISH  HMAC(local_key, remote nonce); no reply
---   session key = AES-ECB(local_key, local nonce XOR remote nonce), no padding.
--- After that every frame (both directions) uses the session key for both
--- AES and HMAC. Status query is 0x10 with "{}"; writes are 0x0d with
--- {"protocol":5,"t":..,"data":{"dps":{..}}}.
---
--- Never log the local key or the session key.

local Lockbox = require("lockbox")
Lockbox.ALLOW_INSECURE = true -- AES-ECB is what Tuya's wire protocol requires.

local AES128 = require("lockbox.cipher.aes128")
local ECBMode = require("lockbox.cipher.mode.ecb")
local Array = require("lockbox.util.array")
local Stream = require("lockbox.util.stream")
local json = require("dkjson")

local Tuya34 = {}

local PREFIX = 0x000055AA
local SUFFIX = 0x0000AA55
local HMAC_LEN = 32

Tuya34.COMMAND = {
  SESS_KEY_NEG_START = 0x03,
  SESS_KEY_NEG_RESP = 0x04,
  SESS_KEY_NEG_FINISH = 0x05,
  CONTROL = 0x07,
  STATUS = 0x08,
  HEART_BEAT = 0x09,
  DP_QUERY = 0x0a,
  CONTROL_NEW = 0x0d,
  DP_QUERY_NEW = 0x10,
}

local C = Tuya34.COMMAND
local NO_HEADER = {
  [C.DP_QUERY] = true, [C.DP_QUERY_NEW] = true, [C.HEART_BEAT] = true,
  [C.SESS_KEY_NEG_START] = true, [C.SESS_KEY_NEG_RESP] = true, [C.SESS_KEY_NEG_FINISH] = true,
  [0x12] = true, -- UPDATEDPS
  [0x40] = true, -- LAN_EXT_STREAM
}

local VERSION_HEADER = "3.4" .. string.rep("\0", 12)

--- Random bytes for the session nonce; replaceable in tests.
Tuya34.random_bytes = function(n)
  local t = {}
  for i = 1, n do
    t[i] = string.char(math.random(0, 255))
  end
  return table.concat(t)
end

-- SHA-256 / HMAC on native integers (lockbox's is ~50x slower) --------------

local K256 = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function rotr(x, n)
  return ((x >> n) | (x << (32 - n))) & 0xFFFFFFFF
end

local function sha256(msg)
  local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
  local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
  local len = #msg
  msg = msg .. "\128" .. string.rep("\0", (55 - len) % 64) .. string.pack(">I8", len * 8)
  local w = {}
  for chunk = 1, #msg, 64 do
    for i = 1, 16 do
      w[i] = string.unpack(">I4", msg, chunk + (i - 1) * 4)
    end
    for i = 17, 64 do
      local a, b = w[i - 15], w[i - 2]
      local s0 = rotr(a, 7) ~ rotr(a, 18) ~ (a >> 3)
      local s1 = rotr(b, 17) ~ rotr(b, 19) ~ (b >> 10)
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF
    end
    local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
    for i = 1, 64 do
      local S1 = rotr(e, 6) ~ rotr(e, 11) ~ rotr(e, 25)
      local ch = (e & f) ~ (~e & g)
      local t1 = (h + S1 + ch + K256[i] + w[i]) & 0xFFFFFFFF
      local S0 = rotr(a, 2) ~ rotr(a, 13) ~ rotr(a, 22)
      local maj = (a & b) ~ (a & c) ~ (b & c)
      local t2 = (S0 + maj) & 0xFFFFFFFF
      h, g, f, e, d, c, b, a = g, f, e, (d + t1) & 0xFFFFFFFF, c, b, a, (t1 + t2) & 0xFFFFFFFF
    end
    h0, h1, h2, h3 = (h0 + a) & 0xFFFFFFFF, (h1 + b) & 0xFFFFFFFF, (h2 + c) & 0xFFFFFFFF, (h3 + d) & 0xFFFFFFFF
    h4, h5, h6, h7 = (h4 + e) & 0xFFFFFFFF, (h5 + f) & 0xFFFFFFFF, (h6 + g) & 0xFFFFFFFF, (h7 + h) & 0xFFFFFFFF
  end
  return string.pack(">I4I4I4I4I4I4I4I4", h0, h1, h2, h3, h4, h5, h6, h7)
end
Tuya34.sha256 = sha256

local function hmac_sha256(key, msg)
  if #key > 64 then
    key = sha256(key)
  end
  key = key .. string.rep("\0", 64 - #key)
  local ipad, opad = {}, {}
  for i = 1, 64 do
    local b = string.byte(key, i)
    ipad[i] = string.char(b ~ 0x36)
    opad[i] = string.char(b ~ 0x5C)
  end
  return sha256(table.concat(opad) .. sha256(table.concat(ipad) .. msg))
end
Tuya34.hmac_sha256 = hmac_sha256

-- AES-128-ECB ---------------------------------------------------------------

-- lockbox's PKCS7 is wrong for this use (see tuya_protocol.lua in the
-- fireplace driver); padding is added and removed by hand.
local function no_padding()
  return function() return nil end
end

local function ecb(key, data, decrypt)
  local mode = decrypt and ECBMode.Decipher() or ECBMode.Cipher()
  local c = mode.setKey(Array.fromString(key)).setBlockCipher(AES128).setPadding(no_padding).init()
  c.update(Stream.fromString(data))
  c.finish()
  return Array.toString(c.asBytes())
end

--- Encrypts `data`; `pad` false means `data` is already whole blocks.
local function aes_encrypt(key, data, pad)
  if pad ~= false then
    local n = 16 - (#data % 16)
    data = data .. string.rep(string.char(n), n)
  end
  return ecb(key, data, false)
end

local function pkcs7_unpad(data)
  local n = #data
  if n == 0 then return data end
  local pad = string.byte(data, n)
  if pad < 1 or pad > 16 or pad > n then
    return data
  end
  for i = n - pad + 1, n do
    if string.byte(data, i) ~= pad then
      return data
    end
  end
  return data:sub(1, n - pad)
end

local function aes_decrypt(key, data)
  return pkcs7_unpad(ecb(key, data, true))
end

-- Frames --------------------------------------------------------------------

--- Builds one frame. `plaintext` is raw bytes (JSON or nonce/HMAC bytes);
--- the version header is added here for commands that take one.
function Tuya34.encode(command, sequence, plaintext, key)
  if not NO_HEADER[command] then
    plaintext = VERSION_HEADER .. plaintext
  end
  local payload = aes_encrypt(key, plaintext)
  local head = string.pack(">I4I4I4I4", PREFIX, sequence, command, #payload + HMAC_LEN + 4)
  local body = head .. payload
  return body .. hmac_sha256(key, body) .. string.pack(">I4", SUFFIX)
end

--- Total frame size from the 16-byte header, or nil if too short / not 55AA.
function Tuya34.expected_length(data)
  if #data < 16 or string.unpack(">I4", data, 1) ~= PREFIX then
    return nil
  end
  return 16 + string.unpack(">I4", data, 13)
end

--- Verifies and decrypts one complete frame.
--- Returns command, plaintext, retcode (or nil) or nil, error. The version
--- header, if any, is stripped from the plaintext.
function Tuya34.decode(frame, key)
  if #frame < 16 + HMAC_LEN + 4 then
    return nil, "3.4 frame too short (" .. #frame .. " bytes)"
  end
  local prefix, _, command, length = string.unpack(">I4I4I4I4", frame)
  if prefix ~= PREFIX then
    return nil, string.format("bad prefix 0x%08X", prefix)
  end
  local total = 16 + length
  if #frame < total or length < HMAC_LEN + 4 then
    return nil, "3.4 frame truncated"
  end
  local signed_end = total - HMAC_LEN - 4
  local mac = frame:sub(signed_end + 1, signed_end + HMAC_LEN)
  if mac ~= hmac_sha256(key, frame:sub(1, signed_end)) then
    return nil, "HMAC check failed (wrong local key, or session lost)"
  end
  local payload = frame:sub(17, signed_end)
  local retcode
  if #payload % 16 == 4 then
    retcode = string.unpack(">I4", payload)
    payload = payload:sub(5)
  end
  if #payload == 0 then
    return command, "", retcode
  end
  if #payload % 16 ~= 0 then
    return nil, "malformed 3.4 payload (" .. #payload .. " bytes)"
  end
  local plaintext = aes_decrypt(key, payload)
  if plaintext:sub(1, 3) == "3.4" and #plaintext >= 15 then
    plaintext = plaintext:sub(16)
  end
  return command, plaintext, retcode
end

--- Parses a decoded plaintext. Returns a table, or the raw string if it is
--- not one JSON object. 3.4 nests DPs as {"data":{"dps":..}}: lifted to .dps.
function Tuya34.parse(plaintext)
  if plaintext == "" then
    return {}
  end
  local ok, parsed = pcall(json.decode, plaintext)
  if not ok or type(parsed) ~= "table" then
    return plaintext
  end
  if parsed.dps == nil and type(parsed.data) == "table" and type(parsed.data.dps) == "table" then
    parsed.dps = parsed.data.dps
  end
  return parsed
end

-- Session -------------------------------------------------------------------

local function xor16(a, b)
  local a1, a2 = string.unpack(">i8i8", a)
  local b1, b2 = string.unpack(">i8i8", b)
  return string.pack(">i8i8", a1 ~ b1, a2 ~ b2)
end

--- Runs the session-key handshake on an open connection.
--- `send(bytes)` -> ok, err; `read_frame()` -> frame or nil, err;
--- `next_sequence()` -> integer. Returns the session key or nil, error.
function Tuya34.negotiate(send, read_frame, local_key, next_sequence)
  local local_nonce = Tuya34.random_bytes(16)
  local ok, err = send(Tuya34.encode(C.SESS_KEY_NEG_START, next_sequence(), local_nonce, local_key))
  if not ok then
    return nil, "handshake send failed: " .. tostring(err)
  end

  local command, plaintext
  for _ = 1, 3 do -- skip a stray push that may arrive first
    local frame, read_err = read_frame()
    if not frame then
      return nil, "handshake receive failed: " .. tostring(read_err)
    end
    command, plaintext = Tuya34.decode(frame, local_key)
    if not command then
      return nil, "handshake: " .. tostring(plaintext)
    end
    if command == C.SESS_KEY_NEG_RESP then
      break
    end
  end
  if command ~= C.SESS_KEY_NEG_RESP then
    return nil, string.format("handshake: unexpected command 0x%02x", command)
  end
  if #plaintext < 48 then
    return nil, "handshake: short response (" .. #plaintext .. " bytes)"
  end
  local remote_nonce = plaintext:sub(1, 16)
  if plaintext:sub(17, 48) ~= hmac_sha256(local_key, local_nonce) then
    return nil, "handshake: device HMAC did not verify (wrong local key?)"
  end

  ok, err = send(Tuya34.encode(C.SESS_KEY_NEG_FINISH, next_sequence(),
    hmac_sha256(local_key, remote_nonce), local_key))
  if not ok then
    return nil, "handshake finish failed: " .. tostring(err)
  end
  return aes_encrypt(local_key, xor16(local_nonce, remote_nonce), false)
end

--- Plaintext for a status query (command DP_QUERY_NEW).
function Tuya34.query_plaintext()
  return "{}"
end

--- Plaintext for a DP write (command CONTROL_NEW).
function Tuya34.control_plaintext(dps, t)
  return json.encode({ protocol = 5, t = t or os.time(), data = { dps = dps } })
end

return Tuya34
