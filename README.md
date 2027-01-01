# LED Badge Toolbox

Create animations and stream live data to 44 × 11 LED badges from macOS, iPhone or iPad. The Mac tools also let you manage firmware and test Bluetooth connections.

| App | What you can do | Platforms |
| --- | --- | --- |
| [Badge Studio](badge-studio/) | Design animations and upload them to a badge | macOS, iOS, iPadOS |
| [Badge Live](badge-live/) | Stream text, a clock or live data | macOS, iOS, iPadOS |
| [Badge Manager](badge-manager/) | Rename a badge or install firmware over USB | macOS |
| [Badge Simulator](badge-simulator/) | Preview artwork with simulated hardware | macOS |
| [Badge Link Test](badge-link-test/) | Test Bluetooth stability and inspect events | macOS |

## Get started

With macOS developer tools installed, run these commands from the repository root.

```sh
make -C badge-studio test
make -C badge-studio run
```

Studio supports stock USB uploads. Live requires [streaming firmware](https://github.com/roobert/badgemagic-firmware/tree/b1144c). Check the [Manager guide](badge-manager/) for badge compatibility before installing firmware.

For iPhone and iPad, follow the [Studio](badge-studio/ios/) or [Live](badge-live/ios/) setup guide. Both Xcode projects use [Badge Core](badge-core/) directly. The Mac apps that use Core include source snapshots.

## Simulator

The simulator uses a separate firmware checkout. Follow the [simulator guide](badge-simulator/) for dependencies, then prepare the pinned revision from the toolbox root.

```sh
git clone https://github.com/roobert/badgemagic-firmware.git badgemagic-firmware
git -C badgemagic-firmware checkout "$(cat badge-simulator/firmware.rev)"
make -C badge-simulator test
```
