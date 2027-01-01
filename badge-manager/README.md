# Badge Manager

Manage public Bluetooth names and install USB firmware on single-boot, two-button B1144C badges from macOS. For changing animations, use Badge Studio.

With macOS developer tools installed, run `make test` and `make run`. The app is **build/Badge Manager.app**. Tests use a simulated programmer and Bluetooth peripheral. Neither the editor nor the firmware checkout is required.

## Rename over Bluetooth

1. Disconnect from Studio and Live, then select **Badge settings** and **Scan for badges**.
2. Select the badge by its current name and short ID. Click **Connect**. Manager checks the model and the F055 configuration service.
3. Enter a public name of up to 20 UTF-8 bytes, subject to the connection limit. Choose **Review name change** and verify the target before saving. This writes the current configuration, including other active settings, to badge flash.
4. Choose **Save and restart**. After the badge acknowledges the save, Manager sends one restart command and scans automatically for 15 seconds. Manager verifies the name when the same badge advertises it. A cached name alone does not count. The Bluetooth address stays unchanged. If verification times out, turn the badge off and on and scan again before retrying.

## Security

Bluetooth requires the native pairing firmware. **OPEN TO ALL** lets anyone nearby control the badge. **PAIRED ONLY** limits control to paired devices. Disconnect first, open **BLUETOOTH** and hold **SECURITY** if it shows **OPEN TO ALL**. Then hold **PAIR NEW**. Connect within 60 seconds and enter the six digits in the macOS pairing dialog. The Mac handles the bond across apps. Manager displays the current mode. Only the badge can change it.

To start over, choose **BLUETOOTH → FORGET ALL** on the badge, forget the badge in macOS Bluetooth settings if listed and pair again. Forgetting keeps access limited to paired devices.

## USB firmware

For an SC1 template, check that the build reads **B1144C · Secure Connections**. The displayed SHA-256 covers the unmodified template. After confirmation Manager supplies 32 random bytes from macOS in a private temporary copy. The programmer verifies that copy, and Manager removes it after the attempt. The original stays unchanged. Each installation gets a fresh seed. Do not copy a personalized image to another badge or use an older updater for this build.

Badge Manager opens on **Firmware update**. Choose a file, detect the badge, then review the update. The sidebar shows the selected build, SHA-256 checksum, chip details and current status. Changing the file requires a fresh detection.

1. Install wchisp separately in ~/.cargo/bin, /opt/homebrew/bin or /usr/local/bin. The app expects the wchisp 0.3.0 output format.
2. Finish all transfers, disconnect from Badge Studio and connect only the target badge via a USB data cable.
3. Choose a trusted .bin manually. Known images include fabi5 and 9345582. Local `make b1144c` builds require the matching adjacent .bin.b1144c checksum receipt. A receipt detects corruption but cannot establish authorship.
4. Choose **Detect badge**, hold KEY2 about three seconds and release at one pixel. Detection is read-only. Check the UID, CH582, bootloader 02.40 and board wiring.
5. Click **Flash…** to review the image and device. Confirm with **Flash Firmware** to start writing. The update resets chip configuration and replaces code flash. Recovery is not guaranteed. If ISP times out, re-enter within the 30-second scan. Stay connected through verification.

The **Show Log** switch beside **Flash…** starts off. Turn it on at any point before flashing, including after detection. The window waits until you confirm **Flash Firmware**. You can also show or hide the log during an update or afterwards. Badge Manager remembers the setting across launches. Closing the log turns the switch off and leaves any update running.

The log shows the programmer’s output as it arrives, including `Verify OK` and the reset result when reported. The transcript stays in memory until the next detection or until you quit. **Copy Log** copies the full transcript, including the chip UID. Remove identifiers before sharing it publicly.

Extracted from Badge Studio d565edd. No firmware or programmer binaries are bundled.

## Development checks

Run `make check` to build the app, run the simulated USB and Bluetooth tests, check Objective-C formatting, run Clang static analysis and verify the app signature. It requires the macOS developer tools with clang-format.

- `Devices.m` manages discovery, selection and verification. `NameSession.m` owns one connection and handles the rename, save and restart commands. The restart can interrupt its own reply, so verification uses the advertised name and peripheral identifier.
- `USB.m` presents the review and progress screens. `Programmer.m` runs wchisp on a worker queue and checks the chip ID before and after the configuration reset. `Firmware.m` validates images and parses programmer output.

## Shared code

The core directory contains a pinned subset of Badge Core for offline builds. Run `make sync-core` to refresh it from the sibling badge-core repository, then test and commit core and core.rev together.
