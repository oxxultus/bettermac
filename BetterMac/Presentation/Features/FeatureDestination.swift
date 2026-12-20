import SwiftUI

extension Feature {
    @MainActor
    @ViewBuilder
    func content(model: AppModel) -> some View {
        switch self {
        case .overview: OverviewView()
        case .battery: BatteryView()
        case .display: DisplayView()
        case .turbine: TurbineView()
        case .network: NetworkView()
        case .caffeine: CaffeineView()
        case .conversion: ConversionView(photos: model.photos)
        case .appearance: AppearanceView()
        case .appSettings: AppSettingsView()
        }
    }
}
