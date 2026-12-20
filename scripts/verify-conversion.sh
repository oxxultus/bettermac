#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcrun swiftc -D FILE_TOOL_TESTS -target arm64-apple-macos14.0 -module-cache-path .build/swift-module-cache \
    -Xcc "-fmodule-map-file=$PWD/.build/Build/Intermediates.noindex/GeneratedModuleMaps/libwebp.modulemap" \
    .build/Build/Products/Debug/libwebp.o BetterMac/Adapters/Conversion/*.swift \
    BetterMac/Presentation/Features/Conversion/State/FileConversion.swift Tests/PhotoConversionTests.swift -o .build/checks/photo-tests
.build/checks/photo-tests
