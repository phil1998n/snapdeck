#!/bin/bash
# Local Direct build. No distribution account, upload, launch or installation.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
root="$PWD"
mkdir -p .build
work=$(mktemp -d "$root/.build/direct.XXXXXX")
echo "$work"
cp -R Sources Resources "$work/"
cp LICENSE PRIVACY.md CREDITS.md "$work/"
# Local overrides take priority. The code can also build without any artwork.
artwork=Artwork
if [[ -d Brand ]]; then artwork=Brand; fi
if [[ -d "$artwork" ]]; then
    mkdir "$work/Brand"
    for f in SnapDeck.icns MenuBarTemplate{,@2x,@3x}.png; do
        cp -X "$artwork/$f" "$work/Brand/"
    done
else
    plutil -remove CFBundleIconFile "$work/Resources/Info.plist"
fi
cd "$work"
for file in Resources/Info.plist Resources/LoginInfo.plist; do
    plutil -insert LSApplicationCategoryType -string public.app-category.utilities "$file"
done
python3 "$root/Scripts/project.py"
xcodebuild -project SnapDeckDirect.xcodeproj -scheme SnapDeckDirect -configuration Release \
  -destination 'generic/platform=macOS' -sdk "$(xcrun --sdk macosx --show-sdk-path)" -jobs 2 \
  -disableAutomaticPackageResolution -derivedDataPath "$work/DerivedData" \
  -archivePath "$work/SnapDeckDirect.xcarchive" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO SWIFT_NUM_THREADS=2 archive
ditto --noextattr --norsrc --noacl SnapDeckDirect.xcarchive/Products/Applications/SnapDeck.app SnapDeck.app
for item in SnapDeck.app/Contents/Library/LoginItems/SnapDeckLogin.app SnapDeck.app; do
    codesign --force --options runtime --sign - --timestamp=none "$item"
    codesign --verify --strict "$item"
done
codesign --verify --deep --strict SnapDeck.app
echo "$work/SnapDeck.app"
