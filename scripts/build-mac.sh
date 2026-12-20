#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" != 1 ]]; then
    echo "Apple Silicon Mac이 필요합니다." >&2
    exit 1
fi
if ! xcrun --find xcodebuild >/dev/null 2>&1 || ! xcodebuild -version >/dev/null 2>&1; then
    echo "Xcode를 설치하고 Xcode 설정에서 Command Line Tools를 선택하세요." >&2
    exit 1
fi
xcodebuild -project BetterMac.xcodeproj -scheme BetterMac -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath .build \
    ARCHS=arm64 CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES build -quiet
app=".build/Build/Products/Release/BetterMac.app"
# Don't let Xcode's ad-hoc extension shadow the installed, team-signed widget.
if [[ -d /Applications/BetterMac.app/Contents/PlugIns/BetterMacWidget.appex ]]; then
    pluginkit -r "$PWD/$app/Contents/PlugIns/BetterMacWidget.appex"
fi
for binary in MacOS/BetterMac Helpers/BetterMacFiles PlugIns/BetterMacWidget.appex/Contents/MacOS/BetterMacWidget Library/LaunchServices/BetterMac{Battery,Fan}Helper; do
    lipo "$app/Contents/$binary" -verify_arch arm64
done
codesign --verify --deep --strict "$app"
echo "$app"
