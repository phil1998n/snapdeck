# SnapDeck 1.0.0 · Build 11 · RC1

Native macOS menu bar utility for Apple Silicon, macOS 14 and later. This source tree contains Swift code, tests, bundle definitions, the local assembly script and a synthetic scrolling fixture. No external package dependencies.

## Local build

Use Apple Silicon, Python 3 and Apple build tools with Swift Testing and the macOS 26 SDK or newer. Tested with Swift 6.4.4 and macOS SDK 27.3. No Apple account is needed for this local ad hoc build. From the repository root run

```sh
swift test -j 2 --disable-xctest --enable-swift-testing --no-parallel
swift test -c release -j 2 --disable-xctest --enable-swift-testing --no-parallel
swift build -c release -j 2
out=$(mktemp -d .build/bundle.XXXXXX)
bash Scripts/assemble.sh "$(swift build -c release --show-bin-path)" "$out/SnapDeck.app"
```

The script verifies the local ad hoc signatures and runs both embedded self-tests. These do not register a login item or create a screen capture. The unbranded build uses system icons. It has the same Swift code and tests. The optional artwork is separate from the source license. If you have the matching branded app and permission to use its artwork, run these additional commands with SnapDeck.app in the current folder.

```sh
art=$(mktemp -d .build/art.XXXXXX)
mkdir "$art/App-Icon" "$art/Menueleiste"
cp SnapDeck.app/Contents/Resources/SnapDeck.icns "$art/App-Icon/"
for file in MenuBarTemplate.png MenuBarTemplate@2x.png MenuBarTemplate@3x.png
do
  cp "SnapDeck.app/Contents/Resources/$file" "$art/Menueleiste/"
done
dest=$(mktemp -d .build/branded.XXXXXX)
bash Scripts/assemble.sh "$(swift build -c release --show-bin-path)" "$dest/SnapDeck.app" "$art"
```

This procedure reproduces a functional local bundle. SDK, linker, signing and archive metadata may change byte hashes. This candidate has no Developer ID signature or Apple notarization. See [installation and verification](docs/INSTALLATION.md).

## Using SnapDeck

Choose a capture from the menu bar, then copy, edit or save the local preview. The editor supports an adjustable crop frame and masked raster export. Scrolling capture is manual. Screen recording access is only needed to capture the screen. Login is optional and disabled by default.

See the [German guide](docs/TESTNOTIZ-0.3.0.md) and [offline scrolling example](docs/Scrollprobe.html).

## Author, privacy and license

Concept and development by [Philipp Niebler](https://pniebler.de). Copyright © 2026 Philipp Niebler.

SnapDeck source code is licensed under the [GNU General Public License, version 3 only](LICENSE) (GPL-3.0-only). No warranty to the extent permitted by applicable law. See [Credits and system components](CREDITS.md) and [Privacy](PRIVACY.md). These documents are available offline in the app.
