-- Round-trip check of drivers/touchstone-fireplace/src/tuya_protocol.lua against tinytuya.
-- Usage: lua tests/protocol_crosscheck.lua encode            -> hex frame on stdout
--        lua tests/protocol_crosscheck.lua decode <hexframe> -> JSON payload on stdout
-- Uses a fixed TEST key, never a real one.
local KEY = "0123456789abcdef"
local Tuya = require "tuya_protocol"
local json = require "dkjson"
local mode = arg[1]
if mode == "encode" then
  local frame = Tuya.encode(Tuya.COMMAND.CONTROL, { devId = "testdevice0000000000aa", uid = "testdevice0000000000aa", t = "1700000000", dps = { ["1"] = true, ["101"] = "7" } }, KEY, 42)
  io.write((frame:gsub(".", function(c) return string.format("%02x", c:byte()) end)))
elseif mode == "decode" then
  local frame = (arg[2]:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end))
  local r, err = Tuya.decode(frame, KEY)
  if not r then io.stderr:write(err .. "\n"); os.exit(1) end
  io.write(string.format("%d %s", r.command, type(r.payload) == "table" and json.encode(r.payload) or tostring(r.payload)))
end
