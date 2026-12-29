#!/bin/bash
# Run from the source root. The optional third argument is a local artwork directory.
set -euo pipefail
umask 022
# Strip only the staged copies. Keep the SwiftPM debug information locally.
prepare_binary() {
  local executable=$1 rpath paths links
  strip -S -x "$executable"
  paths=$(otool -l "$executable" | awk '/cmd LC_RPATH/{p=1; next} p && $1=="path"{sub(/^ *path /,""); sub(/ \(offset [0-9]+\)$/,""); print; p=0}')
  while IFS= read -r rpath; do
    case "$rpath" in
      /usr/lib/swift|@loader_path) ;;
      /Library/Developer/*|*/Contents/Developer/*) install_name_tool -delete_rpath "$rpath" "$executable" ;;
      *) echo "Unexpected runtime search path" >&2; return 1 ;;
    esac
  done <<< "$paths"
  links=$(otool -L "$executable")
  printf '%s\n' "$links" | awk 'NR > 1 && $1 !~ /^\/(System\/Library|usr\/lib)\//{exit 1} END{if (NR < 2) exit 1}'
  python3 - "$executable" <<'PYTHON'
import os, sys
data = open(sys.argv[1],"rb").read()
for marker in [os.fsencode(os.getcwd()), b"/" + b"Users/", b"/" + b"Volumes/", b".build/", b"/Library/Developer/", b"/Contents/Developer/"]:
    if marker in data:
        raise SystemExit("Local build path in executable")
PYTHON
  otool -l "$executable" | grep -A5 LC_BUILD_VERSION | grep -Eq 'minos 14\.0([.]0)?$'
}
bin=${1:?Pass the Swift release binaries directory}
app=${2:?Pass a new destination ending in .app}
test ! -e "$app" && test ! -L "$app" && [[ "$app" = *.app ]] || exit 1
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
build=$(plutil -extract CFBundleVersion raw Resources/Info.plist)
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
helper="$app/Contents/Library/LoginItems/SnapDeckLogin.app"
mkdir -p "$helper/Contents/MacOS"
install -m 755 "$bin/SnapDeckLogin" "$helper/Contents/MacOS/SnapDeckLogin"
cp -X Resources/LoginInfo.plist "$helper/Contents/Info.plist"
plutil -lint "$helper/Contents/Info.plist"
test "$(plutil -extract LSMinimumSystemVersion raw "$helper/Contents/Info.plist")" = 14.0
test "$(lipo -archs "$helper/Contents/MacOS/SnapDeckLogin")" = arm64
test "$(plutil -extract CFBundleVersion raw "$helper/Contents/Info.plist")" = "$build"
test "$(plutil -extract CFBundleShortVersionString raw "$helper/Contents/Info.plist")" = "$version"
prepare_binary "$helper/Contents/MacOS/SnapDeckLogin"
codesign --force --options runtime --sign - --timestamp=none "$helper"
codesign --verify --strict --verbose=2 "$helper"
install -m 755 "$bin/SnapDeck" "$app/Contents/MacOS/SnapDeck"
cp -X Resources/Info.plist "$app/Contents/"
cp -X LICENSE PRIVACY.md CREDITS.md "$app/Contents/Resources/"
for doc in LICENSE PRIVACY.md CREDITS.md; do
    cmp "$doc" "$app/Contents/Resources/$doc"
done
if test -n "${3:-}"; then
  logo=$3
  for asset in App-Icon/SnapDeck.icns Menueleiste/MenuBarTemplate{,@2x,@3x}.png; do
    test -f "$logo/$asset" && test ! -L "$logo/$asset" || exit 1
    cp -X "$logo/$asset" "$app/Contents/Resources/"
  done
else
  plutil -remove CFBundleIconFile "$app/Contents/Info.plist"
fi
plutil -lint "$app/Contents/Info.plist"
test "$(lipo -archs "$app/Contents/MacOS/SnapDeck")" = arm64
prepare_binary "$app/Contents/MacOS/SnapDeck"
codesign --force --options runtime --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
"$app/Contents/MacOS/SnapDeck" --self-test
"$helper/Contents/MacOS/SnapDeckLogin" --self-test
test "$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")" = 14.0
otool -l "$app/Contents/MacOS/SnapDeck" | grep -A5 LC_BUILD_VERSION | grep -Eq 'minos 14\.0([.]0)?$'
