#!/usr/bin/env python3
"""qmp.py SOCK [CMD JSON-ARGS]...  run QMP commands in order; fail on the first error.
The pseudo command WAIT NAME waits for an event (e.g. DEVICE_DELETED)."""
import json, socket, sys
s = socket.socket(socket.AF_UNIX); s.settimeout(15); s.connect(sys.argv[1]); f = s.makefile("rw")
events = []
def read():
    while True:
        m = json.loads(f.readline())
        if "event" in m: events.append(m["event"])
        else: return m
def cmd(name, args):
    f.write(json.dumps({"execute": name, "arguments": args}) + "\n"); f.flush()
    r = read()
    if "error" in r: sys.exit(f"qmp {name}: {r['error']['desc']}")
    return r["return"]
read(); cmd("qmp_capabilities", {})
a = sys.argv[2:]
for name, arg in zip(a[::2], a[1::2]):
    if name == "WAIT":
        while arg not in events:
            m = json.loads(f.readline())
            if "event" in m: events.append(m["event"])
    else:
        r = cmd(name, json.loads(arg))
        if r: print(json.dumps(r))
