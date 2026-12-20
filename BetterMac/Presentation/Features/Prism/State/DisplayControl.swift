import SwiftUI

extension AppModel {
    var displayFeatureEnabled: Bool { isFeatureEnabled(.display) }

    func changeDisplayProfile(_ display: DisplaySnapshot, size: DisplaySize, action: NativeDisplayModel.Action) {
        guard !changingDisplayProfile, displayPreview == nil, displayFeatureEnabled,
              let identity = display.identity, identity.connected,
              CGDisplayIsBuiltin(identity.id) == 0, CGDisplayRotation(identity.id) == 0,
              CGDisplayIsInMirrorSet(identity.id) == 0, let device = display.nativeModel,
              device == NativeDisplayModel(vendor: identity.vendor, product: identity.model),
              let script = device.maintenanceScript(action, size: size) else {
            systemMessage = "화면 연결이 바뀌었습니다. 디스플레이를 다시 확인하세요."
            return
        }
        let available = DisplayModes.available(identity.id)
        if action == .install {
            guard let panel = DisplayModes.panelSize(in: available), size.fits(panel),
                  !available.contains(where: { DisplayModeOption($0).matchesHiDPI(size) }),
                  device.registration() == .absent else {
                systemMessage = "현재 패널 크기와 등록된 모드를 다시 확인하세요."
                reloadDisplays()
                return
            }
        } else if device.registration() != .managed(size) {
            systemMessage = "설정 파일이 변경되어 제거할 수 없습니다."
            reloadDisplays()
            return
        }
        changingDisplayProfile = true
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try AdministratorCommand.run(["/bin/sh", "-c", script, "bettermac-hidpi"]) }
            }.value
            guard let self else { return }
            self.changingDisplayProfile = false
            self.reloadDisplays()
            switch result {
            case .success:
                let expected: NativeDisplayModel.Registration = action == .install ? .managed(size) : .absent
                guard device.registration() == expected else {
                    self.systemMessage = "네이티브 HiDPI 설정 파일을 확인할 수 없습니다."
                    return
                }
                let message = action == .install ? "모드를 등록했습니다. 모니터 재연결 후 지원 목록을 확인하세요." :
                    "등록 파일을 제거했습니다. 모니터 재연결 또는 Mac 재시동 후 반영됩니다."
                self.recordNotification(message, kind: .success)
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    self.systemMessage = error.localizedDescription
                }
            }
        }
    }

    func setDisplayBrightness(displayID: CGDirectDisplayID, percent: Double) {
        guard displayFeatureEnabled else { return }
        if displayID == self.displayID { brightness = percent }
        do {
            let method = try MacDisplays.setDisplayBrightness(displayID: displayID, percent: percent)
            if let index = displays.firstIndex(where: { $0.displayID == displayID }) {
                displays[index].brightness = percent
                displays[index].brightnessMethod = method
            }
            systemMessage = nil
        } catch {
            systemMessage = error.localizedDescription
        }
    }

    func selectDisplay(_ id: CGDirectDisplayID) {
        let display = displays.first { $0.id == id }
            ?? displays.first { CGDisplayIsMain($0.id) != 0 } ?? displays.first ?? DisplaySnapshot()
        displayID = display.displayID
        displayName = display.name
        resolution = display.resolution
        refreshRate = display.refreshRate
        hdrCapable = display.hdrCapable
        if let displayBrightness = display.brightness { brightness = displayBrightness }
    }

    func setDisplayFeatureEnabled(_ enabled: Bool) {
        recordFeature(.display, enabled: enabled)
        if enabled {
            reloadDisplays()
        } else {
            restoreDisplay()
            MacDisplays.restoreSoftwareDisplayDimming()
            displays = []
        }
    }
}
