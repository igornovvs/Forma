#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/Build/Build/Products/Release/Forma.app"
ext="$app/Contents/PlugIns/FormaWidget.appex"
[[ -d "$ext" ]] || { echo "Run bash Build.command first." >&2; exit 1; }
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$version" == "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ext/Contents/Info.plist")" ]]
/usr/bin/lipo "$app/Contents/MacOS/Forma" -verify_arch arm64
/usr/bin/lipo "$ext/Contents/MacOS/FormaWidget" -verify_arch arm64
/usr/bin/codesign --verify --deep --strict --verbose=2 "$app"
stage=$(mktemp -d "${TMPDIR:-/tmp}/forma.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
/usr/bin/ditto "$app" "$stage/Forma.app"
cp LICENSE "$stage/LICENSE.txt"
ln -s /Applications "$stage/Applications"
mkdir -p dist
file="Forma-$version-AppleSilicon.dmg"
hdiutil create -ov -format UDZO -fs HFS+ -volname "Forma $version" -srcfolder "$stage" "dist/$file"
hdiutil verify "dist/$file"
(cd dist && shasum -a 256 "$file" > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
