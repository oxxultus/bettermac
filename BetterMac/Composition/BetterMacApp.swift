import AppKit
import Combine
import SwiftUI
import WidgetKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notch: NotchController?
    private var dockPolicy: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel.shared
        let look = MacLook.shared
        look.applyAppearance()
        look.applyIcon()
        notch = NotchController(model: model, look: look)
        // Keep a way back into the app when the notch is off or setup is incomplete.
        dockPolicy = Publishers.CombineLatest3(model.$hideDockIcon, look.$notch, model.$needsSetup)
            .map { hide, enabled, setup in hide && enabled && !setup }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { hidden in
                let policy: NSApplication.ActivationPolicy = hidden ? .accessory : .regular
                if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
            }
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

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let model = AppModel.shared
        model.openFeature(model.selectedFeature)
        return false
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
                .onOpenURL { url in
                    guard let kind = WidgetState.Kind(url: url),
                          let feature = Feature(rawValue: kind.rawValue) else { return }
                    model.selectFeature(feature)
                }
        }
        .defaultSize(width: 1024, height: 758)
        .onChange(of: model.windowRequest) { _, _ in openWindow(id: "settings") }
    }
}
