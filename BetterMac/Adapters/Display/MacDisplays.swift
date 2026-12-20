import AppKit
import IOKit

struct DisplaySnapshot: Identifiable {
    var id: CGDirectDisplayID { displayID }
    var name = "디스플레이 없음"
    var resolution = "—"
    var refreshRate = 0
    var displayID: CGDirectDisplayID = 0
    var identity: DisplayIdentity?
    var catalog: DisplayModeCatalog?
    var isMirrored = false
    var allowsVirtual = false
    var panelSize: DisplaySize?
    var nativeModel: NativeDisplayModel?
    var registration: NativeDisplayModel.Registration = .absent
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

enum MacDisplays {
    static func hasActiveExternalDisplay(excluding virtualID: CGDirectDisplayID?) -> Bool {
        NSScreen.screens.contains { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            let id = number.uint32Value
            return id != virtualID && CGDisplayIsBuiltin(id) == 0 && CGDisplayIsActive(id) != 0
                && CGDisplayIsAsleep(id) == 0 && CGDisplayVendorNumber(id) != 0
        }
    }

    static func displays(excluding virtualID: CGDirectDisplayID? = nil) -> [DisplaySnapshot] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  number.uint32Value != virtualID,
                  let mode = DisplayModes.current(number.uint32Value) else { return nil }
            let id = number.uint32Value
            let brightness = DisplayBrightnessController.valueAndMethod(for: id)
            let available = DisplayModes.available(id)
            let catalog = DisplayModeCatalog(current: mode, available: available.map(DisplayModeOption.init))
            let identity = DisplayIdentity(id)
            let external = CGDisplayIsBuiltin(id) == 0 && CGDisplayRotation(id) == 0 && CGDisplayIsInMirrorSet(id) == 0
            let panel = DisplayModes.panelSize(in: available)
            let model = external ? NativeDisplayModel(vendor: identity.vendor, product: identity.model) : nil
            return DisplaySnapshot(
                name: screen.localizedName,
                resolution: mode.logical.title,
                refreshRate: Int((Double(mode.milliHz) / 1000).rounded()),
                displayID: id,
                identity: identity,
                catalog: catalog,
                isMirrored: CGDisplayIsInMirrorSet(id) != 0,
                allowsVirtual: external && BMCVirtualScreen.isAvailable(),
                panelSize: panel,
                nativeModel: model,
                registration: model?.registration() ?? .absent,
                brightness: brightness.0, brightnessMethod: brightness.1,
                hdrCapable: screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1
            )
        }
    }

    static func setDisplayBrightness(displayID: CGDirectDisplayID, percent: Double) throws -> String {
        try DisplayBrightnessController.set(percent, displayID: displayID)
    }

    static func restoreSoftwareDisplayDimming() {
        DisplayBrightnessController.restoreSoftwareDimming()
    }
}
