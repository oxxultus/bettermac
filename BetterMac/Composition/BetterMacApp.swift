import AppKit
import SwiftUI
import WidgetKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notch: NotchController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel.shared
        let look = MacLook.shared
        look.applyAppearance()
        look.applyIcon()
        notch = NotchController(model: model, look: look)
        _ = AppUpdates.shared
        if model.needsSetup {
            model.openFeature(.overview)
            return
        }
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
    @ObservedObject private var look = MacLook.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("BetterMac", id: "settings") {
            Group {
                if model.needsSetup {
                    ScrollView { SetupGuide().frame(maxWidth: .infinity) }
                } else { SettingsView() }
            }
                .preferredColorScheme(look.mode.scheme).tint(look.tint).accentColor(look.tint)
                .environmentObject(model)
                .frame(minWidth: 700, minHeight: 560)
                .onAppear { model.setMenuBarOnly(model.menuBarOnly) }
                .onOpenURL { url in
                    guard let kind = WidgetState.Kind(url: url),
                          let feature = Feature(rawValue: kind.rawValue) else { return }
                    model.selectFeature(feature)
                }
        }
        .defaultSize(width: 1024, height: 758)
        .onChange(of: model.windowRequest) { _, _ in openWindow(id: "settings") }

        MenuBarExtra {
            MenuBarView()
                .preferredColorScheme(look.mode.scheme).tint(look.tint).accentColor(look.tint)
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

    var body: some View {
        HStack(spacing: 5) {
            if states[0], model.batteryPowerState != .unknown {
                Image(systemName: "battery.75percent").symbolRenderingMode(.palette)
                    .foregroundStyle(model.batteryPowerState.color)
                Text("\(model.batteryLevel)%").monospacedDigit().foregroundStyle(model.batteryPowerState.color)
            }
            if model.isFeatureEnabled(.turbine) { Image(systemName: "fan") }
            if model.preventSleep { Image(systemName: "cup.and.saucer.fill") }
            if (!states[0] || model.batteryPowerState == .unknown) && !model.isFeatureEnabled(.turbine) && !model.preventSleep {
                Image(systemName: "macbook")
            }
        }.accessibilityLabel("BetterMac, \(statusDescription)").help(statusDescription)
    }
}
