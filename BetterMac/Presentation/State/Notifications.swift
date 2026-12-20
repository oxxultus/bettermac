import SwiftUI

struct AppNotification: Identifiable, Equatable {
    enum Kind { case success, warning, error }
    let id = UUID()
    let title: String
    let message: String
    let date = Date()
    let kind: Kind
    var isRead = false
    var duration: TimeInterval { kind == .success ? 3 : 7 }
}

extension AppModel {
    var unreadNotificationCount: Int { notifications.lazy.filter { !$0.isRead }.count }

    func perform(_ action: () throws -> Void) {
        do {
            try action()
            systemMessage = nil
        } catch {
            systemMessage = error.localizedDescription
            refresh()
        }
    }

    func markNotificationsRead() {
        activeNotification = nil
        guard notifications.contains(where: { !$0.isRead }) else { return }
        var items = notifications
        for index in items.indices { items[index].isRead = true }
        notifications = items
    }

    func removeNotification(_ id: UUID) {
        if activeNotification?.id == id { activeNotification = nil }
        notifications.removeAll { $0.id == id }
    }

    func clearNotifications() {
        notifications.removeAll()
        activeNotification = nil
    }

    func dismissActiveNotification() {
        if let index = notifications.firstIndex(where: { $0.id == activeNotification?.id }) {
            notifications[index].isRead = true
        }
        activeNotification = nil
    }

    func recordNotification(_ message: String, kind explicitKind: AppNotification.Kind? = nil) {
        let successTerms = ["적용", "복구", "완료", "연결됨", "전환"]
        let warningTerms = ["필요", "승인", "허용하세요", "확인하세요", "기다리고", "다시 시도", "대기"]
        let errorTerms = ["실패", "오류", "초과", "수 없", "못했", "응답하지", "error", "Error", "couldn’t", "벗어났"]
        let kind: AppNotification.Kind = explicitKind ?? (errorTerms.contains(where: message.contains)
            ? .error
            : warningTerms.contains(where: message.contains)
                ? .warning
                : successTerms.contains(where: message.contains) ? .success : .error)
        if let latest = notifications.first, latest.message == message, latest.kind == kind,
           !latest.isRead, Date().timeIntervalSince(latest.date) < 30 { return }
        let title: String = switch kind {
        case .success: "작업 완료"
        case .warning: "확인 필요"
        case .error: "오류 발생"
        }
        let item = AppNotification(title: title, message: message, kind: kind)
        notifications.insert(item, at: 0)
        if notifications.count > 100 { notifications.removeLast(notifications.count - 100) }
        activeNotification = item
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(item.duration))
            guard self?.activeNotification?.id == item.id else { return }
            self?.activeNotification = nil
        }
    }
}
