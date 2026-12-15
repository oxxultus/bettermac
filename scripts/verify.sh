#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks .build/swift-module-cache
xcrun swiftc -module-cache-path .build/swift-module-cache \
  BetterMac/DisplayModes.swift BetterMac/NativeHiDPI.swift Tests/DisplayModesTests.swift -o .build/checks/display-tests
.build/checks/display-tests
xcrun swiftc -module-cache-path .build/swift-module-cache \
  BetterMac/MenuBarConfiguration.swift BetterMac/MacHardware.swift Tests/MenuBarConfigurationTests.swift \
  -o .build/checks/menu-bar-tests
.build/checks/menu-bar-tests
xcrun swiftc -module-cache-path .build/swift-module-cache \
  BetterMac/BatteryLimitObservation.swift Tests/BatteryLimitObservationTests.swift \
  -o .build/checks/battery-observation-tests
.build/checks/battery-observation-tests
xcrun swiftc -module-cache-path .build/swift-module-cache \
  BetterMacBatteryHelper/BatteryPolicy.swift BetterMacBatteryHelper/SMCController.swift \
  Tests/ClamshellPolicyTests.swift -o .build/checks/battery-tests
.build/checks/battery-tests
xcrun swiftc -module-cache-path .build/swift-module-cache \
  Shared/FanHelperProtocol.swift BetterMacFanHelper/FanSMCValue.swift Tests/FanControlWaitTests.swift \
  -o .build/checks/fan-tests
.build/checks/fan-tests
xcrun swiftc -module-cache-path .build/swift-module-cache \
  Shared/FanHelperProtocol.swift BetterMacFanHelper/FanHelperService.swift Tests/FanHelperServiceTests.swift \
  -o .build/checks/fan-service-tests
.build/checks/fan-service-tests
xcrun swiftc -module-cache-path .build/swift-module-cache \
  BetterMac/BatteryLimitObservation.swift Shared/WidgetState.swift Tests/WidgetTests.swift -o .build/checks/widget-tests
.build/checks/widget-tests
bash Tests/HelperMaintenanceTests.sh
for configuration in Debug Release; do
  xcodebuild -project BetterMac.xcodeproj -scheme BetterMac \
    -configuration "$configuration" -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath .build build -quiet
  bundle=".build/Build/Products/$configuration/BetterMac.app/Contents"
  diff -u <(bash scripts/build-info.sh) "$bundle/Resources/BetterMacBuild.txt"
  for document in privacy.html terms.html legal.css; do
    cmp "docs/$document" "$bundle/Resources/$document"
  done
  widget="$bundle/PlugIns/BetterMacWidget.appex/Contents"
  if [[ -d /Applications/BetterMac.app/Contents/PlugIns/BetterMacWidget.appex ]]; then
    pluginkit -r "$PWD/${widget%/Contents}"
  fi
  test "$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "$widget/Info.plist")" = com.apple.widgetkit-extension
  for target in "$bundle" "$widget"; do
    grep -q WidgetControl "$target/Resources/Metadata.appintents/extract.actionsdata"
  done
  codesign --verify --deep --strict "${bundle%/Contents}"
done
if [[ "$(git rev-parse --show-toplevel 2>/dev/null || true)" == "$PWD" ]]; then
  git diff --check
  git diff --cached --check
fi
