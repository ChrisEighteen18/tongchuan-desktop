#!/bin/bash
# 本地构建。可通过 SIGN_IDENTITY 指定钥匙串内的签名证书。
# 不申请网络时间戳，不上传至公证服务。
set -euo pipefail
umask 022
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

root="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$root"
plutil -lint Resources/Info.plist Resources/Entitlements.plist
plutil -convert json -o - Resources/Locales.json >/dev/null
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
name="$(plutil -extract CFBundleName raw Resources/Info.plist)"
binary="$(plutil -extract CFBundleExecutable raw Resources/Info.plist)"
identifier="$(plutil -extract CFBundleIdentifier raw Resources/Info.plist)"
minimum="$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)"
identity="${SIGN_IDENTITY:--}"
output="$root/发布包"
archive="$binary-$version-macOS-arm64.zip"
mkdir -p "$output"
cp 使用说明.txt "$output/LingoWave-使用说明.txt"
work="$(mktemp -d "$output/.build.XXXXXXXX")"
app="$work/$name.app"
contents="$app/Contents"
destination="$output/$name.app"

cleanup() {
    if [[ -d "$work/previous.app" && ! -e "$destination" ]]; then
        mv "$work/previous.app" "$destination" || return
    fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "$contents/MacOS" "$contents/Resources" "$work/unpacked"
install -m 644 Resources/Info.plist "$contents/Info.plist"
install -m 644 Resources/AppIcon.icns Resources/Locales.json "$contents/Resources/"

printf '正在构建 %s %s（Apple 芯片，macOS %s）\n' "$name" "$version" "$minimum"
xcrun --sdk macosx swiftc -swift-version 5 -target "arm64-apple-macos$minimum" \
    -O -whole-module-optimization -parse-as-library -module-name "$binary" \
    -module-cache-path "${SWIFT_MODULECACHE_PATH:-$work/ModuleCache}" Sources/*.swift -o "$contents/MacOS/$binary"

codesign --force --sign "$identity" --options runtime --timestamp=none \
    --entitlements Resources/Entitlements.plist "$app"
codesign --verify --deep --strict --verbose=2 "$app"

# 在暂存目录打包并重新展开验证，避免把编译或签名失败的文件放进交付目录。
ditto -c -k --keepParent --norsrc --noextattr --noqtn "$app" "$work/$archive"
ditto -x -k "$work/$archive" "$work/unpacked"
codesign --verify --deep --strict --verbose=2 "$work/unpacked/$name.app"
cmp "$contents/MacOS/$binary" "$work/unpacked/$name.app/Contents/MacOS/$binary"
(
    cd "$work"
    shasum -a 256 "$archive" > "$archive.sha256"
    shasum -a 256 -c "$archive.sha256"
)

if [[ -e "$destination" || -L "$destination" ]]; then
    if [[ -L "$destination" || "$(plutil -extract CFBundleIdentifier raw "$destination/Contents/Info.plist")" != "$identifier" ]]; then
        printf '发现其他同名文件，已保留原文件 %s\n' "$destination" >&2
        exit 1
    fi
    mv "$destination" "$work/previous.app"
fi
mv "$app" "$destination"
mv -f "$work/$archive" "$work/$archive.sha256" "$output/"
printf '已生成 %s 和 %s\n' "$destination" "$output/$archive"
cat "$output/$archive.sha256"
if [[ "$identity" == "-" ]]; then
    printf '已使用本地临时签名。对外分发前请使用 Developer ID 签名并完成公证。\n'
else
    printf '已完成离线签名。本次未申请网络时间戳和公证。\n'
fi
