import SwiftUI

struct PageHeader: View {
    @EnvironmentObject private var model: AppModel
    let feature: Feature

    var subtitle: String {
        switch feature {
        case .overview: "항목을 선택하면 세부 설정이 열립니다."
        case .battery: "배터리 충전 및 보호를 관리합니다."
        case .display: "디스플레이 출력 및 밝기를 관리합니다."
        case .turbine:
            model.unsupportedFeatures.contains(.turbine)
                ? "이 Mac에는 제어 가능한 팬이 없습니다."
                : "온도 센서와 팬 속도를 안전 범위 안에서 관리합니다."
        case .network: "현재 연결 상태와 무선 기능을 확인합니다."
        case .caffeine: "원하는 시간 동안 Mac이 잠자기에 들지 않도록 합니다."
        case .appSettings: "사용할 기능과 메뉴 막대, 앱 실행 방식을 설정합니다."
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: feature.symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 44, height: 44)
                .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(feature.title)
                    .font(.title2.weight(.semibold))
                Text(subtitle)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if feature.canDisable {
                FeatureSwitch(feature: feature)
            }
        }
    }
}

struct FeatureLoadingState: View {
    let feature: Feature
    let isDisabling: Bool

    var body: some View {
        ContentUnavailableView {
            Label(isDisabling ? "\(feature.title) 기능을 끄고 있습니다" : "\(feature.title) 기능을 준비하고 있습니다", systemImage: feature.symbol)
        } description: {
            Text(feature == .battery
                 ? (isDisabling ? "충전 제한과 어댑터 차단을 해제하고 기본 충전 상태로 복구하는 동안 기다려 주세요." : "저장된 설정을 전달하고 실제 충전 상태를 확인합니다. 설정 전달 후 최대 30초 뒤에는 배터리 개요에서 확인을 계속합니다.")
                 : (isDisabling ? "진행 중인 팬 명령을 마치고 macOS 자동 제어가 안정화될 때까지 기다려 주세요." : "팬 상태와 제어 모드를 다시 동기화하는 동안 잠시 기다려 주세요."))
        } actions: {
            ProgressView()
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, minHeight: 420)
    }
}
