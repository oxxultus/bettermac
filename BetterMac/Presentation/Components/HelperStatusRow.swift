import SwiftUI

struct ControlNotice: View {
    @ObservedObject var model: AppModel
    let battery: Bool
    var showUnavailable: Bool

    var body: some View {
        let requested = battery ? model.batteryFeatureRequested : model.fanFeatureRequested
        let state = battery ? model.batteryHelperState : model.fanHelperState
        let approval = state == .requiresApproval || model.waitingForHelperApproval.contains(battery ? .battery : .fan)
        let update = battery ? model.batteryHelperUpdateAvailable : model.fanHelperUpdateAvailable
        let unavailable = state != .enabled || (battery ? !model.batteryHelperResponsive : !model.fanHelperResponsive)
        let monitoring = requested && !model.unsupportedFeatures.contains(battery ? .battery : .turbine) && !model.helperBusy
        if monitoring && (approval || update || showUnavailable && unavailable) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                Text(approval ? "BetterMac의 백그라운드 실행을 허용하세요."
                     : update ? "이 기능을 사용하려면 업데이트가 필요합니다."
                     : "제어 상태를 확인할 수 없습니다. 앱 관리에서 연결을 확인하세요.")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if approval {
                    Button("시스템 설정에서 승인") { model.services.environment.openApprovalSettings() }
                } else {
                    Button("설정 열기") { model.selectedFeature = .appSettings }
                }
            }
            .padding(12)
            .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

struct HelperStatusRow: View {
    @ObservedObject var model: AppModel
    let battery: Bool
    @State private var confirmingRemoval = false

    private var name: String { battery ? "배터리 헬퍼" : "팬 헬퍼" }
    private var installed: Bool { (battery ? model.batteryHelperState : model.fanHelperState) == .enabled }
    private var waiting: Bool { model.waitingForHelperApproval.contains(battery ? .battery : .fan) }
    private var update: Bool { battery ? model.batteryHelperUpdateAvailable : model.fanHelperUpdateAvailable }
    private var responsive: Bool { battery ? model.batteryHelperResponsive : model.fanHelperResponsive }
    private var supported: Bool { !model.unsupportedFeatures.contains(battery ? .battery : .turbine) }
    private var monitoring: Bool { supported && (battery || model.fanFeatureRequested) }
    private var busy: Bool {
        model.batteryHelperUpdateInProgress || model.fanHelperUpdateInProgress
            || (battery ? model.batteryFeatureTransitioning : model.fanControlsBusy)
    }
    private var status: String {
        if waiting { return "내장 헬퍼 승인 필요" }
        if !supported { return installed ? "설치됨 · 이 Mac에서는 사용 안 함" : "설치 불필요" }
        if !model.services.environment.hasTeam { return "헬퍼를 사용하려면 팀 서명이 필요합니다" }
        if (battery ? model.batteryHelperState : model.fanHelperState) == .requiresApproval { return "승인 필요" }
        if !installed { return "설치 필요" }
        if battery && update && !model.lidTimerSupported && !model.batteryPolicyNeedsUpdate { return "덮개 잠자기 방지용 업데이트" }
        if update { return "업데이트 필요" }
        if !monitoring { return "설치됨 · 모니터링 꺼짐" }
        if !responsive { return "응답 확인 필요" }
        if battery && !model.batteryHelperControlAvailable { return "연결됨 · 직접 제어 불가" }
        return "연결됨"
    }

    var body: some View {
        HStack(spacing: 10) {
            let ready = installed && !update && responsive && (!battery || model.batteryHelperControlAvailable)
            Image(systemName: ready ? "checkmark.shield.fill" : "shield.lefthalf.filled")
                .foregroundStyle(!monitoring && installed && !update ? Color.secondary : ready ? .green : .orange)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { summary }
                VStack(alignment: .leading, spacing: 2) { summary }
            }
            Spacer(minLength: 4)
            if waiting || (battery ? model.batteryHelperState : model.fanHelperState) == .requiresApproval {
                Button("승인하기") { model.services.environment.openApprovalSettings() }
            } else if !installed && supported && model.services.environment.hasTeam {
                Button("내장 헬퍼 연결") { battery ? model.installBatteryHelper() : model.installFanHelper() }
                    .buttonStyle(.borderedProminent)
            } else if installed && model.services.environment.hasTeam {
                if supported && (update || (monitoring && !responsive)) {
                    Button(update ? "업데이트" : "재설치") { reinstall() }
                        .buttonStyle(.borderedProminent)
                }
                Menu("관리") {
                    if supported {
                        Button("재설치…") { reinstall() }
                        Divider()
                    }
                    Button("제거…", role: .destructive) { confirmingRemoval = true }
                }
                .fixedSize()
                .accessibilityLabel("\(name) 관리")
            }
        }
        .disabled(busy)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .confirmationDialog("\(name)를 제거할까요?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("제거", role: .destructive) {
                battery ? model.uninstallBatteryHelper() : model.uninstallFanHelper()
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text(battery ? "기본 충전 상태로 복구하고 볼트를 끕니다. 충전 설정은 보관합니다."
                         : "팬을 자동 제어로 복구하고 터빈을 끕니다. 프리셋은 보관합니다.")
        }
    }

    @ViewBuilder private var summary: some View {
        Text(name).font(.callout.weight(.medium))
        Text(status).font(.callout).foregroundStyle(.secondary)
    }

    private func reinstall() {
        battery ? model.reinstallBatteryHelper() : model.reinstallFanHelper()
    }
}
