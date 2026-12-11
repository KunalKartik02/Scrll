# Scrll (Panelo)

A free iOS app for designing **seamless Instagram carousels and collages**. You design
one long canvas, and Panelo splits it into perfectly aligned slides. A photo, gradient
or shape that crosses a seam continues on the next slide when people swipe.

There are no ads, no subscriptions, no watermark, no account and no tracking.
Everything is processed on the device.

> The code name is **Scrll**. On the home screen the app is called **Panelo**
> (`CFBundleDisplayName` in `project.yml`).

## Features

- **Seamless canvas:** 1–20 slides in portrait 4:5, square, story 9:16 or landscape
  1.91:1. The editor shows dashed lines where slides split.
- **Layouts:**
  - Full Bleed, Framed, Side by Side, Stacked and Grid fill each slide.
  - Panorama spans all slides.
  - Seamless puts big photos across each seam.
  - Filmstrip runs a row of squares across the seams.
  - Switching layouts moves your photos into the new frames.
- **Photos:** add up to 20 at once. They fill empty frames left to right, and the rest
  are placed on the slide in view. Tap a frame to replace its photo, and round its
  corners.
- **Text:** 10 fonts, bold, alignment, colour, an optional label background, and pinch
  to resize.
- **Shapes and backgrounds:** rectangles, rounded rectangles and circles. Background
  colours and gradients flow across the whole carousel.
- **Editing:**
  - Drag to move; pinch and twist to scale and rotate.
  - Moved items snap to slide edges, slide centres and seams, with guide lines.
  - Layer order, duplicate, opacity, "fill slide", and unlimited undo/redo.
- **Export:**
  - One image per slide at 1080 px, or 2160 px in high-resolution mode.
  - Saves to Photos in slide order, so Instagram's picker lists them in sequence.
  - Can also share through the share sheet.
- **Projects** autosave with thumbnails. You can rename, duplicate or delete them.

The app needs only **add-to-Photos** permission. Photos are picked with the system
picker, so the app never reads your library.

## Install on an iPhone for free

No Mac or paid developer account is needed. See [INSTALL.md](INSTALL.md).

## Run it on a Mac (one command)

```sh
git clone -b claude/scrl-ios-redesign-g0vove https://github.com/KunalKartik02/Scrll.git
cd Scrll && ./scripts/setup-mac.sh
```

The script:
- checks Xcode and installs XcodeGen
- generates the project
- runs every unit and end-to-end UI test in an iPhone simulator
- launches Panelo there

Add `--skip-tests` to only launch the app.

## Requirements (to build it yourself)

- Xcode 16 or later, iOS 17.0 or later (iPhone)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

```sh
xcodegen generate
open Scrll.xcodeproj
```

## CI

`.github/workflows/ios.yml` runs on pull requests and on pushes to `main`. Each run:
- generates the project
- runs the unit tests, including pixel checks of the exported slides
- runs an end-to-end UI test that creates, designs, exports and saves a carousel in the
  simulator, and keeps screenshots
- builds an unsigned `.ipa` for sideloading

## Project layout

```
Scrll/
  App/         Entry point
  Model/       Project, elements, layouts, snapping, undo history (pure, unit-tested)
  Storage/     Project files and photo import
  Rendering/   Canvas drawing and slide export (same view for editor and export)
  Editor/      Editor screen, inspector, sheets, export
  Projects/    Home screen and new-project sheet
  Shared/      Share sheet
ScrllTests/    Unit and rendering tests
ScrllUITests/  End-to-end UI test
```
