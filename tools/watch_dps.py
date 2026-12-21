"""Read-only watcher: prints every data-point change a Tuya device reports.

Usage: .venv/bin/python -I tools/watch_dps.py <device-id-prefix> <ip> [version]

Reads the local key from devices.json (git-ignored) and never prints it.
It only sends status/heartbeat requests; it never sets a data point.
"""
import json
import sys
import time

import tinytuya

prefix, ip = sys.argv[1], sys.argv[2]
version = float(sys.argv[3]) if len(sys.argv) > 3 else 3.3

dev_info = next(d for d in json.load(open("devices.json")) if d["id"].startswith(prefix))
dev = tinytuya.Device(dev_info["id"], ip, dev_info["key"], version=version, persist=True)
dev.set_socketTimeout(2)


def log(msg):
    print(time.strftime("%H:%M:%S"), msg, flush=True)


state = {}


def apply(dps, source):
    for dp, val in sorted(dps.items(), key=lambda kv: int(kv[0])):
        if dp not in state:
            log(f"[{source}] DP {dp} = {val!r} (first seen)")
        elif state[dp] != val:
            log(f"[{source}] DP {dp}: {state[dp]!r} -> {val!r}")
        state[dp] = val


def poll():
    r = dev.status()
    if r and "dps" in r:
        apply(r["dps"], "poll")
    elif r and "Error" in r:
        log(f"error: {r.get('Error')}")


log(f"watching {dev_info.get('name')!r} at {ip} (v{version}); read-only")
poll()
last_poll = last_beat = time.time()
while True:
    try:
        r = dev.receive()
        if r and "dps" in r:
            apply(r["dps"], "push")
        now = time.time()
        if now - last_beat > 8:
            dev.heartbeat(nowait=True)
            last_beat = now
        if now - last_poll > 15:
            poll()
            last_poll = now
    except KeyboardInterrupt:
        break
    except Exception as e:  # keep watching through network hiccups
        log(f"error: {type(e).__name__}: {e}")
        time.sleep(2)
