#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d -t lingowave-tests)"
trap 'rm -rf "$work"' EXIT
cache="$work/cache"
if [ -n "${SWIFT_MODULECACHE_PATH:-}" ]; then cache="$SWIFT_MODULECACHE_PATH"; fi
cp Resources/Locales.json "$work/"
compile_run() {
    local variant="$1"
    shift
    echo "▶ $variant"
    xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos26.0 -parse-as-library \
        -warnings-as-errors -module-cache-path "$cache" -D"$variant" "$@" -o "$work/$variant"
    "$work/$variant"
}
base=(Sources/Domain.swift Sources/TranslationProvider.swift Sources/RecordTitle.swift Sources/Capture.swift Sources/Recognition.swift Sources/LiveModel.swift Sources/LocalVault.swift Sources/Floating.swift)
compile_run DOMAIN_TESTS Sources/Domain.swift Tests/DomainTests.swift
compile_run TITLE_TESTS Sources/Domain.swift Sources/RecordTitle.swift Tests/TitleTests.swift
compile_run CAPTURE_TESTS Sources/Domain.swift Sources/Capture.swift Tests/CaptureTests.swift
compile_run RECOGNITION_TESTS Sources/Domain.swift Sources/Recognition.swift Tests/RecognitionTests.swift
compile_run VAULT_TESTS Sources/LocalVault.swift Tests/VaultTests.swift
compile_run LIFECYCLE_TESTS "${base[@]}" Tests/LifecycleTests.swift
compile_run PLACEMENT_TESTS "${base[@]}" Tests/PlacementTests.swift
compile_run WINDOW_TESTS Sources/*.swift Tests/WindowTests.swift
if [[ "$*" == *"--probe"* ]]; then
    compile_run DEVICE_PROBE Sources/Domain.swift Sources/TranslationProvider.swift Sources/Recognition.swift Tests/DeviceProbe.swift
fi
python3 Windows/launcher/build.py
python3 Windows/launcher/test.py
node --test Windows/tests/*.test.cjs
if [[ "$*" == *"--dom"* ]]; then
    node --test Windows/tests/flow.cjs
fi
