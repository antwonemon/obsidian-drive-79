# Obsidian Drive '79

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-DMG-blue)
![Swift](https://img.shields.io/badge/Swift-native-F05138?logo=swift&logoColor=white)
[![Release](https://img.shields.io/github/v/release/antwonemon/obsidian-drive-79)](https://github.com/antwonemon/obsidian-drive-79/releases/latest)
[![License](https://img.shields.io/github/license/antwonemon/obsidian-drive-79)](LICENSE)

A tiny, native macOS companion inspired by the classic 1979 Porsche 911 SC.
Watch an original 3D car cruise along the bottom of your focused window, with
seasonal weather that reacts to its movement.

[Download v1.2.0](https://github.com/antwonemon/obsidian-drive-79/releases/tag/v1.2.0) · [Report an issue](https://github.com/antwonemon/obsidian-drive-79/issues)

<!-- Add a short, optimized demo GIF to docs/media/demo.gif, then uncomment:
![Obsidian Drive '79 in motion](docs/media/demo.gif)
-->

## Features

- **Follow your focus:** Active Window or Active Display mode, with support for Spaces,
  full-screen apps, and multiple displays. No Accessibility or Screen Recording
  permissions are required.
- **Car-driven weather:** Automatic seasonal weather, snow, rain, fog, sunbeams,
  autumn leaves, cherry blossoms, or off. Particles respond to the car's direction,
  wake, headlights, and movement rather than the cursor.
- **Living ground effects:** Snow drifts, evaporating puddles, tire splashes,
  leaf piles, and petals, using a pool capped at 28 buildup layers.
- **Independent controls:** Toggle the car, weather, ground buildup, and car
  direction/wake from Settings or the `911` menu bar icon.
- **Make it yours:** Eight classic paints and custom colors, paint finishes,
  rim and caliper colors, window tint, side lettering, adjustable headlight
  brightness, reach, and color temperature (3000–6500 K), road line opacity,
  car size, speed, offset, and launch at login.
- **Designed to stay lightweight:** Metal bakes sprites when visual settings
  change; Core Animation handles movement. Low Power Mode limits animation
  to 30 FPS and halves particle counts. Rendering pauses when hidden,
  asleep, or locked.

<!-- Add a Settings screenshot to docs/media/settings.png, then uncomment:
![Customization and weather settings](docs/media/settings.png)
-->

## Install

**Requirements:** macOS 13 Ventura or later. The v1.2.0 DMG contains an
Apple silicon (arm64) build. Intel compatibility is not verified.

### Download the DMG

1. Download [ObsidianDrive79-v1.2.0.dmg](https://github.com/antwonemon/obsidian-drive-79/releases/download/v1.2.0/ObsidianDrive79-v1.2.0.dmg).
2. Open the disk image and drag `Obsidian Drive 79.app` onto the **Applications** shortcut.
3. Eject the disk image and open the app from Applications.
4. Look for the `911` icon in your menu bar.

The release is ad hoc signed, not Apple Developer ID signed or notarized.
If Gatekeeper prevents launch, first verify that you downloaded the official
release and that the checksum matches. On older macOS versions, Control-click
the app and choose **Open**. On newer versions, try launching the app, then use
**System Settings > Privacy & Security > Open Anyway**, if available.

Alternatively, only for a verified copy you trust, remove quarantine from this
specific app:

```bash
xattr -dr com.apple.quarantine "/Applications/Obsidian Drive 79.app"
```

Verify the download (run from the directory containing the DMG):

```bash
shasum -a 256 ObsidianDrive79-v1.2.0.dmg
```

Expected SHA-256:

```text
8de15f35473a2f1326528e8324419185196940a2de43a5a68b8d77821bb0c63e
```

### Build from source

Install the Xcode Command Line Tools, if needed:

```bash
xcode-select --install
```

Then run:

```bash
git clone https://github.com/antwonemon/obsidian-drive-79.git
cd obsidian-drive-79
bash install.command
```

The installer builds, ad hoc signs, and launches the app from
`/Applications` (or `~/Applications` when the system Applications directory
is not writable). It builds for the host architecture.

To build a release disk image without installing the app:

```bash
bash scripts/build-dmg.sh
```

The app and DMG are written to `dist/`, which is excluded from Git.

### Homebrew (optional, once the tap is published)

The [cask template](packaging/homebrew/obsidian-drive-79.rb) is included in the
source repository. Once the maintainer publishes the tap:

```bash
brew tap antwonemon/obsidian-drive-79
brew install --cask antwonemon/obsidian-drive-79/obsidian-drive-79
```

The same notarization and Apple silicon limitations apply.

## Architecture

- `Sources/`: Swift, AppKit, SwiftUI, Metal rendering, and overlay logic
- `Resources/`: original car mesh and Metal shaders
- `blender/` and `assets/`: procedural model generator and source assets
- `scripts/`: release packaging
- `packaging/homebrew/`: optional cask template

The approximately 1 MB v1.2.0 DMG uses a hybrid Metal and Core Animation
architecture. Development measurements suggest a sprite bake of roughly 3.4 ms
on visual changes and estimated update overhead of 0.12% under tested
conditions. These are estimates, not universal performance guarantees.

See [CHANGELOG.md](CHANGELOG.md) for version history and [ASSETS.md](ASSETS.md)
for asset provenance.

## Contributing

Bug reports, feature requests, and pull requests are welcome. Include your
macOS version, Mac chip, app version, and steps to reproduce any issue.

## License

See [LICENSE](LICENSE). The original code and assets are provided under the
terms stated there.

Obsidian Drive '79 is an independent fan project. It is not affiliated with,
endorsed by, or sponsored by Porsche. Porsche and related names and marks
belong to their respective owners.
