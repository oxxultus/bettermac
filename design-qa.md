# Design QA

## In-app updates

Capture the installed BetterMac PID before selecting Install and Relaunch. After the click, wait for `bash scripts/verify-relaunch.sh <previous-pid> <expected-version>` to succeed before accessing the new window. If verification fails, inspect the update log first.

On 0.4.1 → 0.4.2 and 0.4.2 → 0.4.3, inspecting the old window during termination triggered a second open request from UI automation. Finder displayed error −600 even though Sparkle launched the new version successfully. The script only reads the process list, version and signature.

## Reference

- Six user-provided macOS utility screenshots covering battery protection, sailing range, automatic discharge, calibration, and network status.

## Implementation review

- Native SwiftUI `Form` hierarchy and system controls preserve the existing BetterMac visual language.
- Battery controls are grouped by charging, temperature, range, calibration, and live health status.
- Display modes expose real resolution and HiDPI variants; HDR and DDC limitations are labeled rather than represented by non-functional controls.
- Network separates Wi-Fi, wired link, and explicit on-demand internet speed measurement.
- Audio exposes actual output-device selection, volume, and mute state.

## 0.2.1 (4) · 2026-12-14

- Both the installed app and a Debug build of `33867e0` reported 0.2.0 (3). Only the installed app exposed `BatteryHistoryPlot`, `AppModel.isPolling` and cached `FeatureStatusIcon.icons` symbols. The repository used Swift Charts for battery history. The exact installed source revision is unknown.
- Rendered the SwiftUI views offscreen with fixture data, an isolated preferences domain and no hardware initialization. Checked light and dark modes, narrow layouts, compact and mixed card widths, a single card, hidden charging controls, long speed results and muted output.
- Verified menu layout and persistence, existing battery and fan checks, Debug and Release builds, embedded source IDs and code signatures. Physical device changes and live drag gestures remain unverified.

## Earlier verification

- Xcode build: passed.
- Runtime launch and process logs: passed; no crash observed.
- Automated visual capture: blocked. The native automation bridge cannot attach to this `LSUIElement` menu-bar-only app, although the app remains running.
