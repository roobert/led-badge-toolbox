# Badge Live for iOS

The iPhone and iPad app targets iOS 17 and later. Keep `badge-core` beside `badge-live`. The iOS app builds against the shared source directly. The Mac app keeps its existing pinned core and Makefile.

Open `BadgeLive.xcodeproj` and select the BadgeLive scheme. Choose a simulator to try the preview, clock and text sources. To use a physical device, choose a development team under Signing & Capabilities and a unique bundle identifier if required. Run on the device, allow Bluetooth, and scan. Use Pair New on a secured badge and enter its passkey only in the system prompt.

Each badge follows the preview unless you pin a source for it. Tap **Go live** while Live is open. Switching apps or locking the screen keeps the stream active. Tap **Stop** on a badge or **Stop all streams** to restore saved playback. Live does not overwrite the stored animation.

**Check battery** briefly connects to the selected badge, reads its battery level and disconnects without starting a stream. Scanning alone cannot read the battery on the current firmware. The list shows recent readings as **Last** for up to 15 minutes within the app. Tap the reading to refresh it. Visible live badges refresh every minute while Live is in the foreground. A dash means no valid reading is available.

## Background streaming

The app keeps the Bluetooth session and active sources running independently of the preview. If Live Activities are enabled, the Lock Screen and Dynamic Island show the number of badges streaming. Tap the activity to return to Live. Dismissing it leaves streams connected.

Live starts at the highest selectable rate, 20 fps. This is an upper limit. iOS controls when background apps run and may slow or suspend updates. Live sends the current frame when a Bluetooth or location event wakes it. Force-quitting the app ends the session.

Once streaming starts, a lost link or a six-second frame timeout puts that badge into **Reconnecting**. Live waits for the same badge to return, checks access and the model again, then sends the latest frame from the selected source. Other badges continue independently. Failed attempts back off to at most 30 seconds between requests. A pending Bluetooth request can wait longer while the badge is out of range.

**Stop** cancels the pending connection. An unreachable badge cannot receive the command to restore saved playback. If it stays frozen, reconnect and tap **Stop** while connected. Turning off Bluetooth on the phone also ends retries. Pairing errors and unsupported firmware require manual attention.

Only badges showing **Coordinates** use background location. iOS can show its location indicator while streaming. Switching sources or disconnecting the last location badge ends background location use. Location access for the preview alone stops when the app is hidden.

**Strongest Bluetooth** depends on nearby advertisements. iOS can restrict scanning while the screen is off. On iOS 26 and later a Live Activity allows broader scanning in the background. If samples expire, Live shows SCANNING until new results arrive.

Clock includes seconds. Live text accepts | for a manual row break. Coordinates use two rows. Strongest Bluetooth uses the device name when available, otherwise a short iOS identifier unless you disable unnamed devices. These nearby sources can display sensitive information to anyone looking at the badge.

## Coordinates and street addresses

Select **Coordinates** as the source. The default **Split** layout scrolls both numbers above the street address. Choose **Coordinates** to show latitude and longitude on separate lines without looking up a street. Choose **Alternate** for six seconds of coordinates followed by at least six seconds of address. Long street names get extra time to scroll. The setting applies to every badge showing this source.

The street modes use Apple’s reverse geocoder and can require a network connection. Coordinates remain on the display if the fix is too imprecise or an address is unavailable. Street lookups are limited to one per minute. The app drops the address when this source stops. Anyone looking at the badge can read it.

## Development

To regenerate the two projects from their XcodeGen specifications and update their icons, run `sh ../../badge-core/tools/ios.sh` from this folder with XcodeGen installed. Test with Xcode’s Product → Test.
