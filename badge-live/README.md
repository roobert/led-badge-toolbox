# Badge Live

For iPhone or iPad, see the [iOS project and setup guide](ios/README.md). On iOS 17 and later, Live keeps streams connected when you switch apps or lock the screen. iOS may delay background updates. The sections below cover the Mac app.

Stream live 44 × 11 frames from a Mac to a Badge Magic badge running the streaming firmware. Run `make run` with the macOS command line tools installed. Run `make test` for offline checks. The app builds with a pinned copy of Badge Core. Use `make sync-core` to update it from the sibling badge-core repository.

## Display

Choose a source to preview. Use Discover, choose Follow preview or a specific source on each badge, then click Go live. Allow Bluetooth access when prompted. The app checks the badge model and streaming characteristics. It drops intermediate frames when the badge falls behind. Live starts at the highest selectable rate, 20 fps. The rate control sets an upper limit.

Clock shows hours, minutes and seconds. Two lines adds the date below the clock, the signal strength below Wi-Fi and Bluetooth names, and a heading above each timer. Text wraps automatically across two rows. A short single word stays intact. Use a vertical bar to set the break yourself, e.g. `HELLO|WORLD`. Cycle excludes nearby readings.

## Streaming and recovery

Closing the window keeps streams running. The menu bar shows how many badges are live or reconnecting. Use **Stop** on a badge or **Stop all streams** in the menu bar to restore saved playback.

Once a badge goes live, a lost connection or a six-second frame timeout starts an immediate reconnect. Failed attempts back off to 30 seconds. A pending connection can wait longer while the badge is out of range. Live checks access and the model again before sending the latest frame from the selected source. Other badges continue independently.

Stopping a reconnect or turning off Bluetooth cancels retries. If a disconnected badge stays frozen, reconnect and click **Stop** while connected. Pairing failures and unsupported firmware need manual attention.

Live frames stay in RAM. The firmware supports live frames over Bluetooth LE only. Use Badge Studio for saved animations and USB uploads.

## Protected badges

Bluetooth requires the native pairing firmware. **OPEN TO ALL** lets anyone nearby control the badge. **PAIRED ONLY** limits control to paired devices. Disconnect first, open **BLUETOOTH** and hold **SECURITY** if it shows **OPEN TO ALL**. Then hold **PAIR NEW**. Connect within 60 seconds and enter the six digits in the macOS pairing dialog. The Mac handles the bond across apps.

## Nearby sources

- Coordinates defaults to **Split**, with the Mac’s coordinates above the street address. Apple Maps looks up the street at most once a minute. Anyone looking at the badge can read it. Choose **Coordinates only** to skip street lookup. When a street is unavailable, latitude and longitude appear on separate lines.
- Strongest Wi-Fi shows the strongest named network from scans about 15 seconds apart.
- Strongest Bluetooth defaults to **All devices**. An unnamed winner shows `NO NAME` with signal strength in two-line mode. **Named only** filters out unnamed advertisers. Live remembers this setting across launches. With no advertisers the display shows `NO BLE`.

Allow Location Services for coordinates and Wi-Fi names. Signal strength can vary with walls and transmitter power and does not measure distance. Follow preview streams every selected source immediately, including nearby readings.

## Badge names

Use Badge Manager to change the public Bluetooth name. Manager restarts and verifies the badge automatically. The short ID distinguishes badges with the same name.
