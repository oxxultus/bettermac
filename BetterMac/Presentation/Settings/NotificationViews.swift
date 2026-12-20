import SwiftUI

struct HelperProgressView: View {
    let title: String
    let symbol: String
    let stage: String

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 64, height: 64)
                Image(systemName: symbol)
                    .font(.system(size: 29, weight: .medium))
                    .foregroundStyle(.tint)
            }

            VStack(spacing: 7) {
                Text(title)
                    .font(.title3.weight(.semibold))
                Text(stage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ProgressView()
                .controlSize(.large)

            Text("관리자 승인 창이 열려 있다면 암호를 입력해 주세요.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(width: 390, height: 290)
    }
}

struct InAppNotificationBanner: View {
    let notification: AppNotification
    let dismiss: () -> Void

    private var color: Color {
        switch notification.kind {
        case .success: .green
        case .warning: .orange
        case .error: .red
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: notification.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 42, height: 42)
                .background(color.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(notification.title)
                    .font(.headline)
                Text(notification.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("알림 닫기")
        }
        .frame(width: 440, alignment: .leading)
        .padding(18)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.2), radius: 24, y: 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isModal)
    }
}

struct NotificationCenterView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("알림").font(.title3.weight(.semibold))
                Spacer()
                Button("모두 지우기") { model.clearNotifications() }
                    .disabled(model.notifications.isEmpty)
                Button("닫기") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)
            Divider()
            Group {
                if model.notifications.isEmpty {
                    ContentUnavailableView("알림 없음", systemImage: "bell.slash", description: Text("기능 상태와 작업 결과가 여기에 표시됩니다."))
                } else {
                    List(model.notifications) { notification in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: notification.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(notification.kind == .success ? Color.green : notification.kind == .warning ? Color.orange : Color.red)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(notification.title).fontWeight(.medium)
                                Text(notification.message).foregroundStyle(.secondary)
                                Text(notification.date, style: .time).font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 520, height: 480)
    }
}
