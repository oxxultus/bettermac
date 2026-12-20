import AppKit
import Combine

/// Observe pointer movement only while the eyes are visible. The rest of the panel does not subscribe.
@MainActor
final class EyePosition: ObservableObject {
    @Published private(set) var offset = CGSize.zero
    private var origin = CGPoint.zero
    private var local: Any?
    private var external: Any?

    func track(origin: CGPoint) {
        self.origin = origin
        follow()
        guard local == nil else { return }
        let movement: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        local = NSEvent.addLocalMonitorForEvents(matching: movement) { [weak self] event in
            self?.follow()
            return event
        }
        external = NSEvent.addGlobalMonitorForEvents(matching: movement) { [weak self] _ in
            self?.follow()
        }
    }

    func stop() {
        if let local { NSEvent.removeMonitor(local) }
        if let external { NSEvent.removeMonitor(external) }
        local = nil
        external = nil
        if offset != .zero { offset = .zero }
    }

    private func follow() {
        let next = Self.direction(from: origin, to: NSEvent.mouseLocation)
        if offset != next { offset = next }
    }

    static func direction(from center: CGPoint, to point: CGPoint) -> CGSize {
        let dx = point.x - center.x
        let dy = center.y - point.y
        let distance = sqrt(dx * dx + dy * dy + 62 * 62)
        return CGSize(width: (32 * dx / distance).rounded() / 2,
                      height: (14 * dy / distance).rounded() / 2)
    }
}
