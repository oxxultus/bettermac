#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-architecture.sh
swift test --package-path Modules --scratch-path "$PWD/.build/modules"
bash scripts/build-core.sh test
mkdir -p .build/checks .build/swift-module-cache
xcrun swiftc -module-cache-path .build/swift-module-cache \
  BetterMac/Adapters/Display/DisplayModes.swift BetterMac/Adapters/Display/NativeHiDPI.swift Tests/DisplayModesTests.swift -o .build/checks/display-tests
.build/checks/display-tests
xcrun swiftc -module-cache-path .build/swift-module-cache \
  BetterMac/Presentation/Features/Feature.swift BetterMac/Presentation/Notch/QuickAccess.swift \
  BetterMac/Adapters/Preferences/{StoredSettings,SetupPreferences}.swift BetterMac/Adapters/Hardware/MacHardware.swift Tests/QuickAccessTests.swift \
  -o .build/checks/quick-access-tests
.build/checks/quick-access-tests
xcrun swiftc -module-cache-path .build/swift-module-cache -target arm64-apple-macos14.0 \
  BetterMac/Presentation/Notch/NotchReveal.swift BetterMac/Presentation/Notch/NotchMotion.swift Tests/NotchRevealTests.swift -o .build/checks/notch-reveal-tests
.build/checks/notch-reveal-tests
xcrun swiftc -module-cache-path .build/swift-module-cache \
  Modules/Sources/BetterMacDomain/Battery/BatteryLimitObservation.swift Tests/BatteryLimitObservationTests.swift \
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
  Modules/Sources/BetterMacDomain/Battery/BatteryLimitObservation.swift Shared/WidgetState.swift Tests/WidgetTests.swift -o .build/checks/widget-tests
.build/checks/widget-tests
xcrun swiftc -module-cache-path .build/swift-module-cache Modules/Sources/BetterMacDomain/Helpers/HelperPlan.swift Tests/HelperPlanTests.swift -o .build/checks/helper-plan-tests
.build/checks/helper-plan-tests
bash Tests/HelperMaintenanceTests.sh
for configuration in Debug Release; do
  xcodebuild -project BetterMac.xcodeproj -scheme BetterMac \
    -configuration "$configuration" -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath .build build -quiet
  if [[ $configuration == Debug ]]; then bash scripts/verify-conversion.sh; fi
  bundle=".build/Build/Products/$configuration/BetterMac.app/Contents"
  test -x "$bundle/Helpers/BetterMacFiles"
  grep -q "rhwp 0.9.3" "$bundle/Resources/BetterMacFiles-LICENSE.txt"
  diff -u <(bash scripts/build-info.sh) "$bundle/Resources/BetterMacBuild.txt"
  for document in privacy.html terms.html legal.css; do
    cmp "docs/$document" "$bundle/Resources/$document"
  done
  for pair in battery-helper-v5:Battery fan-helper-v11:Fan; do
    label="com.bettermac.${pair%:*}"
    for suffix in "" .bundled; do
      plist="$bundle/Library/LaunchDaemons/$label$suffix.plist"
      program=$(plutil -extract BundleProgram raw -o - "$plist")
      test "$program" = "Contents/Library/LaunchServices/BetterMac${pair#*:}Helper"
      test -x "${bundle%/Contents}/$program"
      test "$(plutil -extract Label raw -o - "$plist")" = "$label$suffix"
      plutil -extract MachServices xml1 -o - "$plist" | grep -Fq "<key>$label$suffix</key>"
      if [[ -n "$suffix" ]]; then
        test "$(plutil -extract EnvironmentVariables.BETTERMAC_BUNDLED raw -o - "$plist")" = 1
      fi
      if plutil -extract ProgramArguments xml1 -o - "$plist" >/dev/null 2>&1; then exit 1; fi
    done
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
