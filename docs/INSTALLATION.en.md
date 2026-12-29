# SnapDeck 1.0.0 for macOS · Build 13

[Overview](../README.en.md) · [Deutsch](INSTALLATION.md)

SnapDeck runs on Apple Silicon Macs with macOS 14 or later. The Mac App Store version is waiting for review.

## Install the Direct version

The signed, notarized DMG and its checksum are available once [v1.0.0](https://github.com/phil1998n/snapdeck/releases/tag/v1.0.0) is published.

**[Download DMG](https://github.com/phil1998n/snapdeck/releases/download/v1.0.0/SnapDeck-1.0.0-Build13-arm64.dmg)** · [SHA-256 checksum](https://github.com/phil1998n/snapdeck/releases/download/v1.0.0/SnapDeck-1.0.0-Build13-arm64.dmg.sha256)

1. Save both files in the same folder and run `shasum -a 256 -c SnapDeck-1.0.0-Build13-arm64.dmg.sha256` there. Stop if the checksum differs.
2. Save open captures. Before replacing a previous installation, disable launch at login and quit the running app.
3. Open the DMG. Drag SnapDeck to **Applications**, eject the volume and launch SnapDeck from **Applications**. If macOS displays a warning, keep system protections enabled and verify the source.
4. Choose **Request Access** for screen recording or **Later** to work with local images. Reopen the guide under **Settings → Permissions → Open Setup**.

## Build locally

Open the project directory in Terminal. Use a full installation of Xcode with the macOS SDK and Python 3. Tested with Xcode 27.3. There are no external package dependencies.

```sh
bash Scripts/build-direct.sh
```

The last line prints the path to `SnapDeck.app` in a new directory under `.build`. The script signs the app ad hoc without installing or launching it. Local builds carry neither a Developer ID distribution signature nor a notarization ticket.

Run the tests from the same directory.

```sh
swift test --disable-xctest --enable-swift-testing --no-parallel -j 2
```

The [artwork directory](ARTWORK.md) contains the optional app and menu bar icons. To override them, place your own four files in a local `Brand/` directory.

## Create a local DMG

Set `APP` to the full app path printed during the build. The script requires the app icon, an unused volume name of “SnapDeck” and a new output path. It mounts its own image temporarily and verifies the read-only result.

```sh
APP="/path/to/SnapDeck.app"
/usr/bin/python3 -B Scripts/DMG/make-dmg.py "$APP" .build/SnapDeck-local.dmg
```

[Privacy](../PRIVACY.md) · [Credits](../CREDITS.md) · [GPL-3.0-only](../LICENSE)
