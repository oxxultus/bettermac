import Foundation
import IOKit
import IOKit.ps

struct MacHardware {
    let hasInternalBattery: Bool
    let isFanless: Bool

    init(hasInternalBattery: Bool, productName: String?) {
        self.hasInternalBattery = hasInternalBattery
        // Apple Silicon Air models have no fan. Unknown names still get sensor discovery.
        let name = productName?.lowercased().replacingOccurrences(of: " ", with: "") ?? ""
        isFanless = name.hasPrefix("macbookair")
    }

    var unavailable: Set<Feature> {
        var result = Set<Feature>()
        if !hasInternalBattery { result.insert(.battery) }
        if isFanless { result.insert(.turbine) }
        return result
    }

    static let current: MacHardware = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 { IOObjectRelease(service) }
        let product = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        var name: String?
        if product != 0 {
            defer { IOObjectRelease(product) }
            let property = IORegistryEntryCreateCFProperty(product, "product-name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            if let data = property as? Data {
                name = String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
            } else { name = property as? String }
        }
        return MacHardware(hasInternalBattery: service != 0 || internalBattery() != nil, productName: name)
    }()

    static func internalBattery() -> [String: Any]? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return sources.compactMap {
            IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
        }.first(where: isInternalBattery)
    }

    static func isInternalBattery(_ source: [String: Any]) -> Bool {
        if let type = source[kIOPSTypeKey] as? String { return type == kIOPSInternalBatteryType }
        return source[kIOPSTransportTypeKey] as? String == kIOPSInternalType
    }
}
