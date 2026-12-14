import AppKit
import AudioToolbox
import CoreAudio
import CoreWLAN
import Darwin
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import ServiceManagement
import SystemConfiguration

struct DisplayModeOption: Identifiable, Hashable {
    var id: String { "\(modeID)-\(title)" }
    let modeID: Int32
    let title: String
    let isHiDPI: Bool
}

struct AudioDeviceOption: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
}

struct BatterySnapshot {
    var externalConnected: Bool?
    var hasChargingTelemetry = false
    var level = 0
    var state = "알 수 없음"
    var cycleCount: Int?
    var healthPercent: Int?
    var temperature: Double?
    var isCharging = false
    var currentMilliAmps = 0
}

struct DisplaySnapshot: Identifiable {
    var id: CGDirectDisplayID { displayID }
    var name = "디스플레이 없음"
    var resolution = "—"
    var refreshRate = 0
    var displayID: CGDirectDisplayID = 0
    var modeID: Int32 = 0
    var modes: [DisplayModeOption] = []
    var refreshRates: [Int] = []
    var brightness: Double?
    var brightnessMethod = "소프트웨어 디밍"
    var hdrCapable = false
}

private enum DisplayBrightnessController {
    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanBrightnessFn = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias CreateAVFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias AVIOFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let ioKit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    private static let getNative: GetBrightnessFn? = symbol(displayServices, "DisplayServicesGetBrightness")
    private static let setNative: SetBrightnessFn? = symbol(displayServices, "DisplayServicesSetBrightness")
    private static let canNative: CanBrightnessFn? = symbol(displayServices, "DisplayServicesCanChangeBrightness")
    private static let createAV: CreateAVFn? = symbol(ioKit, "IOAVServiceCreateWithService")
    private static let readI2C: AVIOFn? = symbol(ioKit, "IOAVServiceReadI2C")
    private static let writeI2C: AVIOFn? = symbol(ioKit, "IOAVServiceWriteI2C")
    private static var ddcMaximum: [CGDirectDisplayID: UInt16] = [:]
    private static var softwareValues: [CGDirectDisplayID: Float] = [:]

    private static func symbol<T>(_ handle: UnsafeMutableRawPointer?, _ name: String) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    static func valueAndMethod(for displayID: CGDirectDisplayID) -> (Double, String) {
        if CGDisplayIsBuiltin(displayID) != 0 || canNative?(displayID) == true,
           let getNative {
            var value: Float = 0
            if getNative(displayID, &value) == 0 { return (Double(value) * 100, "Apple 제어") }
        }
        if let reply = readDDC(displayID) {
            ddcMaximum[displayID] = reply.max
            let maximum = reply.max == 0 ? 100 : reply.max
            return (Double(reply.current) / Double(maximum) * 100, "DDC/CI")
        }
        return (Double(softwareValues[displayID] ?? 1) * 100, "소프트웨어 디밍")
    }

    static func set(_ percent: Double, displayID: CGDirectDisplayID) throws -> String {
        let normalized = Float(min(max(percent, 0), 100) / 100)
        if CGDisplayIsBuiltin(displayID) != 0 || canNative?(displayID) == true,
           let setNative, setNative(displayID, normalized) == 0 { return "Apple 제어" }
        if writeDDC(displayID, normalized) { return "DDC/CI" }
        let factor = CGGammaValue(normalized)
        guard CGSetDisplayTransferByFormula(displayID, 0, factor, 1, 0, factor, 1, 0, factor, 1) == .success else {
            throw ServiceError("밝기 제어를 적용하지 못했습니다.")
        }
        softwareValues[displayID] = normalized
        return "소프트웨어 디밍"
    }

    static func restoreSoftwareDimming() {
        guard !softwareValues.isEmpty else { return }
        CGDisplayRestoreColorSyncSettings()
        softwareValues.removeAll()
    }

    private static func avService(_ displayID: CGDirectDisplayID) -> CFTypeRef? {
        guard CGDisplayIsBuiltin(displayID) == 0, let createAV else { return nil }
        let vendor = CGDisplayVendorNumber(displayID), model = CGDisplayModelNumber(displayID)
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("DCPAVServiceProxy"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service); service = IOIteratorNext(iterator) }
            var properties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let values = properties?.takeRetainedValue() as? [String: Any] else { continue }
            let location = (values["Location"] as? String ?? "").lowercased()
            if location.contains("embedded") || location.contains("internal") { continue }
            if let edid = values["EDID"] as? Data, edid.count >= 12 {
                let edidVendor = UInt32(edid[8]) << 8 | UInt32(edid[9])
                let edidModel = UInt32(edid[11]) << 8 | UInt32(edid[10])
                if edidVendor != vendor || edidModel != model { continue }
            }
            if let raw = createAV(kCFAllocatorDefault, service) { return raw.takeRetainedValue() }
        }
        return nil
    }

    private static func checksum(prefix: UInt8, bytes: [UInt8], through end: Int) -> UInt8 {
        bytes[0...end].reduce(prefix, ^)
    }

    private static func readDDC(_ displayID: CGDirectDisplayID) -> (current: UInt16, max: UInt16)? {
        guard let av = avService(displayID), let writeI2C, let readI2C else { return nil }
        var request: [UInt8] = [0x82, 0x01, 0x10, 0]
        request[3] = checksum(prefix: 0x6E, bytes: request, through: 2)
        for _ in 0..<3 {
            let wrote = request.withUnsafeMutableBytes {
                writeI2C(av, 0x37, 0x51, $0.baseAddress!, UInt32($0.count))
            } == KERN_SUCCESS
            guard wrote else { usleep(20_000); continue }
            usleep(50_000)
            var reply = [UInt8](repeating: 0, count: 11)
            let read = reply.withUnsafeMutableBytes {
                readI2C(av, 0x37, 0, $0.baseAddress!, UInt32($0.count))
            } == KERN_SUCCESS
            guard read,
                  checksum(prefix: 0x50, bytes: reply, through: 9) == reply[10],
                  reply[2] == 0x02,
                  reply[4] == 0x10 else {
                usleep(20_000)
                continue
            }
            return ((UInt16(reply[8]) << 8) | UInt16(reply[9]), (UInt16(reply[6]) << 8) | UInt16(reply[7]))
        }
        return nil
    }

    private static func writeDDC(_ displayID: CGDirectDisplayID, _ normalized: Float) -> Bool {
        guard let av = avService(displayID), let writeI2C else { return false }
        let maximum = ddcMaximum[displayID] ?? readDDC(displayID)?.max ?? 100
        ddcMaximum[displayID] = maximum
        let raw = UInt16((Float(maximum == 0 ? 100 : maximum) * normalized).rounded())
        var packet: [UInt8] = [0x84, 0x03, 0x10, UInt8(raw >> 8), UInt8(raw & 0xff), 0]
        packet[5] = checksum(prefix: 0x6E ^ 0x51, bytes: packet, through: 4)
        for _ in 0..<3 {
            let success = packet.withUnsafeMutableBytes {
                writeI2C(av, 0x37, 0x51, $0.baseAddress!, UInt32($0.count))
            } == KERN_SUCCESS
            if success {
                usleep(50_000)
                if let actual = readDDC(displayID), abs(Int(actual.current) - Int(raw)) <= max(1, Int(maximum) / 100) {
                    return true
                }
            }
            usleep(20_000)
        }
        return false
    }
}

struct AudioSnapshot {
    var volume = 0.0
    var muted = false
    var deviceName = "출력 장치"
    var deviceID: AudioDeviceID = 0
    var devices: [AudioDeviceOption] = []
}

struct NetworkSnapshot: Sendable {
    var isPowered = false
    var name = "연결 안 됨"
    var ipAddress = "—"
    var wifiRate = 0.0
    var wifiRSSI = 0
    var ethernetName = "이더넷"
    var ethernetConnected = false
    var ethernetSpeed = "—"
    var receivedBytes: UInt64 = 0
    var sentBytes: UInt64 = 0
}

enum SystemServices {
    static func battery() -> BatterySnapshot {
        var result = BatterySnapshot()

        if let description = MacHardware.internalBattery() {
            result.level = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let powerState = description[kIOPSPowerSourceStateKey] as? String
            result.state = powerState == kIOPSACPowerValue ? "전원 어댑터" : "배터리 사용 중"
        }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            let properties = registryProperties(service: service)
            result.externalConnected = properties["ExternalConnected"] as? Bool
            result.hasChargingTelemetry = properties["IsCharging"] is Bool
                && (properties["InstantAmperage"] is NSNumber || properties["Amperage"] is NSNumber)
            result.isCharging = (properties["IsCharging"] as? Bool) ?? false
            if let amperage = properties["InstantAmperage"] as? NSNumber {
                result.currentMilliAmps = Int(amperage.int64Value)
            } else if let amperage = properties["Amperage"] as? NSNumber {
                result.currentMilliAmps = Int(amperage.int64Value)
            }
            result.cycleCount = registryInteger(service: service, key: "CycleCount")
            if let rawTemperature = batteryTemperature(service: service) {
                result.temperature = Double(rawTemperature) / 100
            }
            // MaxCapacity is a 0...100 percentage on recent Apple Silicon Macs,
            // while AppleRawMaxCapacity/FullChargeCapacity are measured in mAh.
            let maximum = batteryInteger(service: service, keys: ["AppleRawMaxCapacity"])
                ?? batteryInteger(service: service, keys: ["FullChargeCapacity", "NominalChargeCapacity"])
            let design = batteryInteger(service: service, keys: ["DesignCapacity"])
            if let maximum, let design, design > 0 {
                result.healthPercent = min(100, Int((Double(maximum) / Double(design) * 100).rounded()))
            }
        }

        return result
    }

    private static func batteryTemperature(service: io_registry_entry_t) -> Int? {
        if let value = temperature(in: registryProperties(service: service)) { return value }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(
            service,
            kIOServicePlane,
            IOOptionBits(kIORegistryIterateRecursively),
            &iterator
        ) == kIOReturnSuccess else { return nil }
        defer { IOObjectRelease(iterator) }

        while case let child = IOIteratorNext(iterator), child != 0 {
            defer { IOObjectRelease(child) }
            if let value = temperature(in: registryProperties(service: child)) { return value }
        }
        return nil
    }

    private static func temperature(in properties: [String: Any]) -> Int? {
        if let value = (properties["Temperature"] as? NSNumber)?.intValue, value > 0 { return value }
        if let value = (properties["VirtualTemperature"] as? NSNumber)?.intValue, value > 0 { return value }
        if let batteryData = properties["BatteryData"] as? [String: Any] {
            if let value = (batteryData["Temperature"] as? NSNumber)?.intValue, value > 0 { return value }
            if let value = (batteryData["VirtualTemperature"] as? NSNumber)?.intValue, value > 0 { return value }
        }
        return nil
    }

    private static func batteryInteger(service: io_registry_entry_t, keys: [String]) -> Int? {
        if let value = integer(in: registryProperties(service: service), keys: keys) { return value }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(
            service,
            kIOServicePlane,
            IOOptionBits(kIORegistryIterateRecursively),
            &iterator
        ) == kIOReturnSuccess else { return nil }
        defer { IOObjectRelease(iterator) }

        while case let child = IOIteratorNext(iterator), child != 0 {
            defer { IOObjectRelease(child) }
            if let value = integer(in: registryProperties(service: child), keys: keys) { return value }
        }
        return nil
    }

    private static func integer(in properties: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let value = (properties[key] as? NSNumber)?.intValue, value > 0 { return value }
        }
        if let batteryData = properties["BatteryData"] as? [String: Any] {
            for key in keys {
                if let value = (batteryData[key] as? NSNumber)?.intValue, value > 0 { return value }
            }
        }
        return nil
    }

    static func displays() -> [DisplaySnapshot] {
        NSScreen.screens.compactMap(displaySnapshot)
    }

    static func display(displayID requestedID: CGDirectDisplayID? = nil) -> DisplaySnapshot {
        let screen = requestedID.flatMap { requested in
            NSScreen.screens.first {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == requested
            }
        } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return DisplaySnapshot() }

        return displaySnapshot(screen) ?? DisplaySnapshot()
    }

    private static func displaySnapshot(_ screen: NSScreen) -> DisplaySnapshot? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let mode = CGDisplayCopyDisplayMode(CGDirectDisplayID(number.uint32Value)) else { return nil }

        let displayID = CGDirectDisplayID(number.uint32Value)
        let allModes = (CGDisplayCopyAllDisplayModes(
            displayID,
            [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        ) as? [CGDisplayMode] ?? [])
        let currentRate = mode.refreshRate
        let currentHiDPI = mode.pixelWidth > mode.width || mode.pixelHeight > mode.height
        let brightness = DisplayBrightnessController.valueAndMethod(for: displayID)
        let options = allModes
            .sorted {
                abs($0.refreshRate - currentRate) < abs($1.refreshRate - currentRate)
            }
            .map { mode in
                let hiDPI = mode.pixelWidth > mode.width || mode.pixelHeight > mode.height
                let scale = hiDPI ? " · HiDPI \(String(format: "%.1f×", Double(mode.pixelWidth) / Double(mode.width)))" : ""
                return DisplayModeOption(
                    modeID: mode.ioDisplayModeID,
                    title: "\(mode.width) × \(mode.height)\(scale)",
                    isHiDPI: hiDPI
                )
            }
            .reduce(into: [DisplayModeOption]()) { result, option in
                if !result.contains(where: { $0.title == option.title }) { result.append(option) }
            }

        return DisplaySnapshot(
            name: screen.localizedName,
            resolution: "\(mode.pixelWidth) × \(mode.pixelHeight)",
            refreshRate: Int(mode.refreshRate.rounded()),
            displayID: displayID,
            modeID: mode.ioDisplayModeID,
            modes: options,
            refreshRates: Array(Set(allModes.compactMap { candidate in
                let candidateHiDPI = candidate.pixelWidth > candidate.width || candidate.pixelHeight > candidate.height
                guard candidate.width == mode.width, candidate.height == mode.height,
                      candidateHiDPI == currentHiDPI, candidate.refreshRate > 0 else { return nil }
                return Int(candidate.refreshRate.rounded())
            })).sorted(),
            brightness: brightness.0,
            brightnessMethod: brightness.1,
            hdrCapable: screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1
        )
    }

    static func setDisplayMode(displayID: CGDirectDisplayID, modeID: Int32) throws {
        let modes = CGDisplayCopyAllDisplayModes(
            displayID,
            [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        ) as? [CGDisplayMode] ?? []
        guard let mode = modes.first(where: { $0.ioDisplayModeID == modeID }) else {
            throw ServiceError("선택한 해상도를 찾을 수 없습니다.")
        }
        guard CGDisplaySetDisplayMode(displayID, mode, nil) == .success else {
            throw ServiceError("해상도를 변경하지 못했습니다.")
        }
    }

    static func setDisplayRefreshRate(displayID: CGDirectDisplayID, refreshRate: Int) throws {
        guard let current = CGDisplayCopyDisplayMode(displayID) else {
            throw ServiceError("현재 디스플레이 모드를 확인하지 못했습니다.")
        }
        let modes = CGDisplayCopyAllDisplayModes(
            displayID,
            [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        ) as? [CGDisplayMode] ?? []
        let currentHiDPI = current.pixelWidth > current.width || current.pixelHeight > current.height
        guard let target = modes.first(where: {
            $0.width == current.width && $0.height == current.height &&
            ($0.pixelWidth > $0.width || $0.pixelHeight > $0.height) == currentHiDPI &&
            Int($0.refreshRate.rounded()) == refreshRate
        }) else {
            throw ServiceError("현재 해상도에서 \(refreshRate)Hz를 지원하지 않습니다.")
        }
        guard CGDisplaySetDisplayMode(displayID, target, nil) == .success else {
            throw ServiceError("주사율을 변경하지 못했습니다.")
        }
    }

    static func setDisplayBrightness(displayID: CGDirectDisplayID, percent: Double) throws -> String {
        try DisplayBrightnessController.set(percent, displayID: displayID)
    }

    static func restoreSoftwareDisplayDimming() {
        DisplayBrightnessController.restoreSoftwareDimming()
    }

    static func audio() -> AudioSnapshot {
        guard let device = defaultOutputDevice() else { return AudioSnapshot() }
        return AudioSnapshot(
            volume: Double(readAudioScalar(device: device, selector: kAudioDevicePropertyVolumeScalar) ?? 0) * 100,
            muted: (readAudioUInt32(device: device, selector: kAudioDevicePropertyMute) ?? 0) != 0,
            deviceName: audioDeviceName(device) ?? "시스템 출력",
            deviceID: device,
            devices: outputDevices()
        )
    }

    static func setOutputDevice(_ device: AudioDeviceID) throws {
        var selected = device
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &selected
        )
        guard status == noErr else { throw ServiceError("출력 장치를 변경하지 못했습니다.") }
    }

    static func setVolume(_ percent: Double) throws {
        guard let device = defaultOutputDevice() else { throw ServiceError("출력 장치를 찾을 수 없습니다.") }
        var value = Float32(min(max(percent, 0), 100) / 100)
        var changed = false
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var address = audioAddress(kAudioDevicePropertyVolumeScalar, element: UInt32(element))
            guard AudioObjectHasProperty(device, &address) else { continue }
            let status = withUnsafePointer(to: &value) {
                AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), $0)
            }
            changed = changed || status == noErr
        }
        guard changed else { throw ServiceError("이 출력 장치는 macOS 음량 제어를 지원하지 않습니다.") }
    }

    static func setMuted(_ muted: Bool) throws {
        guard let device = defaultOutputDevice() else { throw ServiceError("출력 장치를 찾을 수 없습니다.") }
        var value: UInt32 = muted ? 1 : 0
        var changed = false
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var address = audioAddress(kAudioDevicePropertyMute, element: UInt32(element))
            guard AudioObjectHasProperty(device, &address) else { continue }
            let status = withUnsafePointer(to: &value) {
                AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), $0)
            }
            changed = changed || status == noErr
        }
        guard changed else { throw ServiceError("이 출력 장치는 음소거 제어를 지원하지 않습니다.") }
    }

    static func network() -> NetworkSnapshot {
        let interface = CWWiFiClient.shared().interface()
        let powered = interface?.powerOn() ?? false
        let connected = powered && (interface?.transmitRate() ?? 0) > 0
        let ethernet = ethernetSnapshot()
        let traffic = trafficCounters()
        return NetworkSnapshot(
            isPowered: powered,
            name: connected ? (interface?.ssid() ?? "Wi‑Fi 연결됨") : "연결 안 됨",
            ipAddress: connected || ethernet.connected ? primaryIPAddress() : "—",
            wifiRate: powered ? (interface?.transmitRate() ?? 0) : 0,
            wifiRSSI: powered ? (interface?.rssiValue() ?? 0) : 0,
            ethernetName: ethernet.name,
            ethernetConnected: ethernet.connected,
            ethernetSpeed: ethernet.speed,
            receivedBytes: traffic.received,
            sentBytes: traffic.sent
        )
    }

    static func setWiFiPower(_ enabled: Bool) throws {
        guard let interface = CWWiFiClient.shared().interface() else { throw ServiceError("Wi‑Fi 인터페이스를 찾을 수 없습니다.") }
        try interface.setPower(enabled)
    }

    static var launchesAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setLaunchAtLogin(_ enabled: Bool) throws {
        if enabled {
            if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
        } else if SMAppService.mainApp.status == .enabled {
            try SMAppService.mainApp.unregister()
        }
    }

    private static var systemSleepAssertion: IOPMAssertionID = 0
    private static var displaySleepAssertion: IOPMAssertionID = 0

    static func setPreventSleep(_ enabled: Bool) throws {
        if enabled {
            var createdSystemAssertion = false
            if systemSleepAssertion == 0 {
                let status = IOPMAssertionCreateWithName(
                    kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "BetterMac 시스템 잠자기 방지" as CFString,
                    &systemSleepAssertion
                )
                guard status == kIOReturnSuccess else { throw ServiceError("시스템 잠자기 방지를 활성화하지 못했습니다.") }
                createdSystemAssertion = true
            }
            if displaySleepAssertion == 0 {
                let status = IOPMAssertionCreateWithName(
                    kIOPMAssertionTypeNoDisplaySleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "BetterMac 디스플레이 잠자기 방지" as CFString,
                    &displaySleepAssertion
                )
                guard status == kIOReturnSuccess else {
                    if createdSystemAssertion {
                        IOPMAssertionRelease(systemSleepAssertion)
                        systemSleepAssertion = 0
                    }
                    throw ServiceError("디스플레이 잠자기 방지를 활성화하지 못했습니다.")
                }
            }
        } else {
            if systemSleepAssertion != 0 {
                IOPMAssertionRelease(systemSleepAssertion)
                systemSleepAssertion = 0
            }
            if displaySleepAssertion != 0 {
                IOPMAssertionRelease(displaySleepAssertion)
                displaySleepAssertion = 0
            }
        }
    }

    private static func registryInteger(service: io_registry_entry_t, key: String) -> Int? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Int
    }

    private static func registryProperties(service: io_registry_entry_t) -> [String: Any] {
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == kIOReturnSuccess,
              let dictionary = unmanaged?.takeRetainedValue() as? [String: Any] else { return [:] }
        return dictionary
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != 0 ? device : nil
    }

    private static func readAudioScalar(device: AudioDeviceID, selector: AudioObjectPropertySelector) -> Float32? {
        var values: [Float32] = []
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var value = Float32(0)
            var size = UInt32(MemoryLayout<Float32>.size)
            var address = audioAddress(selector, element: UInt32(element))
            if AudioObjectHasProperty(device, &address),
               AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr {
                values.append(value)
                if element == kAudioObjectPropertyElementMain { break }
            }
        }
        return values.isEmpty ? nil : values.reduce(0, +) / Float32(values.count)
    }

    private static func readAudioUInt32(device: AudioDeviceID, selector: AudioObjectPropertySelector) -> UInt32? {
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            var address = audioAddress(selector, element: UInt32(element))
            if AudioObjectHasProperty(device, &address),
               AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr { return value }
        }
        return nil
    }

    private static func audioAddress(
        _ selector: AudioObjectPropertySelector,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
    }

    private static func audioDeviceName(_ device: AudioDeviceID) -> String? {
        var name: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = withUnsafeMutablePointer(to: &name) {
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0)
        }
        return status == noErr ? name as String : nil
    }

    private static func outputDevices() -> [AudioDeviceOption] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var devices = Array(repeating: AudioDeviceID(0), count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else { return [] }
        return devices.compactMap { device in
            var streamAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(device, &streamAddress, 0, nil, &streamSize) == noErr,
                  streamSize > 0,
                  let name = audioDeviceName(device) else { return nil }
            return AudioDeviceOption(id: device, name: name)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func primaryIPAddress() -> String {
        guard let store = SCDynamicStoreCreate(nil, "BetterMac" as CFString, nil, nil),
              let value = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let interface = value["PrimaryInterface"] as? String,
              let details = SCDynamicStoreCopyValue(store, "State:/Network/Interface/\(interface)/IPv4" as CFString) as? [String: Any],
              let addresses = details["Addresses"] as? [String] else { return "—" }
        return addresses.first ?? "—"
    }

    private static func trafficCounters() -> (received: UInt64, sent: UInt64) {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return (0, 0) }
        defer { freeifaddrs(pointer) }
        var received: UInt64 = 0, sent: UInt64 = 0
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let item = current {
            let interface = item.pointee
            let name = String(cString: interface.ifa_name)
            if name.hasPrefix("en"),
               interface.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
               (interface.ifa_flags & UInt32(IFF_UP)) != 0,
               let raw = interface.ifa_data {
                let data = raw.assumingMemoryBound(to: if_data.self).pointee
                received += UInt64(data.ifi_ibytes)
                sent += UInt64(data.ifi_obytes)
            }
            current = interface.ifa_next
        }
        return (received, sent)
    }

    private static func ethernetSnapshot() -> (name: String, connected: Bool, speed: String) {
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        for interface in interfaces {
            guard SCNetworkInterfaceGetInterfaceType(interface) as String? == kSCNetworkInterfaceTypeEthernet as String,
                  let name = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let link = SCDynamicStoreCopyValue(nil, "State:/Network/Interface/\(name)/Link" as CFString) as? [String: Any],
                  link[kSCPropNetLinkActive as String] as? Bool == true else { continue }
            var active: Unmanaged<CFDictionary>?
            SCNetworkInterfaceCopyMediaOptions(interface, nil, &active, nil, false)
            let media = active?.takeRetainedValue() as? [String: Any]
            let type = media?[kSCPropNetEthernetMediaSubType as String] as? String
            let options = media?[kSCPropNetEthernetMediaOptions as String] as? [String] ?? []
            let speed = type.map { formattedEthernetMedia(([$0] + options).joined(separator: " ")) }
            return ("Ethernet (\(name))", true, speed ?? "연결됨")
        }
        return ("이더넷", false, "—")
    }

    private static func formattedEthernetMedia(_ rawValue: String) -> String {
        let lowercased = rawValue.lowercased()
        var parts: [String] = []

        if let baseRange = lowercased.range(of: "base") {
            let numeric = lowercased[..<baseRange.lowerBound].filter { $0.isNumber || $0 == "." }
            if let megabits = Double(numeric) {
                if megabits >= 1_000 {
                    let format = megabits.truncatingRemainder(dividingBy: 1_000) == 0 ? "%.0f Gbps" : "%.1f Gbps"
                    parts.append(String(format: format, megabits / 1_000))
                } else {
                    parts.append(String(format: "%.0f Mbps", megabits))
                }
            }
        }

        if lowercased.contains("full-duplex") { parts.append("전이중") }
        else if lowercased.contains("half-duplex") { parts.append("반이중") }

        return parts.isEmpty ? rawValue : parts.joined(separator: " · ")
    }
}

struct ServiceError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
