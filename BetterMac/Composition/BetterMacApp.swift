import AppKit
import SwiftUI
import WidgetKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = AppUpdates.shared
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            AppModel.shared.manageHelpers(.setup, automatic: true)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        AppModel.shared.resumeHelperSetupIfNeeded()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppModel.shared.helperBatchStage == nil ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? WidgetState.save(nil)
        WidgetCenter.shared.reloadAllTimelines()
        MacDisplays.restoreSoftwareDisplayDimming()
        try? MacSleep.setPreventSleep(false)
    }
}

@main
struct BetterMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("BetterMac", id: "settings") {
            SettingsView()
                .environmentObject(model)
                .frame(minWidth: 700, minHeight: 560)
                .onAppear { model.setMenuBarOnly(model.menuBarOnly) }
                .onOpenURL { url in
                    guard let kind = WidgetState.Kind(url: url),
                          let feature = Feature(rawValue: kind.rawValue) else { return }
                    model.selectedFeature = model.isFeatureEnabled(feature) ? feature : .appSettings
                }
        }
        .defaultSize(width: 960, height: 640)

        MenuBarExtra {
            MenuBarView()
                .environmentObject(model)
        } label: {
            FeatureStatusIcon(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct FeatureStatusIcon: View {
    @ObservedObject var model: AppModel

    private var states: [Bool] {
        [model.isFeatureEnabled(.battery) && model.batteryFeatureRequested,
         model.isFeatureEnabled(.turbine) && model.fanFeatureRequested
            && (model.fanCurveEnabled || model.fanManualModes.values.contains(true)),
         model.displayFeatureEnabled,
         model.isFeatureEnabled(.caffeine) && model.preventSleep]
    }

    private var statusDescription: String {
        let summary = zip(["볼트", "터빈 수동 제어", "프리즘", "졸피뎀"], states)
            .map { "\($0.0) \($0.1 ? "켜짐" : "꺼짐")" }.joined(separator: ", ")
        guard states[0], model.batteryPowerState != .unknown else { return summary }
        return "배터리 \(model.batteryLevel)% · \(model.batteryPowerStatus), " + summary
    }

    private static let icons = (0..<16).map { mask in
        let image = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in
            NSColor.black.set()
            // Each row pairs a long switch and a short indicator. Preserve
            // the four feature states in a template image for the system bar.
            for index in 0..<4 {
                let isSwitch = index == 0 || index == 3
                let x: CGFloat = [0.5, 13.5, 0.5, 8.5][index]
                let bounds = NSRect(x: x, y: index < 2 ? 11.25 : 2.75, width: isSwitch ? 11 : 6, height: 6)
                let path = NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3)
                if mask & (1 << index) != 0 {
                    path.fill()
                } else {
                    let inset = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.65, dy: 0.65), xRadius: 2.35, yRadius: 2.35)
                    inset.lineWidth = 1.3
                    inset.stroke()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    var body: some View {
        let mask = states.enumerated().reduce(0) { $1.element ? $0 | (1 << $1.offset) : $0 }
        Image(nsImage: Self.icons[mask])
            .accessibilityLabel("BetterMac, \(statusDescription)")
            .help(statusDescription)
    }
}
