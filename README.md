<div align="center">

<img src="docs/media/logo.svg" width="144" alt="Obsidian Drive 79 side silhouette logo">

# Obsidian Drive '79

A little classic 911 for your Mac.

An original 1979 Porsche 911 SC cruises along the bottom of your active window or display, bringing interactive seasonal weather and a customizable retro car to your everyday desktop.

[![Download for Mac (DMG)](https://img.shields.io/badge/Download%20for%20Mac-DMG-2f7262?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/antwonemon/obsidian-drive-79/releases/download/v1.2.1/ObsidianDrive79-v1.2.1.dmg)

**Free and open source · macOS 13+ · Apple silicon · 1.18 MB**

[Install](#install) · [Getting started](#getting-started) · [Features](#everything-it-does) · [Performance](#performance-and-privacy) · [Changelog](CHANGELOG.md) · [Support](#support)

[![Release](https://img.shields.io/github/v/release/antwonemon/obsidian-drive-79)](https://github.com/antwonemon/obsidian-drive-79/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/antwonemon/obsidian-drive-79/total)](https://github.com/antwonemon/obsidian-drive-79/releases)
[![Build](https://github.com/antwonemon/obsidian-drive-79/actions/workflows/build.yml/badge.svg)](https://github.com/antwonemon/obsidian-drive-79/actions/workflows/build.yml)
![macOS](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple)
[![License](https://img.shields.io/github/license/antwonemon/obsidian-drive-79)](LICENSE)

</div>

## What is Obsidian Drive '79?

Obsidian Drive '79 is a small menu bar app that adds a miniature, animated car to your desktop without turning it into a game or distracting from your work. The car follows the window you're using, can travel across an entire display, and interacts with rain, snow, fog, and other seasonal effects.

It is built natively for macOS and does not require Accessibility or Screen Recording permissions. You can customize almost every detail, turn the weather off, or enjoy the weather without the car. Your regular windows and apps remain usable because the overlay is click-through.

## Install

**Requirements:** macOS 13 Ventura or later on an Apple silicon Mac (M-series). The current DMG is built for arm64; Intel Mac compatibility has not been verified.

1. Click **[Download for Mac (.dmg)](https://github.com/antwonemon/obsidian-drive-79/releases/download/v1.2.1/ObsidianDrive79-v1.2.1.dmg)** above.
2. Open `ObsidianDrive79-v1.2.1.dmg` from your Downloads folder.
3. Open **Applications** in a separate Finder window (Finder > Go > Applications, or Shift-Command-A). Drag **Obsidian Drive 79.app** from the disk image into Applications. The disk image contains only the app.
4. Eject the disk image, then open the app from your Applications folder.
5. Look for the **911** icon in the menu bar at the top of your screen.

That's it. You don't need Terminal, Xcode, Homebrew, an account, or the GitHub source code ZIP to install the app.

### If macOS says “Obsidian Drive 79” Not Opened

macOS Gatekeeper may display **“Apple could not verify ‘Obsidian Drive 79’ is free of malware”** because the app is ad hoc signed, but not yet signed with an Apple Developer ID or notarized by Apple. The warning means Apple has not verified this build; it is not proof that the app is unsafe.

First copy the app from the DMG into **Applications**. If you have verified the official download and trust it, open **System Settings > Privacy & Security > Open Anyway**, or open Terminal and paste this single command:

```bash
xattr -dr com.apple.quarantine "/Applications/Obsidian Drive 79.app" && open "/Applications/Obsidian Drive 79.app"
```

This removes the quarantine flag only from Obsidian Drive '79 and opens it. It does not disable Gatekeeper system-wide. No administrator password is normally required. Do not run this command for a download you haven't verified or do not trust.

<details>
<summary>Verify the official DMG checksum</summary>

To verify the DMG, open Terminal and run:

```bash
shasum -a 256 ~/Downloads/ObsidianDrive79-v1.2.1.dmg
```

The result should match:

```text
254a7b6b42e2cde7b5c15c035d680f4714f595b01056bb9863d181da7791b6df
```

</details>

## Getting started

Click the **911** menu bar icon to access quick controls:

| Menu option | What it does |
| --- | --- |
| Settings… | Opens the customization window for appearance, lighting, weather, and behavior. |
| Show Porsche | Shows or hides the car without needing to quit the app. |
| Show Weather | Turns the seasonal effects on or off. |
| Follow | Chooses whether the car follows your active window or your active display. |
| Season | Changes the current weather effect. |
| Pause / Resume | Pauses or resumes the car's movement. |
| Show / Hide Road Line | Toggles the dashed road marking. |
| Quit Obsidian Drive '79 | Closes the app and removes its overlay and menu bar icon. |

**A good starting setup:** open Settings, choose Active Window, leave the season on Auto, and adjust Car Size and Driving Speed until the overlay feels comfortable. You can always choose Reset to Defaults at the bottom of Settings.

## Everything it does

### Follows your workspace

- **Active Window.** The car follows the bottom of whichever window you are currently using. Switch apps, and the overlay moves to the new window.
- **Active Display.** Prefer the car to stay along the bottom of your current screen instead of following individual windows? Select this mode.
- **Spaces and full-screen apps.** The overlay is designed to follow you as you switch desktops and supported full-screen applications, including across multiple displays.
- **Click-through overlay.** The car and weather do not intercept clicks on your desktop or other app windows. The current source also reserves a small physical screen-edge clearance for native Dock and menu bar gestures, without changing macOS settings.

### A little car that's yours

Open **911 > Settings > Car Appearance** to customize the original 3D model.

- **Exterior Paint.** Choose one of eight classic-inspired colors or use the color picker to create your own.
- **Paint Finish.** Change the way light reflects off the bodywork.
- **Rim Style, Rim Color, and Brake Caliper.** Personalize the wheels and brake details.
- **Window Tint and side lettering.** Darken the windows and independently show or hide the PORSCHE side decal.
- **Headlights and Taillights.** Turn either set of lights on or off. Adjust headlight brightness, beam reach, and color temperature from warm 3000 K to cool 6500 K.
- **Enable Porsche Car.** Turn off the car entirely if you would rather enjoy the weather effects alone.

### Seasonal weather that comes alive

In **Settings > Seasonal Weather**, choose an effect manually or let the app select one according to the calendar. Auto is a decorative seasonal mode, not a local weather forecast.

| Season | What you'll see |
| --- | --- |
| Auto (Season) | Snow in December–February, blossoms in March–May, sunbeams in June–August, and autumn leaves in September–November. |
| Snow | Falling flakes and soft snow drifts that the car can scatter as it passes. |
| Rain | Falling droplets, puddles, tire splashes, and gradual evaporation. |
| Fog | Soft drifting fog that responds to the car's wake and headlights. |
| Sunbeams | Warm shafts of light that respond to the car's direction. |
| Autumn Leaves | Drifting leaves and clustered leaf piles along the ground. |
| Cherry Blossoms | Floating pink petals and gentle ground drifts. |
| Off | No seasonal weather. |

The current source refines rain, snow, fog, and sunbeams with depth-aware, cached procedural effects. Weather remains bounded and preserves ground buildup during window resizing.

- **Intensity and Base Wind.** Choose how pronounced the weather looks and adjust its background motion.
- **Weather Area.** Confine weather to the active window or spread it across the full display.
- **Ground Buildup.** Enable or disable snow drifts, puddles, leaves, and petal accumulation. The reusable buildup pool is capped at 28 layers to avoid unlimited growth.
- **Follow Car Direction & Wake.** Let weather react to the car's direction and passing movement instead of simply drifting. Airborne weather still follows the car; optional cursor brushing affects ground buildup only.
- **Brush Buildup with Cursor.** Sweep the pointer along snow, leaves, or petals to push and merge piles, or brush a puddle to make it splash. No clicks or additional permissions are needed.
- **Independent controls.** Keep the weather on while hiding the car, or drive without weather at all. Use Settings for the separate buildup and wake controls.

### Adjust the look and feel

Under **Lighting & Environment**, adjust the car's ambient light, light intensity and direction, shadows, and reflections. Turn the dashed Road Line on or off and set how visible it is.

Under **General**, fine-tune where and how your car drives:

| Setting | What it does |
| --- | --- |
| Car Size | Adjust the displayed size from 20 to 120 points. |
| Driving Speed | Adjust the travel speed from 20 to 220 points per second. |
| Vertical Position | Move the car from −120 to +120 points relative to the bottom of the window or display. The lowest setting retains a tiny reveal strip and respects a visible Dock. |
| Playful Driving | Occasional gentle acceleration bursts and tiny cartoon hops on clear stretches; disable for steady cruising. |
| Launch at Login | Automatically start the app when you sign in to your Mac. |
| Reset to Defaults | Restore the original app settings. |

## Performance and privacy

Obsidian Drive '79 is designed to be small and unobtrusive, even when you have other apps open.

- **Native macOS architecture.** Swift, AppKit, SwiftUI, Metal, and Core Animation rather than a separate browser or game engine.
- **Efficient rendering.** Metal generates the car sprite on visual settings changes; normal driving uses lightweight Core Animation transforms. Weather reuses its layers instead of allocating them endlessly.
- **Low Power Mode.** Animation is capped at 30 FPS with reduced particle counts to save resources.
- **Automatic suspension.** Rendering pauses when hidden, asleep, or locked.
- **No Accessibility or Screen Recording permission.** Active window tracking does not require these permissions.

Development measurements suggest a roughly 3.4 ms sprite bake and estimated update overhead of 0.12% under tested conditions. Actual CPU and energy usage vary with weather, display, refresh rate, and hardware.

## Troubleshooting

- **I can't find the app.** Open Applications and launch Obsidian Drive 79. It is a menu bar app, so look for the 911 icon rather than a Dock icon.
- **I can't see the car.** Make sure Show Porsche is enabled and the app is not paused. Try Active Display mode and check Car Size and Vertical Position.
- **I can't see the weather.** Make sure Show Weather is enabled and the season is not Off. Check Intensity and Weather Area in Settings.
- **I downloaded a ZIP instead of a DMG.** The ZIP and tar.gz shown in GitHub Releases are source archives. Use the [DMG download](https://github.com/antwonemon/obsidian-drive-79/releases/download/v1.2.1/ObsidianDrive79-v1.2.1.dmg) to install the app.
- **How do I update?** Quit the app, download the new release DMG, and drag the new app into Applications. Choose Replace when prompted.
- **How do I uninstall?** Disable Launch at Login if enabled, quit the app from the 911 menu, and move Obsidian Drive 79.app from Applications to the Trash.

## For developers

Most users can skip this section and install the DMG.

<details>
<summary>Build from source</summary>

Install the Xcode Command Line Tools if needed:

```bash
xcode-select --install
```

Then run:

```bash
git clone https://github.com/antwonemon/obsidian-drive-79.git
cd obsidian-drive-79
bash install.command
```

The installer builds and ad hoc signs the app for the host architecture, installs it in Applications (or ~/Applications if necessary), and launches it.

To create a release disk image without installing the app:

```bash
bash scripts/build-dmg.sh
```

The compiled app and DMG are written to the ignored `dist/` directory.

</details>

<details>
<summary>Homebrew distribution (optional, not yet published)</summary>

The [Homebrew cask template](packaging/homebrew/obsidian-drive-79.rb) is included for future tap distribution. Once the tap is published, it can be installed with:

```bash
brew tap antwonemon/obsidian-drive-79
brew install --cask antwonemon/obsidian-drive-79/obsidian-drive-79
```

For now, use the DMG above.

</details>

<details>
<summary>Repository structure</summary>

- `Sources/`: Swift rendering, overlay, settings, and app logic
- `Resources/`: original car mesh and Metal shaders
- `blender/` and `assets/`: procedural model generator and source assets
- `scripts/`: release packaging
- `packaging/homebrew/`: optional cask template

See [ASSETS.md](ASSETS.md) for asset provenance and [CHANGELOG.md](CHANGELOG.md) for the version history.

</details>

## Support

Have a suggestion, or something isn't working? [Open an issue](https://github.com/antwonemon/obsidian-drive-79/issues) with your app version, macOS version, Mac chip, and a description of the problem.

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), and [LICENSE](LICENSE) for more information.

Obsidian Drive '79 is an independent fan project and is not affiliated with, endorsed by, or sponsored by Porsche. Porsche and related names and marks belong to their respective owners.
