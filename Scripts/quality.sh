#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/acceptance
work="$(mktemp -d -t lingowave-quality)"
trap 'rm -rf "$work"' EXIT
compile_probe() {
    xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos26.0 -parse-as-library \
        -warnings-as-errors -module-cache-path "${SWIFT_MODULECACHE_PATH:-.build/cache}" -DDEVICE_PROBE \
        Sources/Domain.swift Sources/TranslationProvider.swift Sources/Recognition.swift Tests/DeviceProbe.swift "$@"
}
if [[ "${1:-}" == "--app" ]]; then
    out=".build/acceptance/LingoWaveQA.app"
    mkdir -p "$out/Contents/MacOS"
    compile_probe -DQUALITY_APP Tests/QualityApp.swift -o "$out/Contents/MacOS/LingoWaveQA"
    cat > "$out/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>app.lingowave.quality</string>
<key>CFBundleExecutable</key><string>LingoWaveQA</string>
<key>CFBundleName</key><string>LingoWaveQA</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>CFBundleVersion</key><string>200</string>
</dict></plist>
PLIST
    codesign --force --sign - --options runtime --timestamp=none "$out"
    codesign --verify --strict "$out"
    echo "验收应用已生成，请打开 $out 并核对结果。仅构建不代表通过。"
    exit 0
fi
{
    compile_probe -o "$work/DeviceProbe"
    "$work/DeviceProbe" --strict
} 2>&1 | tee .build/acceptance/quality.log
