import Foundation

@main
struct MenuBarConfigurationTests {
    static func main() {
        let suite = "BetterMac.LayoutTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        precondition(SetupPreferences.needsSetup(defaults))
        _ = MenuBarItem.load(from: defaults)
        precondition(SetupPreferences.needsSetup(defaults)) // Quitting mid-tutorial must not count as completion.
        SetupPreferences.finish(defaults)
        precondition(!SetupPreferences.needsSetup(defaults))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: "MenuBarNetworkSpeedAddedV1")
        precondition(!SetupPreferences.needsSetup(defaults)) // Existing users skip the guide.
        defaults.removePersistentDomain(forName: suite)

        var quick = QuickAccess(defaults: defaults)
        precondition(quick.visible == Feature.configurable)
        quick.hidden.insert(.battery)
        quick.move(.conversion, by: -1, among: quick.order)
        quick.save(to: defaults)
        let restored = QuickAccess(defaults: defaults)
        precondition(restored == quick && restored.visible.last == .network && !restored.visible.contains(.battery))
        precondition(defaults.object(forKey: "DisabledFeatures") == nil && defaults.object(forKey: "MenuBarItems") == nil)
        let narrow = NotchGrid(features: Feature.configurable, screenWidth: 640)
        precondition(narrow.rows == 2 && narrow.columns == 3 && narrow.width <= 640)
        precondition(NotchGrid(features: Feature.configurable, screenWidth: 1440).columns == 6)
        precondition(NotchGrid(features: [], screenWidth: 640).rows == 1)
        defaults.removePersistentDomain(forName: suite)

        let desktop = MacHardware(hasInternalBattery: false, productName: "Mac mini")
        let air = MacHardware(hasInternalBattery: true, productName: "MacBook Air (13-inch)")
        let unknown = MacHardware(hasInternalBattery: true, productName: nil)
        precondition(desktop.unavailable == [.battery] && air.unavailable == [.turbine])
        precondition(unknown.unavailable.isEmpty)
        precondition(!MacHardware.isInternalBattery(["Type": "UPS", "Transport Type": "Internal"]))
        precondition(MacHardware.isInternalBattery(["Type": "InternalBattery"]))
        let layout: [MenuBarItem] = [.turbine, .zolpidem, .chargeLimit]
        precondition(layout.visible(disabled: desktop.unavailable, showChargeLimit: true) == [.turbine, .zolpidem])
        precondition(layout.visible(disabled: air.unavailable.union([.caffeine]), showChargeLimit: true) == [.chargeLimit])
        precondition(layout.visible(disabled: unknown.unavailable, showChargeLimit: true) == layout)

        // Settings and Overview are permanent, including when migrating legacy preferences.
        defaults.set(false, forKey: "DisplayFeatureEnabled")
        precondition(storedDisabledFeatures(from: defaults) == [.display])
        defaults.set(["battery", "network", "unknown", "overview", "appSettings"], forKey: "DisabledFeatures")
        let hidden = storedDisabledFeatures(from: defaults).union(air.unavailable)
        precondition(Feature.sidebar(excluding: hidden) == [.overview, .caffeine, .display, .conversion])
        precondition(Feature.network.destination(excluding: hidden) == .appSettings)
        precondition(Feature.display.destination(excluding: hidden) == .display)
        precondition(Feature.appearance.destination(excluding: hidden) == .appearance)
        precondition(!Feature.configurable.contains(.appearance))
        let allOff = Set(Feature.configurable)
        precondition(Feature.sidebar(excluding: allOff) == [.overview])
        precondition(Feature.appSettings.destination(excluding: allOff) == .appSettings)
        precondition(MenuBarItem.allCases.visible(disabled: allOff, showChargeLimit: true).isEmpty)
        defaults.set([String](), forKey: "DisabledFeatures")
        precondition(storedDisabledFeatures(from: defaults).isEmpty)

        let original = MenuBarItem.load(from: defaults)
        precondition(original == MenuBarItem.allCases.filter { $0 != .conversion })
        let withPhotos = original + [.conversion]
        precondition(withPhotos.visible(disabled: [.conversion], showChargeLimit: true) == original)
        precondition(MenuBarItem.conversion.width(in: [:]) == 1 && MenuBarItem.conversion.width(in: ["conversion": 2]) == 2)
        defaults.set(["volume", "unknown", "brightness", "volume"], forKey: "MenuBarItems")
        precondition(MenuBarItem.load(from: defaults) == [.brightness])
        precondition(defaults.stringArray(forKey: "MenuBarItems") == ["brightness"])

        defaults.removePersistentDomain(forName: suite)
        defaults.set(["volume"], forKey: "MenuBarItems")
        precondition(MenuBarItem.load(from: defaults) == [.networkSpeed, .turbine])
        defaults.set(["volume"], forKey: "MenuBarItems")
        precondition(MenuBarItem.load(from: defaults) == [.zolpidem])

        var items: [MenuBarItem] = [.chargeLimit, .brightness, .turbine, .zolpidem]
        let visible = items.visible(disabled: [.turbine], showChargeLimit: false)
        precondition(visible == [.brightness, .zolpidem])
        items.move(.brightness, by: -1, among: visible)
        precondition(items.first == .chargeLimit)
        items.move(.zolpidem, by: -1, among: visible)
        precondition(items.visible(disabled: [], showChargeLimit: true) == [.chargeLimit, .zolpidem, .turbine, .brightness])
        defaults.set(items.map(\.rawValue), forKey: "MenuBarItems")
        defaults.set(["brightness": 2, "turbine": 1, "volume": 0], forKey: "MenuBarCardWidths")
        let widths = MenuBarItem.loadWidths(from: defaults)
        precondition(widths["volume"] == nil && widths["brightness"] == 2)
        precondition(MenuBarItem.load(from: defaults).map { $0.width(in: widths) } == [2, 1, 1, 2])

        let grid = SummaryGrid(spans: [2, 2, 1, 1])
        precondition(grid.columns == 3 && grid.rows == 2)
        precondition(grid.cells.map(\.row) == [0, 1, 0, 1])
        precondition(grid.cells.map(\.column) == [0, 0, 2, 2])
        precondition(SummaryGrid(spans: []).rows == 0)
        precondition(SummaryGrid(spans: [1]).columns == 1)
        precondition(SummaryGrid(spans: [2]).columns == 2)
        let wide = SummaryGrid(spans: Array(repeating: 2, count: 6))
        precondition(wide.columns == 2 && wide.rows == 6)
        precondition(wide.cells.allSatisfy { $0.column == 0 && $0.span == 2 })
        print("Menu bar persistence, migration, visibility and packing passed")
    }
}
