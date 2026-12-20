import SwiftUI

extension Feature {
    @MainActor
    @ViewBuilder
    var content: some View {
        switch self {
        case .overview: OverviewView()
        case .battery: BatteryView()
        case .display: DisplayView()
        case .turbine: TurbineView()
        case .network: NetworkView()
        case .caffeine: CaffeineView()
        case .appSettings: AppSettingsView()
        }
    }
}
