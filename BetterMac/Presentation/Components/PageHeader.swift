import SwiftUI

struct PageHeader: View {
    @EnvironmentObject private var model: AppModel
    let feature: Feature

    var body: some View {
        HStack {
            Text(feature.title).font(.system(size: 23, weight: .bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            if feature.canDisable { FeatureSwitch(feature: feature) }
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
