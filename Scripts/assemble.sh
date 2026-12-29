#!/bin/bash
# Run from the source root. The optional third argument is a local artwork directory.
set -euo pipefail
umask 077
bin=${1:?Pass the Swift release binaries directory}
app=${2:?Pass a new destination ending in .app}
test ! -e "$app" && test ! -L "$app" && [[ "$app" = *.app ]] || exit 1
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
build=$(plutil -extract CFBundleVersion raw Resources/Info.plist)
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
helper="$app/Contents/Library/LoginItems/SnapDeckLogin.app"
mkdir -p "$helper/Contents/MacOS"
install -m 755 "$bin/SnapDeckLogin" "$helper/Contents/MacOS/SnapDeckLogin"
cp Resources/LoginInfo.plist "$helper/Contents/Info.plist"
plutil -lint "$helper/Contents/Info.plist"
test "$(lipo -archs "$helper/Contents/MacOS/SnapDeckLogin")" = arm64
test "$(plutil -extract CFBundleVersion raw "$helper/Contents/Info.plist")" = "$build"
test "$(plutil -extract CFBundleShortVersionString raw "$helper/Contents/Info.plist")" = "$version"
codesign --force --sign - --timestamp=none "$helper"
codesign --verify --strict --verbose=2 "$helper"
install -m 755 "$bin/SnapDeck" "$app/Contents/MacOS/SnapDeck"
cp Resources/Info.plist "$app/Contents/"
cp LICENSE PRIVACY.md CREDITS.md "$app/Contents/Resources/"
for doc in LICENSE PRIVACY.md CREDITS.md; do
    cmp "$doc" "$app/Contents/Resources/$doc"
done
if test -n "${3:-}"; then
  logo=$3
  cp "$logo/App-Icon/SnapDeck.icns" "$logo/Menueleiste"/MenuBarTemplate*.png "$app/Contents/Resources/"
else
  plutil -remove CFBundleIconFile "$app/Contents/Info.plist"
fi
plutil -lint "$app/Contents/Info.plist"
test "$(lipo -archs "$app/Contents/MacOS/SnapDeck")" = arm64
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
"$app/Contents/MacOS/SnapDeck" --self-test
"$helper/Contents/MacOS/SnapDeckLogin" --self-test
test "$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")" = 14.0
otool -l "$app/Contents/MacOS/SnapDeck" | grep -A5 LC_BUILD_VERSION | grep -Eq 'minos 14\.0([.]0)?$'
