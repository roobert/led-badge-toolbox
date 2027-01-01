# Badge Core

## iOS

The Live and Studio Xcode projects share the SwiftUI LED grid, badge discovery and CoreBluetooth connection logic in `ios/`. Each project builds the portable source in `src/` directly. Keep the three repositories side by side. Run `sh tools/ios.sh` with XcodeGen installed to regenerate both projects and the opaque iOS app icons. Existing projects can be opened in Xcode without regenerating them.

## macOS

Shared native macOS code for Studio, Live, Manager and Simulator, originally extracted from badge-studio 8539923. BadgeWindow sets up the common window and menus. BadgeFrames converts and validates artwork, while BadgeImages samples images and GIFs for Studio and Simulator. Includes the original Badge Lab C font and drawing functions, LED display, CoreBluetooth discovery and model helpers, stock HID and legacy BLE encoders and a streaming queue. Run `make test`.

Frame data is 44 little-endian 16-bit columns. The low 11 bits represent LEDs from top to bottom. Streaming uses one 89-byte write per frame. The queue retains only the newest waiting frame and waits for both CoreBluetooth write completion and firmware status before continuing.

Apps carry a pinned source snapshot for offline builds. Run `make sync-core` in the consumer to update from this repo, review the diff, test, then commit the snapshot and revision together. Studio and Live supply the rotation variable used by draw.c. Simulator and Manager only copy the modules they use.

## Application icons

Run `make icons` on macOS to regenerate Icon.icns in the five sibling app repositories, including the standalone Badge Link Test. The LED patterns and color pairs live in tools/icons.m. Each app includes its own icon resource and builds independently.
