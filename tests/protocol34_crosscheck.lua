-- Client side of tests/protocol34_crosscheck.py: runs drivers/omnibreeze-fan/
-- src/tuya34.lua against a simulated device over stdin/stdout (hex frames,
-- one per line). Uses a fixed TEST key, never a real one.
local KEY = "0123456789abcdef"
local T = require "tuya34"
local json = require "dkjson"

local function hex(s) return (s:gsub(".", function(c) return string.format("%02x", c:byte()) end)) end
local function unhex(h) return (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end
local function out(line) io.write(line, "\n"); io.flush() end
local function send(bytes) out("FRAME " .. hex(bytes)); return true end
local function read_frame()
  local line = io.read("l")
  if not line then return nil, "eof" end
  return unhex(line)
end
local seq = 0
local function next_seq() seq = seq + 1; return seq end

local session, err = T.negotiate(send, read_frame, KEY, next_seq)
if not session then out("ERR " .. err); os.exit(1) end
out("SESSION " .. hex(session))

-- status query
send(T.encode(T.COMMAND.DP_QUERY_NEW, next_seq(), T.query_plaintext(), session))
local cmd, plain, rc = T.decode(read_frame(), session)
out(string.format("STATUS %d %s %s", cmd, tostring(rc), json.encode(T.parse(plain).dps)))

-- write
send(T.encode(T.COMMAND.CONTROL_NEW, next_seq(), T.control_plaintext({ ["1"] = true, ["3"] = 4 }, 1700000000), session))
cmd, plain, rc = T.decode(read_frame(), session)
out(string.format("ACK %d %s %d", cmd, tostring(rc), #plain))

-- unsolicited push (version header inside the encryption)
cmd, plain, rc = T.decode(read_frame(), session)
out(string.format("PUSH %d %s %s", cmd, tostring(rc), json.encode(T.parse(plain).dps)))

-- a frame signed with the local key must fail under the session key
local bad, berr = T.decode(read_frame(), session)
out("WRONGKEY " .. tostring(bad) .. " " .. tostring(berr))

-- known-answer SHA-256 / HMAC
out("SHA " .. hex(T.sha256("abc")) .. " " .. hex(T.hmac_sha256("key", "The quick brown fox jumps over the lazy dog")))
