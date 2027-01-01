# Badge Studio

For iPhone or iPad, see the [iOS project and setup guide](ios/README.md). Studio supports animation editing and Bluetooth uploads from iOS 17 and later. The sections below cover the Mac app.

Design animations for 44 × 11 LED badges and send them over Bluetooth or stock USB. Artwork is session-only. Export before quitting.

## Build

With macOS developer tools installed, run `make test` and `make run`. The app at **build/Badge Studio.app** runs independently. No firmware checkout, simulator or programmer is required.

## Create

Studio opens with **Dissolve** playing **40C3**. The preview and exported GIFs run at 8 fps, the highest stored animation speed on the B1144C firmware.

- Choose an animation, text layout, drawing or imported image. A/B control each scene. Use brackets to browse animations, Space to play, right arrow to step and R to restart.
- **Edit frames** copies the entire loop into Draw and keeps the current frame selected. Click numbered thumbnails or use the left and right arrow keys to navigate. Move left and Move right reorder the selected frame. Drag to paint or start on a lit pixel to erase. Use the slider to select a frame and Command-Z to undo. LED colors only affect the display.
- Import GIF, PNG, JPEG, WebP, BMP or TIFF up to 16 MB. Adjust threshold and invert as needed. The editor samples up to 42 frames at a fixed rate. Export PNG for the displayed frame or GIF for the loop, in physical board order.
- Social Battery stores two optional lines per state. Select the first state to send. All three are included in order. Draw and GIF use the selected state.

## Devices

Both message transports replace saved messages. Preview, scan and detection do not send artwork.

**Custom firmware** — In the Bluetooth badges sidebar, click **Discover**, connect a badge and choose **Send to badge** directly from the editor. The sidebar shows the converted frame count. A still stays a still and loops use an even count up to 28 frames.

Bluetooth requires the native pairing firmware. **OPEN TO ALL** lets anyone nearby control the badge. **PAIRED ONLY** limits control to paired devices. Disconnect first, open **BLUETOOTH** and hold **SECURITY** if it shows **OPEN TO ALL**. Then hold **PAIR NEW**. Connect within 60 seconds and enter the six digits in the macOS pairing dialog. The Mac handles the bond across apps. In the sidebar, Send to badge captures the current artwork. Check the source in the sidebar. Each device has an independent acknowledged transfer. Check the LEDs after sending.

**Multiple badges** — Check the boxes beside the connected badges you want to update, then click **Send to selected**. The app checks each selected connection before it takes one snapshot. Each device reports success or failure separately. A failure on one badge does not roll back an upload on another.

**Stock firmware** — Choose **Stock USB** at the bottom of the sidebar to freeze the original loop at up to 42 frames. Animated slots use the highest speed setting (7). Connect one stock CH583, detect and explicitly upload. Choose **Back to editor** to return to the previous frame and playback state. A failed transfer stops without retrying.

## Other applications

Use **Export .badge** to save the exact converted artwork, including all three Social Battery messages. In the separate Badge Simulator app, choose **Load artwork**. The JSON file stores `format` (badge44-v1), `slots` (1 or 3) and `columns` (132 lowercase hex characters per frame, three per column, top pixel in bit 0). It contains no connection details. Use GIF to preserve the full editor loop.

Use Badge Manager for public Bluetooth names and firmware installation. Disconnect the badge from Studio before entering ISP mode.

## Development

The **before-app-split** branch preserves the combined application at d565edd. Reference BLE packets under tests/fixtures were captured from the host engine at firmware commit 2f761c7 with the three clock bytes zeroed.

## Origins and rollback

Native client adapted from commit 90bb956 in the badgemagic-firmware fork, based on fabi160704 and FOSSASIA badgemagic-firmware. The firmware fork retains its history and the pre-studio branch for rollback. Gallery metadata, C scenes and GIF fixtures come from roobert/badge-lab e79f76e. The original browser editor and recovery files remain separate. No firmware images are bundled.

## Shared library

The core directory contains a pinned source snapshot of badge-core. Build and test offline as usual. To adopt a newer commit from a clean sibling checkout, run `make sync-core`, review the diff and run `make test`. Commit core and core.rev together.
