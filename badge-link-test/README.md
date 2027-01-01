# Badge Link Test

A standalone macOS test client for the BM1144-C. It uses CoreBluetooth and keeps its own log so you can reproduce a disconnect without opening Studio or sending artwork.

## First run

With the macOS command line developer tools installed, run `make run`. The app bundle is `build/Badge Link Test.app`. Allow Bluetooth access when prompted.

1. Disconnect the badge from other apps. Keep its current security mode and firmware for the baseline.
2. Click **Scan**, select the badge by name and short peripheral ID, then choose **Read only** and **3 rounds**.
3. Click **Start test**. If pairing is required, enter the badge's passkey in the macOS prompt. The app never asks for it.
4. Let the run finish. Use **Results** to compare trials or **Show file** to open the complete log in Finder.

Each trial uses a new connection. It checks access (F058), model (2A24) and firmware (2A26) before testing. The suite stops if setup fails, the model is unexpected, or firmware or access mode changes. After an in-test failure it records the stage and progress and continues with the next trial.

| Mode | Work per round |
| --- | --- |
| Read only | One idle trial and one repeated-read trial |
| Idle connection | Wait 15 seconds without app requests, then check F058 once |
| Repeated access reads | Read F058 110 times, with one request outstanding |
| Reads and uploads | Both read-only trials followed by the three uploads |
| Uploads at three speeds | Send a moving bar as 110 acknowledged 16-byte writes to FEE1 per trial, waiting 0, 30 or 100 ms after each acknowledgement |
| Fetch badge history | Collect the previous connection once, on TRACE or REF firmware |

**Uploads require confirmation.** A completed upload on full firmware replaces saved artwork and sets the clock. Back up artwork first. MINI, TRACE and REF discard the test animation. If read-only trials already fail, skip uploads.

## Reading the log

The app writes one local file per run under `~/Library/Logs/Badge Link Test/`. It records UTC time, elapsed seconds, discovery, connection callbacks, ATT requests, responses, latencies, errors and trial results. Search, filtering and pausing the view leave logging active. The log includes a short peripheral ID, model and firmware. It omits animation payloads and passkeys.

An **idle** failure occurs during the wait. An **idle check** failure occurs while verifying the link afterwards. Neither requires an upload. macOS reports when it detects the loss. Its timeout alone cannot tell you the badge's termination reason. This log covers events visible to the app. It cannot see controller retransmissions or raw radio packets.

### Optional firmware history

The regular `b1144c` build supports the read, idle and upload trials. **Fetch badge history** requires TRACE or REF firmware from the local `diagnostic/ble-link` branch. Its `BLE-comparison.md` describes the test setup. Leave the main firmware checkout on `b1144c` so Badge Simulator keeps its pinned version.

With these builds the app reads the previous link over F056 before each trial and reconnects once more to collect the last result. The first history can predate the run. Match entries by `badge link` and sequence, keeping in mind that a reboot clears the journal and another connection can replace it. The UTC timestamp shows when the app retrieved each entry. The badge tick advances in 625 µs units. Flags 0x01, 0x02, 0x04 and 0x08 mean encrypted, authenticated, bound and display refresh suspended respectively. Flag 0x10 indicates that the radio has priority over the display and button timers. `live` describes the retrieval connection. `overwritten` counts older events evicted from the badge's 48-entry ring.

## Tests

`make test` exercises log filtering, the test sequence, failure handling, packet generation and history decoder without a radio. For an optional integration test, run `make -C simulator test` in a separate checkout of the firmware's `diagnostic/ble-link` branch. Supply the resulting `simulator/build/sample-trace.bin` to this repository with `FIRMWARE_TRACE=/path/to/sample-trace.bin make test`.
