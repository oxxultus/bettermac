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

private extension AppNotification.Kind {
    var tint: Color {
        switch self {
        case .success: .green
        case .warning: .orange
        case .error: .red
        }
    }

    var symbol: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        }
    }
}

private struct NotificationSymbol: View {
    let kind: AppNotification.Kind
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(kind.tint)
            .frame(width: size, height: size)
            .background(kind.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.31))
            .accessibilityHidden(true)
    }
}

private struct CloseNoticeButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(.primary.opacity(0.06), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct InAppNotificationBanner: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var remaining: CGFloat = 1
    let notification: AppNotification
    let open: () -> Void
    let dismiss: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    NotificationSymbol(kind: notification.kind, size: 38)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Text(notification.title).font(.system(size: 13, weight: .semibold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        Text(notification.message)
                            .font(.body)
                            .foregroundStyle(.primary.opacity(contrast == .increased ? 1 : 0.78))
                            .lineSpacing(2)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("알림에서 전체 내용 보기")
            .accessibilityHint("알림 목록에서 전체 내용을 봅니다.")
            CloseNoticeButton(label: "알림 닫기", action: dismiss)
                .overlay {
                    if !reduceMotion {
                        Circle().trim(from: 0, to: remaining)
                            .stroke(notification.kind.tint.opacity(0.82), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
        }
        .padding(14)
        .frame(maxWidth: 382)
        .background(scheme == .light ? Color.white : Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay { shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.36 : 0.12)) }
        .shadow(color: .black.opacity(scheme == .light ? 0.13 : 0.32), radius: 12, y: 4)
        .onAppear {
            guard !reduceMotion else { return }
            let seconds = max(0, notification.duration + notification.date.timeIntervalSinceNow)
            remaining = seconds / notification.duration
            withAnimation(.linear(duration: seconds)) { remaining = 0 }
        }
    }
}

struct NotificationCenterView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var attentionOnly = false
    let dismiss: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let attention = model.notifications.filter { $0.kind != .success }
        let visible = attentionOnly ? attention : model.notifications
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("알림").font(.title2.weight(.semibold))
                Spacer()
                if !model.notifications.isEmpty {
                    Button("모두 지우기") { model.clearNotifications() }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
                CloseNoticeButton(label: "알림 목록 닫기", action: dismiss)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)
            if !model.notifications.isEmpty {
                Picker("알림 필터", selection: $attentionOnly) {
                    Text("전체 \(model.notifications.count)").tag(false)
                    Text("확인 필요 \(attention.count)").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 16).padding(.bottom, 12)
            }
            Divider()
            if visible.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: attentionOnly ? "checkmark.circle" : "bell")
                        .font(.system(size: 28, weight: .light)).foregroundStyle(.secondary)
                    Text(attentionOnly ? "확인할 항목이 없습니다" : "아직 알림이 없습니다")
                        .font(.headline)
                    Text(attentionOnly ? "오류와 주의가 필요한 알림만 모아 봅니다." : "설정 변경 결과와 오류를 여기에서 확인할 수 있습니다.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { item in
                            NotificationRow(item: item) { model.removeNotification(item.id) }
                            if item.id != visible.last?.id { Divider().padding(.leading, 60) }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(width: 404, height: model.notifications.isEmpty ? 226 : 396)
        .background(.regularMaterial, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.36 : 0.12)) }
        .shadow(color: .black.opacity(0.16), radius: 14, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onChange(of: model.notifications.isEmpty) { _, empty in
            if empty { attentionOnly = false }
        }
    }
}

private struct NotificationRow: View {
    let item: AppNotification
    let remove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NotificationSymbol(kind: item.kind)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(item.title).font(.headline)
                    Spacer()
                    Text(item.date, format: Calendar.current.isDateInToday(item.date)
                         ? .dateTime.hour().minute() : .dateTime.month().day().hour().minute())
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Text(item.message)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Button(action: remove) {
                Image(systemName: "xmark").font(.caption).foregroundStyle(.secondary)
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("이 알림 지우기")
            .accessibilityLabel("\(item.title) 알림 지우기")
        }
        .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 14)
    }
}
