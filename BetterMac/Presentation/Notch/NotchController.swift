import Combine
import SwiftUI

@MainActor
final class NotchController: ObservableObject {
    enum Mode { case resting, glance, tools, drop }
    @Published private(set) var mode = Mode.resting
    let eyes = EyePosition()
    enum Fold { case details, controls }
    @Published private(set) var folding: Fold?
    var tileHeight: CGFloat { topInset + 192 + CGFloat(grid.rows - 1) * 116 }
    var visibleHeight: CGFloat {
        switch folding {
        case .controls: tileHeight
        case .details: toolsHeight - detailHeight
        case nil: toolsHeight
        }
    }
    @Published private(set) var toolsHeight: CGFloat = 0
    @Published private(set) var topInset: CGFloat = 0
    @Published private(set) var retracting = false
    @Published var pinned = false
    @Published private(set) var dragLabel = ""
    @Published private(set) var selected: Feature? {
        didSet { if oldValue != selected { folding = nil; detailHeight = 0; measuredHeight = 0 } }
    }
    @Published private(set) var detailHeight: CGFloat = 0
    private var measuredHeight: CGFloat = 0
    var expanded: Bool { detailHeight > 0 }
    @Published private(set) var grid = NotchGrid(features: [], screenWidth: 800)
    private var outsideClick: Any?
    private let panel = NotchPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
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
        let host = NotchHost(rootView: NotchView(controller: self, model: model, look: look, conversion: model.conversion))
        host.controller = self
        panel.onEscape = { [weak self] in self?.back() }
        host.sizingOptions = []
        host.registerForDraggedTypes([.fileURL])
        panel.contentView = host
        Publishers.MergeMany([
            look.$notch.map { _ in () }.eraseToAnyPublisher(),
            look.$screen.map { _ in () }.eraseToAnyPublisher(),
            model.$needsSetup.map { _ in () }.eraseToAnyPublisher(),
            look.$eyes.map { _ in () }.eraseToAnyPublisher(),
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
                .map { _ in () }.eraseToAnyPublisher(),
            look.$quick.map { _ in () }.eraseToAnyPublisher(),
            model.$disabledFeatures.map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).map { _ in () }.eraseToAnyPublisher()
        ]).receive(on: RunLoop.main).sink { [weak self] in self?.reposition() }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)
            .sink { [weak self] notification in
                guard let self, !self.pinned, self.panel.interactive,
                      let window = notification.object as? NSWindow, window !== self.panel,
                      window.isVisible, window.styleMask.contains(.titled), !(window is NSPanel),
                      window.parent == nil, window.sheetParent == nil, !self.model.conversion.isPicking else { return }
                self.close()
            }.store(in: &subscriptions)
        model.conversion.$message.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            if self?.selected == .conversion { self?.reposition() }
        }.store(in: &subscriptions)
        model.conversion.$stage.dropFirst().receive(on: RunLoop.main).sink { [weak self] stage in
            guard let self, self.selected == .conversion, stage == .empty || stage == .running else { return }
            self.setExpanded(false)
        }.store(in: &subscriptions)
        model.openQuickControls.sink { [weak self] in self?.show(.tools) }.store(in: &subscriptions)
        model.conversion.$isPicking.dropFirst().receive(on: RunLoop.main).sink { [weak self] picking in
            guard let self, self.selected == .conversion else { return }
            if picking {
                self.eyes.stop()
                self.panel.orderOut(nil)
            } else { self.reposition() }
        }.store(in: &subscriptions)
        model.$windowRequest.dropFirst().sink { [weak self] _ in self?.close() }.store(in: &subscriptions)
        reposition()
    }

    // Keep the panel at its current size until the mask finishes folding.
    func pressTile(_ feature: Feature) {
        if feature != selected || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            toggle(feature)
        } else {
            folding = folding == .controls ? nil : .controls
        }
    }

    func pressDisclosure() {
        if !expanded || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            setExpanded(!expanded)
        } else {
            folding = folding == .details ? nil : .details
        }
    }

    func finishFold() {
        switch folding {
        case .controls: if let selected { toggle(selected) }
        case .details: setExpanded(false)
        case nil: break
        }
    }

    func toggle(_ feature: Feature) {
        guard mode == .tools, model.isFeatureEnabled(feature) else { return }
        dismissal?.cancel()
        retracting = false
        selected = selected == feature ? nil : feature
        reposition()
    }

    func setExpanded(_ open: Bool) {
        guard mode == .tools, selected != nil, expanded != open else { return }
        folding = nil
        measuredHeight = open ? 48 : 0
        reposition()
    }

    func fitDetails(_ height: CGFloat, for feature: Feature) {
        guard expanded, feature == selected, height > 0, measuredHeight != ceil(height) else { return }
        measuredHeight = ceil(height)
        reposition()
    }

    func back() {
        if expanded { setExpanded(false) }
        else if let selected { toggle(selected) }
        else { close() }
    }

    private func watchOutsideClicks(_ enabled: Bool) {
        if enabled, outsideClick == nil {
            outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                guard let self, !self.pinned, !self.model.conversion.isPicking else { return }
                self.close()
            }
        } else if !enabled, let outsideClick {
            NSEvent.removeMonitor(outsideClick)
            self.outsideClick = nil
        }
    }

    func show(_ next: Mode) {
        dismissal?.cancel()
        guard layersVisible else { return }
        if retracting { retracting = false }
        if folding != nil { folding = nil }
        if next == .resting { selected = nil; pinned = false }
        mode = next
        reposition()
        if next == .tools { panel.makeKey() }
    }

    private func reposition() {
        guard layersVisible, let screen = NSScreen.screens.first(where: { $0.notchIdentifier == look.screen }) ?? NSScreen.screens.first else {
            model.presentedControls = []
            eyes.stop()
            watchOutsideClicks(false)
            panel.orderOut(nil)
            selected = nil
            mode = .resting
            pinned = false
            return
        }
        let newGrid = NotchGrid(features: look.quick.visible.filter(model.isFeatureEnabled), screenWidth: screen.frame.width)
        if newGrid != grid { grid = newGrid }
        model.presentedControls = mode == .tools ? Set(grid.features) : []
        if let selected, !model.isFeatureEnabled(selected) || (!grid.features.contains(selected) && selected != .conversion) {
            self.selected = nil
        }
        if mode == .drop && !model.isFeatureEnabled(.conversion) { mode = .resting }
        panel.interactive = mode == .tools
        watchOutsideClicks(panel.interactive)
        let camera = screen.safeAreaInsets.top
        let inset = max(24, camera)
        if topInset != inset { topInset = inset }
        let width: CGFloat, height: CGFloat
        switch mode {
        case .resting:
            width = camera > 0 ? 192 : 140
            height = camera > 0 ? camera + 3 : 7
        case .glance: width = 300; height = inset + 54
        case .tools:
            width = grid.width
            let extra: CGFloat = selected == .conversion ? (model.conversion.message == nil ? 176 : 220) : 176
            let base = tileHeight + (selected == nil ? 0 : 22 + extra)
            let room = max(64, screen.frame.maxY - screen.visibleFrame.minY - base - 12)
            let target = min(measuredHeight, room)
            if target != detailHeight { detailHeight = target }
            height = base + target
            if toolsHeight != height { toolsHeight = height }
        case .drop: width = 392; height = inset + 154
        }
        let w = min(width, screen.frame.width)
        let frame = NSRect(x: (screen.frame.midX - w / 2).rounded(), y: screen.frame.maxY - height, width: w, height: height)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        if look.eyes, mode != .resting, !model.conversion.isPicking, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            eyes.track(origin: CGPoint(x: frame.midX, y: frame.maxY - inset - (mode == .tools ? 26 : 21)))
        } else {
            eyes.stop()
        }
        if !panel.isVisible, !(selected == .conversion && model.conversion.isPicking) { panel.orderFrontRegardless() }
    }

    func entered() {
        dismissal?.cancel()
        if retracting { retracting = false }
        if mode == .resting { show(.glance) }
    }

    private var canRetract: Bool {
        mode == .glance || (mode == .tools && selected == nil && !pinned)
    }

    func exited() {
        guard !retracting else { return }
        dismissal?.cancel()
        guard canRetract else { return }
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(85))
            guard !Task.isCancelled, let self, self.canRetract, !self.panel.frame.contains(NSEvent.mouseLocation) else { return }
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                self.retracting = true
                try? await Task.sleep(for: .milliseconds(175))
                guard !Task.isCancelled, self.canRetract, self.retracting else { return }
            }
            self.show(.resting)
        }
    }

    func dismissTools() {
        guard mode == .tools, selected == nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            close()
            return
        }
        dismissal?.cancel()
        retracting = true
        dismissal = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(175)) } catch { return }
            guard let self, self.retracting else { return }
            self.close()
        }
    }

    func close() {
        guard mode != .resting else { return }
        show(.resting)
    }

    func open(_ feature: Feature) {
        model.openFeature(feature)
    }

    func beginDrag(_ urls: [URL]) -> NSDragOperation {
        guard model.conversion.enabled, !model.conversion.isPicking, model.conversion.stage != .running,
              !urls.isEmpty, urls.count <= 500 else { return [] }
        if mode != .drop { beforeDrop = mode }
        dragLabel = "\(urls.count)개 · \(FileSelection.hint(for: urls))"
        show(.drop)
        return .copy
    }

    func dragEnded() {
        guard mode == .drop else { return }
        show(beforeDrop)
        exited()
    }

    func drop(_ urls: [URL]) -> Bool {
        guard mode == .drop, model.conversion.enabled, !urls.isEmpty else { return false }
        model.conversion.load(urls)
        selected = .conversion
        show(.tools)
        return true
    }
}

private final class NotchPanel: NSPanel {
    var interactive = false
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { interactive }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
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
