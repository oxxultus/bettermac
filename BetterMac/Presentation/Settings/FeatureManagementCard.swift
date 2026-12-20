import SwiftUI

struct FeatureManagementCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        DashboardCard(title: "기능 관리", symbol: "switch.2", minimumHeight: 0) {
            Text("사용하지 않는 기능은 사이드바, 개요, 노치에서 숨겨집니다. 기존 설정과 빠른 제어 순서는 유지됩니다.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(Feature.configurable) { feature in
                    if feature != Feature.configurable.first { Divider().padding(.leading, 38) }
                    HStack(spacing: 10) {
                        Image(systemName: feature.symbol)
                            .font(.system(size: 16, weight: .medium))
                            .frame(width: 28)
                            .foregroundStyle(model.isFeatureEnabled(feature) ? .primary : .secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(feature.title).font(.body.weight(.medium))
                            Text(description(for: feature)).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        if model.unsupportedFeatures.contains(feature) {
                            Text("이 Mac에서 미지원").font(.callout).foregroundStyle(.secondary)
                        } else {
                            FeatureSwitch(feature: feature)
                        }
                    }
                    .padding(.vertical, 9)
                }
            }
        }
    }

    private func description(for feature: Feature) -> String {
        switch feature {
        case .caffeine: "끄면 잠자기 방지 타이머가 종료됩니다."
        case .battery: "끄면 충전 제한과 자동 방전을 해제하고 macOS에 충전을 맡깁니다."
        case .turbine: "끄면 온도 측정을 멈추고 팬 속도를 자동으로 조절합니다."
        case .display: "끄면 해상도 미리보기와 소프트웨어 밝기 조절이 해제됩니다."
        case .network: "끄면 전송량과 속도 측정이 멈춥니다. Wi-Fi 연결은 유지됩니다."
        case .conversion: "끄면 변환이 취소되고 이미 저장된 사진은 유지됩니다."
        case .overview, .appearance, .appSettings: ""
        }
    }
}
