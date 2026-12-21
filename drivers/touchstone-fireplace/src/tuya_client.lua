--- One request per TCP connection to a Tuya device on port 6668, protocol 3.3.
---
--- Adapted from the Skyfan driver (github.com/ST-SmartHome/smartthings-drivers,
--- skyfan-driver/src/tuya_client.lua), MIT License, Copyright (c) 2026
--- ST-SmartHome. Reduced to protocol 3.3; device22 and 3.5 support removed.
---
--- Never log the local key.

local socket = require "cosock.socket"
local log = require "log"
local Tuya = require "tuya_protocol"

local TUYA_PORT = 6668

local TuyaClient = {}
local sequence = 0

local function next_sequence()
  sequence = (sequence + 1) % 0xFFFFFFFF
  return sequence
end

--- Reads exactly one full frame off `sock`.
local function read_frame(sock)
  local header, err = sock:receive(16)
  if not header then
    return nil, "header receive failed: " .. tostring(err)
  end
  local total = Tuya.expected_length(header)
  if not total then
    return nil, "could not read frame length"
  end
  local rest = ""
  if total > 16 then
    rest, err = sock:receive(total - 16)
    if not rest then
      return nil, "body receive failed: " .. tostring(err)
    end
  end
  return header .. rest
end

--- Sends one command and returns the decoded reply {command, payload}.
function TuyaClient.send(ip, local_key, command, payload_table, timeout_sec)
  local sock, err = socket.tcp()
  if not sock then
    return nil, "socket create failed: " .. tostring(err)
  end
  sock:settimeout(timeout_sec or 5)

  local ok, connect_err = sock:connect(ip, TUYA_PORT)
  if not ok then
    sock:close()
    return nil, "connect failed: " .. tostring(connect_err)
  end

  local sent, send_err = sock:send(Tuya.encode(command, payload_table, local_key, next_sequence()))
  if not sent then
    sock:close()
    return nil, "send failed: " .. tostring(send_err)
  end

  -- A status reply can be preceded by an unsolicited push (0x08) from
  -- someone using the remote: skip up to a few of those.
  local frame, read_err
  for _ = 1, 4 do
    frame, read_err = read_frame(sock)
    if not frame or command ~= Tuya.COMMAND.DP_QUERY then
      break
    end
    local reply_command = #frame >= 12 and string.unpack(">I4", frame, 9) or nil
    if reply_command == command then
      break
    end
    log.debug(string.format("skipping a 0x%02x frame while waiting for status", reply_command or 0))
    frame, read_err = nil, "no status reply (only other frames)"
  end
  sock:close()
  if not frame then
    return nil, read_err
  end
  return Tuya.decode(frame, local_key)
end

--- Reads all DPs. Returns a table like {["1"] = true, ["101"] = "6"} or nil, error.
function TuyaClient.query_status(ip, local_key, device_id, timeout_sec)
  local payload = {gwId = device_id, devId = device_id, uid = device_id, t = tostring(os.time())}
  local reply, err = TuyaClient.send(ip, local_key, Tuya.COMMAND.DP_QUERY, payload, timeout_sec)
  if not reply then
    return nil, err
  end
  if type(reply.payload) == "string" then
    local text = reply.payload
    if text:find("[\0-\8\14-\31\127-\255]") then
      return nil, "reply could not be decrypted (wrong local key?)"
    end
    local lower = text:lower()
    if lower:find("invalid", 1, true) or lower:find("unvalid", 1, true) then
      return nil, "device rejected the request (wrong device ID?)"
    end
    return nil, "reply was not a status"
  end
  if type(reply.payload) ~= "table" or type(reply.payload.dps) ~= "table" then
    return nil, "reply had no status data"
  end
  return reply.payload.dps
end

--- Writes DPs, e.g. {["1"] = true}. Uses CONTROL (0x07), which Tuya 3.3
--- modules answer; some ignore CONTROL_NEW.
function TuyaClient.set_dps(ip, local_key, device_id, dps, timeout_sec)
  local payload = {devId = device_id, uid = device_id, t = tostring(os.time()), dps = dps}
  local reply, err = TuyaClient.send(ip, local_key, Tuya.COMMAND.CONTROL, payload, timeout_sec)
  if not reply then
    return nil, err
  end
  return true
end

return TuyaClient
