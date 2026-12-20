import Combine
import SwiftUI

@MainActor
final class NotchController: ObservableObject {
    enum Mode { case resting, glance, tools, drop, convert }
    @Published private(set) var mode = Mode.resting
    @Published private(set) var topInset: CGFloat = 0
    @Published var pinned = false
    @Published private(set) var dragLabel = ""
    private let panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                                backing: .buffered, defer: false)
    private var subscriptions = Set<AnyCancellable>()
    private var dismissal: Task<Void, Never>?
    private let model: AppModel
    private let look: MacLook
    private var beforeDrop = Mode.resting
    private var layersVisible: Bool { look.notch && !model.needsSetup }

    init(model: AppModel, look: MacLook) {
        self.model = model
        self.look = look
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.acceptsMouseMovedEvents = true
        panel.isMovable = false
        let host = NotchHost(rootView: NotchView(controller: self, model: model, look: look, photos: model.photos))
        host.controller = self
        host.sizingOptions = []
        host.registerForDraggedTypes([.fileURL])
        panel.contentView = host
        Publishers.MergeMany([
            look.$notch.map { _ in () }.eraseToAnyPublisher(),
            look.$screen.map { _ in () }.eraseToAnyPublisher(),
            model.$needsSetup.map { _ in () }.eraseToAnyPublisher(),
            model.$disabledFeatures.map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).map { _ in () }.eraseToAnyPublisher()
        ]).receive(on: RunLoop.main).sink { [weak self] in self?.reposition() }.store(in: &subscriptions)
        model.photos.$message.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            if self?.mode == .convert { self?.reposition() }
        }.store(in: &subscriptions)
        model.photos.$stage.dropFirst().receive(on: RunLoop.main).sink { [weak self] stage in
            guard let self, self.mode == .convert else { return }
            self.reposition()
            if stage == .finished || stage == .ready { self.panel.orderFrontRegardless() }
        }.store(in: &subscriptions)
        reposition()
    }

    func show(_ next: Mode) {
        dismissal?.cancel()
        guard layersVisible else { return }
        mode = next
        reposition()
    }

    private func reposition() {
        guard layersVisible, let screen = NSScreen.screens.first(where: { $0.notchIdentifier == look.screen }) ?? NSScreen.screens.first else {
            panel.orderOut(nil)
            mode = .resting
            pinned = false
            return
        }
        if (mode == .drop || mode == .convert) && !model.isFeatureEnabled(.conversion) { mode = .resting }
        let camera = screen.safeAreaInsets.top
        let inset = max(24, camera)
        topInset = inset
        let width: CGFloat, height: CGFloat
        switch mode {
        case .resting:
            width = camera > 0 ? 192 : 140
            height = camera > 0 ? camera + 3 : 7
        case .glance: width = 220; height = inset + 54
        case .tools: width = 522; height = inset + 192
        case .drop: width = 392; height = inset + 154
        case .convert: width = 462; height = inset + (model.photos.message == nil ? 214 : 258)
        }
        let w = min(width, screen.frame.width)
        let frame = NSRect(x: (screen.frame.midX - w / 2).rounded(), y: screen.frame.maxY - height, width: w, height: height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func entered() {
        dismissal?.cancel()
        if mode == .resting { show(.glance) }
    }

    func exited() {
        dismissal?.cancel()
        guard !pinned, mode == .glance || mode == .tools else { return }
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(370))
            guard !Task.isCancelled, let self, !self.pinned, !self.panel.frame.contains(NSEvent.mouseLocation) else { return }
            self.show(.resting)
        }
    }

    func close() {
        pinned = false
        show(.resting)
    }

    func open(_ feature: Feature) {
        close()
        model.openFeature(feature)
    }

    func beginDrag(_ urls: [URL]) -> NSDragOperation {
        guard model.photos.enabled, !model.photos.isPicking, model.photos.stage != .running,
              !urls.isEmpty, urls.count <= 500 else { return [] }
        if mode != .drop { beforeDrop = mode }
        dragLabel = "\(urls.count)개 · JPEG, PNG, WebP로 변환"
        show(.drop)
        return .copy
    }

    func dragEnded() {
        guard mode == .drop else { return }
        show(beforeDrop)
        exited()
    }

    func drop(_ urls: [URL]) -> Bool {
        guard mode == .drop, model.photos.enabled, !urls.isEmpty else { return false }
        model.photos.load(urls)
        show(.convert)
        return true
    }
}

private final class NotchHost: NSHostingView<NotchView> {
    weak var controller: NotchController?
    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { controller?.entered() }
    override func mouseExited(with event: NSEvent) { controller?.exited() }
    private func urls(_ sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { controller?.beginDrag(urls(sender)) ?? [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { controller?.mode == .drop ? .copy : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { controller?.dragEnded() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { controller?.mode == .drop }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { controller?.drop(urls(sender)) ?? false }
    override func draggingEnded(_ sender: NSDraggingInfo) { controller?.dragEnded() }
}
