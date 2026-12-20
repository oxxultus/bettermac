import AppKit

struct DisplayPreview: Identifiable {
    enum Target {
        case native(DisplayModeOption)
        case virtual(CGDirectDisplayID, DisplaySize)
    }
    enum Phase {
        case preparing, confirming(Date), retained
    }

    let id = UUID()
    let original: DisplaySnapshot
    let identity: DisplayIdentity
    let previous: DisplayModeOption
    let target: Target
    var phase = Phase.preparing

    var source: CGDirectDisplayID? {
        if case .virtual(let id, _) = target { return id }
        return nil
    }

    var title: String {
        switch target {
        case .native(let mode): return "\(mode.title) · \(mode.rateTitle)"
        case .virtual(_, let size): return "\(size.title) · HiDPI 미러링"
        }
    }

    var matches: Bool {
        guard identity.connected else { return false }
        switch target {
        case .native(let mode):
            return CGDisplayIsInMirrorSet(identity.id) == 0 && DisplayModes.current(identity.id) == mode
        case .virtual(let id, let size):
            return CGDisplayMirrorsDisplay(identity.id) == id && CGDisplayIsActive(id) != 0
                && DisplayModes.current(id)?.matchesHiDPI(size) == true
        }
    }
}

private extension DisplayModes {
    static func switchMode(_ option: DisplayModeOption, on display: DisplayIdentity) throws {
        guard display.connected, CGDisplayIsInMirrorSet(display.id) == 0,
              let mode = available(display.id).first(where: { DisplayModeOption($0) == option }) else {
            throw ServiceError("화면 또는 지원 모드가 변경되었습니다. 다시 검색해 주세요.")
        }
        guard CGDisplaySetDisplayMode(display.id, mode, nil) == .success else {
            throw ServiceError("macOS에서 화면 모드 변경을 거부했습니다.")
        }
    }

    static func saveConfirmedMode(_ option: DisplayModeOption, on display: DisplayIdentity) throws {
        guard display.connected, CGDisplayIsInMirrorSet(display.id) == 0,
              let current = CGDisplayCopyDisplayMode(display.id), DisplayModeOption(current) == option else {
            throw ServiceError("화면 모드가 변경되어 저장하지 않았습니다.")
        }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            throw ServiceError("화면 설정 저장을 시작하지 못했습니다.")
        }
        guard CGConfigureDisplayWithDisplayMode(config, display.id, current, nil) == .success else {
            CGCancelDisplayConfiguration(config)
            throw ServiceError("화면 모드를 저장할 수 없습니다.")
        }
        guard CGCompleteDisplayConfiguration(config, .permanently) == .success else {
            throw ServiceError("현재 화면 모드는 적용됐지만 macOS 설정에 저장하지 못했습니다.")
        }
    }

    static func mirror(_ display: DisplayIdentity, from source: CGDirectDisplayID) throws {
        var config: CGDisplayConfigRef?
        guard display.connected, CGBeginDisplayConfiguration(&config) == .success, let config else {
            throw ServiceError("디스플레이 연결을 확인할 수 없습니다.")
        }
        guard CGConfigureDisplayMirrorOfDisplay(config, display.id, source) == .success else {
            CGCancelDisplayConfiguration(config)
            throw ServiceError("미러링을 구성하지 못했습니다.")
        }
        // kCGConfigureForAppOnly is zero. Never persist a mirror across app launches.
        guard CGCompleteDisplayConfiguration(config, CGConfigureOption(rawValue: 0)) == .success else {
            throw ServiceError("macOS에서 미러링 변경을 거부했습니다.")
        }
    }
}

extension AppModel {
    func previewDisplay(_ display: DisplaySnapshot, mode: DisplayModeOption) {
        startDisplayPreview(display, native: mode, virtual: nil)
    }

    func previewVirtualHiDPI(_ display: DisplaySnapshot, width: Int) {
        guard let catalog = display.catalog, let size = (display.panelSize ?? catalog.current.logical).scaled(to: width) else {
            systemMessage = "화면 비율과 렌더링 크기를 확인하세요."
            return
        }
        guard catalog.nativeHiDPI(for: size) == nil else { return }
        startDisplayPreview(display, native: nil, virtual: size)
    }

    private func startDisplayPreview(_ display: DisplaySnapshot, native: DisplayModeOption?, virtual: DisplaySize?) {
        guard displayFeatureEnabled, !changingDisplayProfile, displayPreview == nil, let previous = display.catalog?.current,
              let identity = display.identity, identity.connected, CGDisplayIsActive(identity.id) != 0,
              CGDisplayIsInMirrorSet(identity.id) == 0, DisplayModes.current(identity.id) == previous else {
            systemMessage = "기존 미러링을 종료하거나 변경된 디스플레이를 다시 검색하세요."
            return
        }
        guard DisplayModes.available(identity.id).contains(where: { DisplayModeOption($0) == previous }) else {
            systemMessage = "현재 모드로 복구할 수 있는지 확인되지 않아 변경하지 않았습니다."
            return
        }
        let target: DisplayPreview.Target
        if let native {
            guard native != previous else { return }
            target = .native(native)
        } else if let virtual {
            guard display.allowsVirtual, CGDisplayIsBuiltin(identity.id) == 0,
                  let screen = BMCVirtualScreen(width: UInt32(virtual.width), height: UInt32(virtual.height)) else {
                systemMessage = "이 Mac에서 가상 HiDPI 화면을 만들 수 없습니다."
                return
            }
            virtualScreen = screen
            target = .virtual(screen.displayID, virtual)
        } else { return }

        let trial = DisplayPreview(original: display, identity: identity, previous: previous, target: target)
        displayPreview = trial
        displayPreviewTask = Task { @MainActor [weak self] in
            guard let self, self.displayPreview?.id == trial.id, !Task.isCancelled else { return }
            do {
                switch target {
                case .native(let mode):
                    guard DisplayModes.current(identity.id) == previous else {
                        throw ServiceError("현재 화면 구성이 변경되었습니다. 다시 선택해 주세요.")
                    }
                    try DisplayModes.switchMode(mode, on: identity)
                case .virtual(let source, let size):
                    // WindowServer publishes a newly registered screen asynchronously.
                    for _ in 0..<20 {
                        if CGDisplayIsActive(source) != 0, DisplayModes.current(source)?.matchesHiDPI(size) == true { break }
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    try Task.checkCancellation()
                    guard self.displayPreview?.id == trial.id,
                          self.virtualScreen?.displayID == source, identity.connected,
                          CGDisplayIsActive(source) != 0, CGDisplayIsInMirrorSet(source) == 0,
                          CGDisplayIsInMirrorSet(identity.id) == 0, DisplayModes.current(identity.id) == previous,
                          DisplayModes.current(source)?.matchesHiDPI(size) == true else {
                        throw ServiceError("2배 HiDPI 렌더링을 확인할 수 없어 미러링을 중단했습니다.")
                    }
                    try DisplayModes.mirror(identity, from: source)
                }
                for _ in 0..<15 {
                    try await Task.sleep(for: .milliseconds(100))
                    if trial.matches { break }
                }
                guard trial.matches else { throw ServiceError("선택한 화면 모드를 확인하지 못했습니다.") }
                guard self.displayPreview?.id == trial.id else { return }
                self.displayPreview?.phase = .confirming(Date().addingTimeInterval(15))
                self.reloadDisplays()
                try await Task.sleep(for: .seconds(15))
                guard self.displayPreview?.id == trial.id else { return }
                self.restoreDisplay()
            } catch is CancellationError {
                return
            } catch {
                guard self.displayPreview?.id == trial.id else { return }
                self.restoreDisplay(reason: error.localizedDescription)
            }
        }
    }

    func keepDisplay(_ id: UUID) {
        guard let trial = displayPreview, trial.id == id, case .confirming(let deadline) = trial.phase else { return }
        guard Date() < deadline, trial.matches else {
            restoreDisplay(reason: "확인 시간이 지났거나 설정이 바뀌었습니다.")
            return
        }
        displayPreviewTask?.cancel()
        displayPreviewTask = nil
        if case .native(let mode) = trial.target {
            do {
                try DisplayModes.saveConfirmedMode(mode, on: trial.identity)
            } catch {
                systemMessage = error.localizedDescription
            }
            displayPreview = nil
        } else { displayPreview?.phase = .retained }
        reloadDisplays()
    }

    func restoreDisplay(reason: String? = nil) {
        guard let trial = displayPreview else { return }
        displayPreviewTask?.cancel()
        displayPreviewTask = nil
        var failure = reason
        var detachedMirror = false
        do {
            if let source = trial.source {
                // Never undo a different mirror set made by the user or another app.
                if trial.identity.connected, CGDisplayMirrorsDisplay(trial.identity.id) == source {
                    try DisplayModes.mirror(trial.identity, from: kCGNullDirectDisplay)
                    detachedMirror = true
                }
            } else if trial.matches {
                try DisplayModes.switchMode(trial.previous, on: trial.identity)
            }
        } catch { failure = error.localizedDescription }
        virtualScreen = nil
        displayPreview = nil
        if detachedMirror, trial.identity.connected, CGDisplayIsInMirrorSet(trial.identity.id) == 0,
           DisplayModes.current(trial.identity.id) != trial.previous {
            do { try DisplayModes.switchMode(trial.previous, on: trial.identity) }
            catch { failure = error.localizedDescription }
        }
        if let failure { systemMessage = failure }
        reloadDisplays()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard let self, self.displayPreview == nil, trial.identity.connected else { return }
            self.reloadDisplays()
            if DisplayModes.current(trial.identity.id) != trial.previous {
                self.systemMessage = "이전 화면 모드 복구를 확인하지 못했습니다. 시스템 설정 → 디스플레이에서 확인하세요."
            }
        }
    }

    func displayConfigurationChanged() {
        if let trial = displayPreview {
            if case .preparing = trial.phase { return }
            if !trial.matches {
                restoreDisplay(reason: "디스플레이 연결 또는 화면 구성이 변경되어 미리보기를 종료했습니다.")
                return
            }
        }
        reloadDisplays()
    }

    func reloadDisplays() {
        guard displayFeatureEnabled else { return }
        var snapshots = MacDisplays.displays(excluding: virtualScreen?.displayID)
        if let trial = displayPreview, let source = trial.source, trial.matches,
           let active = DisplayModes.current(source) {
            var physical = trial.original
            physical.resolution = active.logical.title
            physical.refreshRate = Int((Double(active.milliHz) / 1000).rounded())
            physical.catalog = DisplayModeCatalog(current: active, available: [])
            physical.hdrCapable = false
            physical.brightness = displays.first { $0.id == physical.id }?.brightness ?? physical.brightness
            snapshots.removeAll { $0.id == physical.id }
            snapshots.append(physical)
        }
        displays = snapshots
        selectDisplay(displayID)
    }
}
