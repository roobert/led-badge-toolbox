# LED Badge Toolbox

Create animations and stream live data to 44 × 11 LED badges from macOS, iPhone or iPad. The Mac tools also let you manage firmware and test Bluetooth connections.

<p align="center">
  <a href="docs/screenshots/badge-studio-macos.png"><img src="docs/screenshots/badge-studio-macos.png" width="32%" alt="Badge Studio on macOS editing the 40C3 Dissolve animation"></a>
  &nbsp;
  <a href="docs/screenshots/badge-live-macos.png"><img src="docs/screenshots/badge-live-macos.png" width="32%" alt="Badge Live on macOS previewing a two-line clock and date"></a>
  &nbsp;
  <a href="docs/screenshots/badge-manager-macos.png"><img src="docs/screenshots/badge-manager-macos.png" width="32%" alt="Badge Manager on macOS showing the steps to select firmware, detect the badge and flash it"></a>
</p>

<p align="center">
  <a href="docs/screenshots/badge-studio-ios.png"><img src="docs/screenshots/badge-studio-ios.png" width="25%" alt="Badge Studio on iPhone playing the default 40C3 Dissolve animation"></a>
  &nbsp;&nbsp;
  <a href="docs/screenshots/badge-live-ios.png"><img src="docs/screenshots/badge-live-ios.png" width="25%" alt="Badge Live on iPhone showing the default two-line clock preview and badge scan controls"></a>
</p>

| App | What you can do | Platforms |
| --- | --- | --- |
| [Badge Studio](badge-studio/) | Design animations and upload them to a badge | macOS, iOS, iPadOS |
| [Badge Live](badge-live/) | Stream text, a clock or live data | macOS, iOS, iPadOS |
| [Badge Manager](badge-manager/) | Rename a badge or install firmware over USB | macOS |
| [Badge Simulator](badge-simulator/) | Preview artwork with simulated hardware | macOS |
| [Badge Link Test](badge-link-test/) | Test Bluetooth stability and inspect events | macOS |

## Get started

Run the commands below from the repository root.

### macOS

Install the Xcode Command Line Tools to build and run the Mac apps.

**Badge Studio** supports stock USB uploads.

```sh
make -C badge-studio test
make -C badge-studio run
```

**Badge Live** requires [streaming firmware](https://github.com/roobert/badgemagic-firmware/tree/b1144c) to stream to a badge. Check the [Manager guide](badge-manager/) for badge compatibility before installing firmware.

```sh
make -C badge-live test
make -C badge-live run
```

**Badge Manager** lets you rename a badge over Bluetooth or install firmware over USB.

```sh
make -C badge-manager test
make -C badge-manager run
```

### iPhone and iPad

Install Xcode with an iOS 17 or later simulator runtime and Python 3. Both apps use [Badge Core](badge-core/) directly. You can preview content in Simulator. Use a physical device to connect to a badge over Bluetooth.

**Run in Simulator**

```sh
make -C badge-studio ios-run
make -C badge-live ios-run
```

Use `ios-build` to compile without launching or `ios-test` to run the tests. By default, the commands prefer a running simulator, then the latest installed iOS runtime. To choose one, run `xcrun simctl list devices available` and append `SIMULATOR=<UDID>` to `ios-run` or `ios-test`.

**Install and launch on a device**

Open [BadgeStudio.xcodeproj](badge-studio/ios/BadgeStudio.xcodeproj) or [BadgeLive.xcodeproj](badge-live/ios/BadgeLive.xcodeproj) in Xcode. Under **Signing & Capabilities**, select your team and enable automatic signing for the app and, for Live, the BadgeLiveStatus extension. If you change Live’s bundle ID, keep the extension ID equal to the new ID followed by `.status`.

Connect and unlock a paired iPhone or iPad with Developer Mode enabled. Run the command for your app.

```sh
make -C badge-studio ios-deploy
make -C badge-live ios-deploy
```

If several devices are available, run `xcrun xctrace list devices` and append `DEVICE=<UDID>` to select one. See the [Studio](badge-studio/ios/) and [Live](badge-live/ios/) guides for Bluetooth setup.

## Build B1144C firmware on macOS

Run the commands below from the **toolbox root**. The [firmware fork](https://github.com/roobert/badgemagic-firmware/tree/b1144c) and compiler live in separate, Git-ignored directories alongside the apps. You only need the cross-compiler to build an image for a physical badge.

### Get the firmware

Clone the fork and fetch the upstream version tag once. The fork omits this tag, so a fresh clone otherwise embeds a fallback version string.

```sh
git clone --branch b1144c https://github.com/roobert/badgemagic-firmware.git badgemagic-firmware
git -C badgemagic-firmware fetch --no-tags https://github.com/fossasia/badgemagic-firmware.git refs/tags/v0.1:refs/tags/v0.1
```

To update an existing checkout, save any local edits first, then run

```sh
git -C badgemagic-firmware switch b1144c
git -C badgemagic-firmware pull --ff-only origin b1144c
```

### Set up the compiler

Install Xcode Command Line Tools, Python 3 and Zig 0.16.0. The Mac build uses **MounRiver 1.92, GCC 8.2.0** for Intel Macs. Apple silicon requires Rosetta.

For a fresh installation, download the [Mac GCC 8 archive](https://github.com/ch32-riscv-ug/MounRiver_Studio_Community_miror/releases/tag/1.92-toolchain) and check it against the SHA-256 of the tested download. The archive extracts directly into the directory the build expects. No local compiler patches are required.

```sh
archive=riscv-none-embed-gcc-8-mac-1.92.zip
curl -fL -o "$archive" "https://github.com/ch32-riscv-ug/MounRiver_Studio_Community_miror/releases/download/1.92-toolchain/$archive" &&
  echo "4e0b837e0db3d6348fc8272ad3a2dacd322065229ab4646f885b83933b31a657  $archive" | shasum -a 256 -c - &&
  unzip -q "$archive"
zig version
./riscv-none-embed-gcc-8-mac-1.92/bin/riscv-none-embed-gcc --version
```

### Compile and check the image

```sh
make -C badgemagic-firmware -j6 b1144c \
  PREFIX=../riscv-none-embed-gcc-8-mac-1.92/bin/riscv-none-embed-
```

The trailing hyphen in `PREFIX` matters. Make runs inside `badgemagic-firmware/` and appends tool names such as `gcc` and `objcopy`. The default build omits the splash animation, clock and games. Append `SPLASH=1`, `CLOCK=1` or `GAMES=1` to enable individual [build options](https://github.com/roobert/badgemagic-firmware/blob/b1144c/B1144C.md#build-options).

The first build downloads the pinned WCH BLE header and library and checks their SHA-256 hashes. For offline rebuilds, keep both `CH58xBLE_LIB.h` and `LIBCH58xBLE.a` in `badgemagic-firmware/build/wch-2.13/`, or set `WCH_BLE_DIR` to the absolute path of a directory containing both files.

To compare the image with its checksum receipt, run

```sh
(
  cd badgemagic-firmware/build/b1144c || exit 1
  awk '{print $NF "  badgemagic-ch582.bin"}' badgemagic-ch582.bin.b1144c | shasum -a 256 -c -
)
```

**Before flashing**, check the [board requirements](https://github.com/roobert/badgemagic-firmware/blob/b1144c/B1144C.md#is-this-your-badge). Overwriting the factory firmware is irreversible. In [Badge Manager](badge-manager/), choose `badgemagic-firmware/build/b1144c/badgemagic-ch582.bin` and leave the matching `.bin.b1144c` receipt beside it.

## Simulator

Follow the [simulator guide](badge-simulator/) for dependencies. After cloning the firmware above, create a separate working directory at the [pinned revision](badge-simulator/firmware.rev). This leaves the main firmware checkout on `b1144c`.

```sh
git -C badgemagic-firmware worktree add --detach build/simulator-source "$(cat badge-simulator/firmware.rev)"
make -C badge-simulator test FIRMWARE_DIR=../badgemagic-firmware/build/simulator-source
```

Create the worktree only once. If the pin changes, update it with `git -C badgemagic-firmware/build/simulator-source switch --detach "$(cat badge-simulator/firmware.rev)"` from the toolbox root. Use the same `FIRMWARE_DIR` when running `make -C badge-simulator run`.
