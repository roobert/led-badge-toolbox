"""Select an iOS destination for the shared Make targets."""
import json
import subprocess
import sys


def simulator(requested):
    runtimes = json.loads(subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "--json"]
    ))["devices"]
    candidates = []
    for runtime, devices in runtimes.items():
        if ".iOS-" not in runtime:
            continue
        version = tuple(map(int, runtime.split(".iOS-")[1].split("-")))
        if version < (17,):
            continue
        for device in devices:
            if requested and device["udid"] != requested:
                continue
            candidates.append((device["state"] == "Booted", version,
                               device["name"].startswith("iPhone"), device["udid"]))
    if not candidates:
        sys.exit("No matching iOS 17+ simulator. Check xcrun simctl list devices available.")
    return max(candidates, key=lambda item: item[:3])[3]


def device(requested):
    devices = json.loads(subprocess.check_output(["xcrun", "xcdevice", "list"]))
    matches = [d for d in devices if d["platform"] == "com.apple.platform.iphoneos"
               and not d["simulator"] and d["available"]
               and (not requested or d["identifier"] == requested)]
    if len(matches) != 1:
        sys.exit("Connect and unlock one paired iPhone or iPad, or set DEVICE=<UDID>. "
                 "See xcrun xctrace list devices.")
    return matches[0]["identifier"]


if __name__ == "__main__":
    mode, identifier = sys.argv[1:]
    print({"simulator": simulator, "device": device}[mode](identifier))
