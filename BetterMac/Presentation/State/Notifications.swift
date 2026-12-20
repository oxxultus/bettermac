import SwiftUI

extension AppModel {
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
        for index in notifications.indices { notifications[index].isRead = true }
    }

    func clearNotifications() {
        notifications.removeAll()
        activeNotification = nil
    }

    func dismissActiveNotification() {
        activeNotification = nil
    }

    func recordNotification(_ message: String, kind explicitKind: AppNotification.Kind? = nil) {
        let successTerms = ["적용", "복구", "완료", "연결됨", "전환"]
        let warningTerms = ["필요", "승인"]
        let errorTerms = ["실패", "오류", "초과", "error", "Error", "couldn’t", "벗어났"]
        let kind: AppNotification.Kind = explicitKind ?? (errorTerms.contains(where: message.contains)
            ? .error
            : successTerms.contains(where: message.contains)
                ? .success
                : warningTerms.contains(where: message.contains) ? .warning : .error)
        if let latest = notifications.first, latest.message == message, latest.kind == kind { return }
        let title: String = switch kind {
        case .success: "작업 완료"
        case .warning: "확인 필요"
        case .error: "기능 오류"
        }
        let item = AppNotification(title: title, message: message, kind: kind)
        notifications.insert(item, at: 0)
        if notifications.count > 100 { notifications.removeLast(notifications.count - 100) }
        activeNotification = item
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard self?.activeNotification?.id == item.id else { return }
            self?.activeNotification = nil
        }
    }
}
