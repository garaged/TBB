#!/usr/bin/env python3
"""Select an available iPhone or iPad on the newest installed iOS runtime."""
import json
import re
import sys

if len(sys.argv) != 3 or sys.argv[2] not in ("iPhone", "iPad"):
    raise SystemExit("Usage: select-ui-simulator.py DEVICES_JSON iPhone|iPad")

with open(sys.argv[1], encoding="utf-8") as source:
    devices = json.load(source)["devices"]

candidates = []
for runtime, entries in devices.items():
    match = re.search(r"\.iOS-(\d+)(?:-(\d+))?(?:-(\d+))?$", runtime)
    if not match:
        continue
    version = tuple(int(value or 0) for value in match.groups())
    for device in entries:
        if device.get("isAvailable") and device.get("name", "").startswith(sys.argv[2]):
            candidates.append((version, device["name"], device["udid"]))

if not candidates:
    raise SystemExit(f"No available {sys.argv[2]} simulator with an iOS runtime")
print(sorted(candidates, reverse=True)[0][2])
