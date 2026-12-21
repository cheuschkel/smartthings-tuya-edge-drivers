--- One request per TCP connection to a Tuya protocol 3.4 device on port 6668:
--- connect, negotiate a session key, send one command, read its reply, close.
---
--- Structure follows the fireplace driver's tuya_client.lua (adapted from the
--- Skyfan driver, MIT License, Copyright (c) 2026 ST-SmartHome).
---
--- Never log the local key or the session key.

local socket = require "cosock.socket"
local log = require "log"
local T = require "tuya34"

local TUYA_PORT = 6668

local TuyaClient = {}
local sequence = 0

local function next_sequence()
  sequence = (sequence + 1) % 0xFFFFFFFF
  return sequence
end

local function read_frame(sock)
  local header, err = sock:receive(16)
  if not header then
    return nil, "header receive failed: " .. tostring(err)
  end
  local total = T.expected_length(header)
  if not total then
    return nil, "not a Tuya 3.4 frame (is the protocol version right?)"
  end
  if total > 16 + 4096 then
    return nil, "frame too large (" .. total .. " bytes)"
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

--- Sends one command; returns the parsed reply payload (table or string).
--- Frames of other commands (e.g. pushes from someone using the remote) that
--- arrive before the reply are skipped.
function TuyaClient.send(ip, local_key, command, plaintext, timeout_sec)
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

  local function send_bytes(bytes) return sock:send(bytes) end
  local session, neg_err = T.negotiate(send_bytes, function() return read_frame(sock) end, local_key, next_sequence)
  if not session then
    sock:close()
    return nil, neg_err
  end

  local sent, send_err = sock:send(T.encode(command, next_sequence(), plaintext, session))
  if not sent then
    sock:close()
    return nil, "send failed: " .. tostring(send_err)
  end

  local result, result_err = nil, "no reply"
  for _ = 1, 4 do
    local frame, read_err = read_frame(sock)
    if not frame then
      result_err = read_err
      break
    end
    local reply_command, reply = T.decode(frame, session)
    if not reply_command then
      result_err = reply
      break
    end
    if reply_command == command then
      result, result_err = T.parse(reply), nil
      break
    end
    log.debug(string.format("skipping a 0x%02x frame while waiting for 0x%02x", reply_command, command))
  end
  sock:close()
  if result == nil then
    return nil, result_err
  end
  return result
end

--- Reads all DPs. Returns a table like {["1"] = true, ["3"] = 2} or nil, error.
function TuyaClient.query_status(ip, local_key, timeout_sec)
  local reply, err = TuyaClient.send(ip, local_key, T.COMMAND.DP_QUERY_NEW, T.query_plaintext(), timeout_sec)
  if not reply then
    return nil, err
  end
  if type(reply) ~= "table" or type(reply.dps) ~= "table" then
    return nil, "reply had no status data"
  end
  return reply.dps
end

--- Writes DPs, e.g. {["1"] = true}.
function TuyaClient.set_dps(ip, local_key, dps, timeout_sec)
  local reply, err = TuyaClient.send(ip, local_key, T.COMMAND.CONTROL_NEW, T.control_plaintext(dps), timeout_sec)
  if reply == nil then
    return nil, err
  end
  return true
end

return TuyaClient
