#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d -t innaio-dmg)"
trap 'rm -rf "$work"' EXIT
app="音诺同传.app"
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
package="音诺同传-$version-macOS-arm64.dmg"
codesign --verify --deep --strict "发布包/$app"
mkdir -p "$work/volume"
ditto "发布包/$app" "$work/volume/$app"
ln -s /Applications "$work/volume/Applications"
if [[ -f 发布包/使用说明.txt ]]; then cp 发布包/使用说明.txt "$work/volume/使用说明.txt"; fi
# Build without attaching a temporary writable filesystem to the user's Mac.
hdiutil makehybrid -hfs -hfs-volume-name "音诺同传" -o "$work/layout.dmg" "$work/volume"
hdiutil convert "$work/layout.dmg" -format UDZO -o "$work/$package"
hdiutil verify "$work/$package"
mv "$work/$package" 发布包/
cd 发布包
shasum -a 256 "$package" > "$package.sha256"
shasum -a 256 -c "$package.sha256"
