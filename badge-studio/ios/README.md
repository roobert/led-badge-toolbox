# Badge Studio for iOS

The iPhone and iPad app targets iOS 17 and later. Keep `badge-core` beside `badge-studio`. The iOS app builds against the shared source directly. The Mac app keeps its existing pinned core and Makefile.

Open `BadgeStudio.xcodeproj` and select the BadgeStudio scheme. Choose a simulator to try the gallery, drawing and file import. To use a physical device, choose a development team under Signing & Capabilities and a unique bundle identifier if required. Run on the device, allow Bluetooth, and scan. Use Pair New on a secured badge and enter its passkey only in the system prompt.

Studio opens with **Dissolve** playing **40C3**. The preview and exported GIFs run at 8 fps, the highest stored animation speed on the B1144C firmware.

Use **Edit all frames** to draw over a scene. Drawing starts in the opposite state of the pixel you touch. Enlarge the editor for an 11-column section. Undo also restores the previous animation after importing or choosing a scene.

In **Send to badge**, tap **Check battery** to connect briefly, read the battery level and disconnect without uploading anything. Scanning alone cannot read the battery on the current firmware. The list shows recent readings as **Last** for up to 15 minutes within the app. Tap the reading to refresh it. Connected badges refresh every minute while this screen is visible and uploads are idle. A dash means no valid reading is available.

Use Export to save before closing the app. A .badge file contains the same one or three slots sent over Bluetooth. The badge format keeps a still image as one frame and resamples loops to an even count of up to 28 frames in total. GIF export keeps every frame of the selected loop. The Send screen takes a snapshot before connecting. Confirm the badge name before overwriting stored artwork.

To regenerate the two projects from their XcodeGen specifications and update their icons, run `sh ../../badge-core/tools/ios.sh` from this folder with XcodeGen installed. Test with Xcode’s Product → Test.
