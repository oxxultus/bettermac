import SwiftUI

struct AppUpdateButton: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var updates = AppUpdates.shared
    var compact = true

    private var symbol: String {
        if updates.version != nil { return "arrow.down.circle.fill" }
        switch updates.phase {
        case .current: return "checkmark.circle"
        case .failed: return "exclamationmark.triangle"
        default: return "arrow.triangle.2.circlepath"
        }
    }

    var body: some View {
        let blocked = model.helperBatchStage != nil || model.batteryHelperUpdateInProgress || model.fanHelperUpdateInProgress || model.fanFeatureTransitioning || model.batteryFeatureTransitioning
        let title = updates.version == nil ? "업데이트 확인" : "다운로드"
        let help = blocked ? "헬퍼 작업을 마친 후 업데이트할 수 있습니다." :
            (updates.phase == .idle && updates.version == nil ? "GitHub에서 업데이트 확인" : updates.message)
        Button(action: updates.performAction) {
            HStack(spacing: 5) {
                if updates.busy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: compact ? 15 : 13, weight: .medium))
                        .foregroundStyle(updates.version == nil ? Color.secondary : Color.accentColor)
                }
                if !compact { Text(updates.busy ? "진행 중" : title) }
            }
            .frame(minWidth: compact ? 24 : nil, minHeight: compact ? 26 : nil)
            .contentShape(Rectangle())
        }
        .disabled(blocked || !updates.canCheck || updates.busy)
        .help(help)
        .accessibilityLabel(updates.busy ? updates.message : (updates.version.map { "BetterMac \($0) 다운로드" } ?? title))
        .accessibilityHint(help)
    }
}
