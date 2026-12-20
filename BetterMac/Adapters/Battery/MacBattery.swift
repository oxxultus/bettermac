import BetterMacDomain
import Foundation
import IOKit
import IOKit.ps

struct BatterySnapshot {
    var externalConnected: Bool?
    var hasChargingTelemetry = false
    var fullyCharged = false
    var adapterPresent = false
    var level = 0
    var state = "알 수 없음"
    var cycleCount: Int?
    var healthPercent: Int?
    var temperature: Double?
    var isCharging = false
    var currentMilliAmps = 0
    var voltageMilliVolts: Int?
}

enum MacBattery {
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
            result.fullyCharged = properties["FullyCharged"] as? Bool == true
            result.adapterPresent = DischargeCycle.adapterPresent(in: properties)
            result.hasChargingTelemetry = properties["IsCharging"] is Bool
                && (properties["InstantAmperage"] is NSNumber || properties["Amperage"] is NSNumber)
            result.isCharging = (properties["IsCharging"] as? Bool) ?? false
            if let amperage = properties["InstantAmperage"] as? NSNumber {
                result.currentMilliAmps = Int(amperage.int64Value)
            } else if let amperage = properties["Amperage"] as? NSNumber {
                result.currentMilliAmps = Int(amperage.int64Value)
            }
            result.voltageMilliVolts = (properties["Voltage"] as? NSNumber)?.intValue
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
}
