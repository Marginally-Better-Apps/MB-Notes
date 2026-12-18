#!/usr/bin/env python3
"""Choose one compact phone and one iPad from installed simulator runtimes."""

import json
import sys


def choose(runtimes, family, preferred_names):
    candidates = []
    for runtime in runtimes:
        identifier = runtime["identifier"]
        if ".iOS-" not in identifier or not runtime.get("isAvailable", False):
            continue
        version = tuple(int(part) for part in runtime["version"].split("."))
        if version < (26, 0):
            continue
        for device in runtime.get("supportedDeviceTypes", []):
            name = device["name"]
            device_type = device.get("identifier")
            if device.get("productFamily") == family and device_type:
                rank = preferred_names.index(name) if name in preferred_names else len(preferred_names)
                candidates.append((rank, version, identifier, name, device_type))
    if not candidates:
        raise SystemExit(f"No available {family} simulator. Install an iOS runtime with both phone and iPad devices.")
    # Device size takes priority. Prefer the newest installed runtime for that device.
    candidates.sort(key=lambda candidate: candidate[1], reverse=True)
    candidates.sort(key=lambda candidate: candidate[0])
    _, _, runtime, name, device_type = candidates[0]
    return {"name": name, "runtime": runtime, "type": device_type}


def main():
    runtimes = json.load(sys.stdin)["runtimes"]
    selection = {
        "phone": choose(runtimes, "iPhone", [
            "iPhone SE (3rd generation)", "iPhone 13 mini", "iPhone 12 mini",
            "iPhone 16e", "iPhone 17e",
            "iPhone 16", "iPhone 17", "iPhone 17 Pro", "iPhone 16 Pro", "iPhone Air",
        ]),
        "ipad": choose(runtimes, "iPad", [
            "iPad mini (A17 Pro)", "iPad mini (6th generation)",
            "iPad (A16)", "iPad (10th generation)",
            "iPad Air 11-inch (M3)", "iPad Air 11-inch (M2)",
            "iPad Pro 11-inch (M5)", "iPad Pro 11-inch (M4)",
        ]),
    }
    json.dump(selection, sys.stdout, indent=2)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
