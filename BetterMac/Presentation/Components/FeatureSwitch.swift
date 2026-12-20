import SwiftUI

struct FeatureSwitch: View {
    @EnvironmentObject private var model: AppModel
    let feature: Feature

    var body: some View {
        HStack(spacing: 8) {
            if model.isTransitioning(feature) {
                let disabling = feature == .battery ? model.batteryFeatureDisabling : model.fanFeatureDisabling
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text(disabling ? "복구 중" : "준비 중").font(.caption).foregroundStyle(.secondary)
            }
            Toggle("\(feature.title) 기능 사용", isOn: Binding(
                get: { model.isFeatureEnabled(feature) },
                set: { model.setFeatureEnabled(feature, enabled: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .disabled(!model.canChangeFeature(feature))
            .help("\(feature.title) 기능 켜기 또는 끄기")
        }
    }
}
