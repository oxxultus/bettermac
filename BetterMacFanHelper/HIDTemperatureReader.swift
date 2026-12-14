import Foundation
import Darwin

enum HIDTemperatureReader {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias SetMatching = @convention(c) (CFTypeRef?, CFDictionary?) -> Void
    private typealias CopyServices = @convention(c) (CFTypeRef?) -> Unmanaged<CFArray>?
    private typealias CopyEvent = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias GetFloatValue = @convention(c) (CFTypeRef, UInt32) -> Double
    private typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?

    // dlsym loses Core Foundation's Create/Copy ownership annotations. Keep one
    // client for the lifetime of this process and consume each owned result once.
    private struct Session {
        let client: CFTypeRef
        let copyServices: CopyServices
        let copyEvent: CopyEvent
        let getFloat: GetFloatValue
        let copyProperty: CopyProperty

        init?() {
            guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return nil }
            // IOKit is linked by the helper. Balance the extra dlopen reference.
            defer { dlclose(handle) }
            guard let create: Create = symbol("IOHIDEventSystemClientCreate", handle),
                  let setMatching: SetMatching = symbol("IOHIDEventSystemClientSetMatching", handle),
                  let services: CopyServices = symbol("IOHIDEventSystemClientCopyServices", handle),
                  let event: CopyEvent = symbol("IOHIDServiceClientCopyEvent", handle),
                  let float: GetFloatValue = symbol("IOHIDEventGetFloatValue", handle),
                  let property: CopyProperty = symbol("IOHIDServiceClientCopyProperty", handle),
                  let client = create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
            setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 0x0005] as CFDictionary)
            self.client = client
            copyServices = services
            copyEvent = event
            getFloat = float
            copyProperty = property
        }
    }

    private static let session = Session()

    static func temperatures() -> [ThermalSensorReading] {
        guard let session, let services = session.copyServices(session.client)?.takeRetainedValue() else { return [] }
        var duplicateCounts: [String: Int] = [:]
        return (0..<CFArrayGetCount(services)).compactMap { index in
            guard let rawService = CFArrayGetValueAtIndex(services, index) else { return nil }
            let service = Unmanaged<CFTypeRef>.fromOpaque(rawService).takeUnretainedValue()
            guard let event = session.copyEvent(service, 15, 0, 0)?.takeRetainedValue() else { return nil }
            let value = session.getFloat(event, UInt32(15 << 16))
            guard value.isFinite, (5...125).contains(value) else { return nil }
            let rawName = (session.copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String) ?? "온도 센서"
            let count = duplicateCounts[rawName, default: 0] + 1
            duplicateCounts[rawName] = count
            let name = count == 1 ? localizedName(rawName) : "\(localizedName(rawName)) #\(count)"
            return ThermalSensorReading(id: "hid-\(rawName)-\(count)", name: name, value: value)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func localizedName(_ name: String) -> String {
        if name.localizedCaseInsensitiveContains("GPU") { return "GPU · \(name)" }
        if name.localizedCaseInsensitiveContains("NAND") { return "SSD · \(name)" }
        if name.localizedCaseInsensitiveContains("battery") { return "배터리 · \(name)" }
        if name.localizedCaseInsensitiveContains("ambient") { return "주변 · \(name)" }
        if name.localizedCaseInsensitiveContains("tdie") || name.localizedCaseInsensitiveContains("ACC") || name.localizedCaseInsensitiveContains("SOC") {
            return "SoC · \(name)"
        }
        return "시스템 · \(name)"
    }

    private static func symbol<T>(_ name: String, _ handle: UnsafeMutableRawPointer) -> T? {
        guard let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }
}
