# Badge Simulator

A standalone macOS client for the B1144C firmware test harness. It runs the actual firmware source against simulated hardware in a child process. It never writes to a physical badge.

## Build and run

Use macOS developer tools, Zig 0.16.0, Python 3 for tests and a local checkout of the firmware fork at the commit in **firmware.rev**. The default checkout is the sibling directory **badgemagic-firmware**. Override it with `FIRMWARE_DIR=/path/to/checkout`.

```sh
make test
make gui
```

For development against a newer firmware branch, use `make gui DEV=1`. Rebuild after firmware edits. The executable is bundled inside **build/Badge Simulator.app** so you can move it away from both checkouts. The host harness, embedded sources, firmware tests and firmware toolchain remain in the firmware repository.

## Use

Choose **Load artwork** to import a .badge export from Badge Studio, an image or a GIF. A .badge file retains the converted columns and message order. The format uses JSON with format badge44-v1, slots 1 or 3, and columns encoded as three lowercase hex digits per LED column. The firmware accepts a still or even loops totalling up to 28 frames. Use **Load text** to test a firmware text effect. Animated artwork and moving text use the highest firmware speed setting (7).

Simulated uploads use an unpaired link. If access is **PAIRED ONLY**, open **BLUETOOTH**, hold **SECURITY**, then hold again to confirm **ALLOW ALL?**. The simulator tests enrollment state and expiry. Actual Bluetooth pairing needs a physical badge.

Use ↑ and ↓ for KEY1 and KEY2. Hold KEY2 for the menu, tap to navigate and hold to select. Restart preserves simulated settings and messages. **Clear simulation** resets simulated flash. Quitting discards this session. The ROM bootloader pixel is a placeholder.

Extracted from Badge Studio d565edd. The image loader is adapted from its Media.m. The MOIN test GIF is from roobert/badge-lab e79f76e.

## Shared code

The core directory contains a pinned subset of Badge Core for offline builds. Run `make sync-core` to refresh it from the sibling badge-core repository, then test and commit core and core.rev together.
