# SnapDeck

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/readme-header-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/media/readme-header-light.png">
  <img alt="SnapDeck – capture, stack, crop and mark up screenshots on your Mac" src="docs/media/readme-header-light.png">
</picture>

**Screenshots that stack up.**

SnapDeck is a native screenshot app for the Mac. Capture a region, a window or the entire screen, edit the result and share it when you choose. Your captures stay local to your Mac unless you choose to share them.

**Apple Silicon · macOS 14+ · English / Deutsch · GPL-3.0-only**

[Deutsch](README.md) · English · [Website](https://pniebler.de) · [Install and build](docs/INSTALLATION.en.md)

## SnapDeck 1.0.1 for macOS · Build 14

In [v1.0.1](https://github.com/phil1998n/snapdeck/releases/tag/v1.0.1), the setup buttons stay visible even on smaller displays.

**[Download DMG](https://github.com/phil1998n/snapdeck/releases/download/v1.0.1/SnapDeck-1.0.1-Build14-arm64.dmg)** · [SHA-256 checksum](https://github.com/phil1998n/snapdeck/releases/download/v1.0.1/SnapDeck-1.0.1-Build14-arm64.dmg.sha256)

The Mac App Store version is waiting for review.

**[▶ Watch the product video on YouTube](https://youtu.be/cyzFMLXoTNU)** · [Silent preview · 24 s · MP4](docs/media/snapdeck-en.mp4?raw=true)

## Features

- **Capture:** select a region, a window or the full screen. Assemble scrolling captures by manually scrolling and adding successive frames.
- **Stack:** shots appear in a small floating deck that expands upward on hover. Copy, pin, drag as a PNG file, save or remove a shot directly.
- **Crop:** eight handles, a movable crop frame and exact pixel values. Undo changes when needed.
- **Annotate and redact:** arrows, lines, shapes, text, highlights and numbered markers. Opaque black masks in rendered exports.
- **Text and QR:** on-device text and QR recognition. Detected links never open automatically.
- **Tools:** color picker, pixel measurement, zoom, resize, rotation, backgrounds, shadows and GIF creation from multiple shots.
- **Library:** an optional temporary cache keeps captures in memory for up to one hour. Explicitly saved files are retained.

[![Open the SnapDeck video on YouTube. Preview of annotations, the deck, shortcuts and cropping.](docs/media/readme-features.png)](https://youtu.be/cyzFMLXoTNU)

*Select the preview to open the English product video on YouTube. The illustrations use fictional sample data.*

## Getting started

After [installation or a local build](docs/INSTALLATION.en.md), look for SnapDeck in the menu bar.

1. On first launch, choose **Request Access** or **Later**. Return to the screen recording guide anytime under **Settings → Permissions → Open Setup**. You can edit local images without granting access.
2. Click SnapDeck in the menu bar, choose **Area**, drag to select and press Return. With `⌥⇧1`, releasing the mouse button captures the selection immediately.
3. Captures appear in the deck. Click the preview to edit it or use the actions to copy, save or drag it to a destination.
4. Save important shots before quitting. Unsaved captures and edits cannot be recovered after quitting.

### Setup and menu bar

<p>
  <img src="docs/media/setup-en.png" width="57%" alt="SnapDeck asks for screen recording access">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/media/menu-en-dark.png">
    <img src="docs/media/menu-en-light.png" width="34%" alt="Four capture modes and tools in the menu">
  </picture>
</p>

Setup from Build 14 and menu from Build 13, rendered with sample data. Switch languages under **Settings → General**.

| Default shortcut | Action |
| --- | --- |
| `⌥⇧1` / `2` / `3` | Capture area / window / screen |
| `⌥⇧4` | Manual scrolling capture |
| `⌥⇧5` / `6` / `7` | Text and QR / measure / color |
| `⌥⇧D` / `B` | Expand deck / open library |

Global shortcuts are customizable. [Detailed guide in German](docs/BEDIENUNG.md)

## Local and private

SnapDeck requires no account and has no telemetry, upload service or cloud service of its own. Optional caching is off by default. When enabled, the one-hour expiry is measured from the time of capture. SnapDeck cannot identify every synchronization service, so review your export or copy destination. Redaction masks are opaque in rendered exports, while original pixels may remain in memory for Undo. Check each exported file before sharing it.

[Privacy](PRIVACY.md) · [Credits and licenses](CREDITS.md)

## Development and support

The Direct version uses Swift, AppKit and SwiftUI. Build it on an Apple Silicon Mac with Xcode and Python 3. There are no external package dependencies.

```sh
bash Scripts/build-direct.sh
```

[Build, tests and DMG](docs/INSTALLATION.en.md) · [Artwork and media](docs/ARTWORK.md)

Questions or a bug report? Include the steps to reproduce it, the SnapDeck version and macOS version. Please omit confidential screenshots, passwords or private paths.

**Philipp Niebler** · [Website](https://pniebler.de) · [dev@pniebler.de](mailto:dev@pniebler.de)

The source code is licensed under the [GNU General Public License version 3](LICENSE), version 3 only (GPL-3.0-only).
