// AppleSMC wire format derived from SMCKit (MIT) and the public
// macbook-battery-80-limit and actuallymentor/battery implementations.
import Foundation
import IOKit

@_silgen_name("notify_post")
private func bmNotifyPost(_ name: UnsafePointer<CChar>) -> UInt32

private typealias SMCBytes = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

private struct SMCVersion { var major: UInt8 = 0; var minor: UInt8 = 0; var build: UInt8 = 0; var reserved: UInt8 = 0; var release: UInt16 = 0 }
private struct SMCPLimitData { var version: UInt16 = 0; var length: UInt16 = 0; var cpu: UInt32 = 0; var gpu: UInt32 = 0; var memory: UInt32 = 0 }
private struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var attributes: UInt8 = 0
    // AppleSMC's C ABI pads SMCKeyInfoData to 12 bytes. Swift otherwise
    // packs the following fields immediately after the ninth byte.
    var reserved0: UInt8 = 0
    var reserved1: UInt8 = 0
    var reserved2: UInt8 = 0
}
private struct SMCParamStruct {
    var key: UInt32 = 0
    var version = SMCVersion()
    var limits = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var result: UInt8 = 0
    var status: UInt8 = 0
    var command: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
}

enum SMCController {
    enum Error: LocalizedError {
        case rootRequired, driverUnavailable, operationFailed(String)
        var errorDescription: String? {
            switch self {
            case .rootRequired: "Battery helper must run as root."
            case .driverUnavailable: "AppleSMC driver is unavailable."
            case .operationFailed(let message): message
            }
        }
    }

    private static let chargeKeys: [(key: UInt32, disabledValue: UInt8)] = [
        (fourCC("CHTE"), 0x01),
        (fourCC("CH0B"), 0x02),
        (fourCC("CH0C"), 0x02)
    ]
    private static let adapterKeys: [(key: UInt32, enabledValue: UInt8)] = [
        (fourCC("CH0I"), 0x01),
        (fourCC("CH0J"), 0x01),
        (fourCC("CHIE"), 0x08)
    ]

    static var usesGoldenGateRange: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    }

    static func chargingDisabled() throws -> Bool {
        if usesGoldenGateRange { return false }
        let connection = try open()
        defer { IOServiceClose(connection) }
        for candidate in chargeKeys {
            if let value = try? read(connection: connection, key: candidate.key) { return value.bytes.0 != 0 }
        }
        for candidate in adapterKeys {
            if let value = try? read(connection: connection, key: candidate.key) { return value.bytes.0 != 0 }
        }
        throw Error.operationFailed("No supported battery control key.")
    }

    static func setGoldenGateRange(upper: Int, lower: Int) throws {
        guard getuid() == 0 else { throw Error.rootRequired }
        guard (2...100).contains(upper), (1..<upper).contains(lower) else {
            throw Error.operationFailed("Invalid firmware charge range.")
        }
        let connection = try open()
        defer { IOServiceClose(connection) }
        do {
            try writeFlexible(connection: connection, key: fourCC("bfF0"), value: 0x00)
            try writeFlexible(connection: connection, key: fourCC("bfD0"), value: UInt8(upper))
            try writeFlexible(connection: connection, key: fourCC("bfE0"), value: UInt8(lower))
            try writeFlexible(connection: connection, key: fourCC("bfF0"), value: 0x02)
        } catch {
            try? writeFlexible(connection: connection, key: fourCC("bfF0"), value: 0x00)
            throw error
        }
    }

    static func setCompatibilityRange(upper: Int, lower: Int, level: Int) throws {
        guard getuid() == 0 else { throw Error.rootRequired }
        try setPreferencesChargeLimit(enabled: true, limit: upper)
        if level > upper {
            try setTahoeCharging(enabled: false)
            try setTahoeDischarging(enabled: true)
        } else if level < lower {
            try setTahoeDischarging(enabled: false)
            try setTahoeCharging(enabled: true)
        } else {
            try setTahoeDischarging(enabled: false)
            try setTahoeCharging(enabled: false)
        }
    }

    static func setTahoeCharging(enabled: Bool) throws {
        // CHTE's data size differs across Apple Silicon generations. Resolve
        // the writable key and its metadata instead of assuming four bytes.
        try setCharging(enabled: enabled)
    }

    static func setTahoeDischarging(enabled: Bool) throws {
        guard getuid() == 0 else { throw Error.rootRequired }
        let connection = try open()
        defer { IOServiceClose(connection) }
        try writeKnown(connection: connection, key: fourCC("CHIE"), size: 1,
                       bytes: [enabled ? 0x08 : 0x00])
        guard try read(connection: connection, key: fourCC("CHIE")).bytes.0 == (enabled ? 0x08 : 0x00) else {
            throw Error.operationFailed("어댑터 전원 전환 확인 실패")
        }
    }

    private static var notifiedPreferences: String?

    static func setPreferencesChargeLimit(enabled: Bool, limit: Int) throws {
        guard getuid() == 0 else { throw Error.rootRequired }
        guard (20...100).contains(limit) else { throw Error.operationFailed("Invalid preferences charge limit.") }
        let domain = "com.apple.smartcharging.topoffprotection" as CFString
        let user = kCFPreferencesCurrentUser
        let host = kCFPreferencesAnyHost
        // Read the same root preference domain consumed by smart charging.
        // Avoid repeatedly notifying powerd on every five-second policy tick.
        CFPreferencesSynchronize(domain, user, host)
        let savedEnabled = CFPreferencesCopyValue("isManuallyChargeLimited" as CFString, domain, user, host) as? Bool
        let savedLimit = CFPreferencesCopyValue("mclLimitValue" as CFString, domain, user, host) as? Int
        let signature = "\(enabled):\(limit)"
        if savedEnabled == enabled && savedLimit == limit && notifiedPreferences == signature { return }
        CFPreferencesSetValue("isManuallyChargeLimited" as CFString, enabled as CFBoolean, domain, user, host)
        CFPreferencesSetValue("MCLFeatureState" as CFString, (enabled ? 1 : 0) as CFNumber, domain, user, host)
        CFPreferencesSetValue("mclLimitValue" as CFString, limit as CFNumber, domain, user, host)
        guard CFPreferencesSynchronize(domain, user, host) else {
            throw Error.operationFailed("Preferences charge limit synchronization failed.")
        }
        guard CFPreferencesCopyValue("mclLimitValue" as CFString, domain, user, host) as? Int == limit,
              CFPreferencesCopyValue("isManuallyChargeLimited" as CFString, domain, user, host) as? Bool == enabled else {
            throw Error.operationFailed("충전 제한 설정 저장 확인 실패")
        }
        guard "com.apple.smartcharging.defaultschanged".withCString({ bmNotifyPost($0) }) == 0 else {
            throw Error.operationFailed("충전 제한 설정 변경 알림 전송 실패")
        }
        notifiedPreferences = signature
    }

    static func resetGoldenGateRange() throws {
        guard getuid() == 0 else { throw Error.rootRequired }
        // The app restores and verifies the native PowerUI limit separately.
        // This helper no longer writes the protected bf* firmware range keys.
        try setTahoeDischarging(enabled: false)
        try setPreferencesChargeLimit(enabled: false, limit: 100)
    }

    private static func writeKnown(connection: io_connect_t, key: UInt32, size: UInt32, bytes: [UInt8]) throws {
        var input = SMCParamStruct()
        input.key = key
        input.keyInfo.dataSize = size
        input.command = 6
        withUnsafeMutableBytes(of: &input.bytes) { destination in
            for (index, byte) in bytes.prefix(Int(size)).enumerated() { destination[index] = byte }
        }
        do {
            _ = try call(connection: connection, input: &input)
        } catch {
            throw Error.operationFailed("SMC key \(fourCCString(key)) write failed: \(error.localizedDescription)")
        }
    }

    private static func writeFlexible(connection: io_connect_t, key: UInt32, value: UInt8) throws {
        let reportedSize = try read(connection: connection, key: key).keyInfo.dataSize
        var widths = [reportedSize, UInt32(1), UInt32(4)].filter { (1...4).contains($0) }
        widths = widths.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        var lastError: Swift.Error?
        for width in widths {
            do {
                try writeKnown(
                    connection: connection,
                    key: key,
                    size: width,
                    bytes: [value] + Array(repeating: 0, count: max(0, Int(width) - 1))
                )
                return
            } catch {
                lastError = error
            }
        }
        throw lastError ?? Error.operationFailed("SMC key \(fourCCString(key)) write failed.")
    }

    static func setCharging(enabled: Bool) throws {
        guard getuid() == 0 else { throw Error.rootRequired }
        let connection = try open()
        defer { IOServiceClose(connection) }
        var failures: [String] = []
        for candidate in chargeKeys {
            do {
                let current = try read(connection: connection, key: candidate.key)
                if (current.bytes.0 != 0) == !enabled { return }
                try writeByte(connection: connection, key: candidate.key, keyInfo: current.keyInfo, value: enabled ? 0 : candidate.disabledValue)
                let disabled = try read(connection: connection, key: candidate.key).bytes.0 != 0
                if disabled == !enabled { return }
                failures.append("\(fourCCString(candidate.key)): readback mismatch")
            } catch { failures.append("\(fourCCString(candidate.key)): \(error.localizedDescription)") }
        }
        // Charge inhibition must never silently become adapter disconnection:
        // that can put a closed-display Mac to sleep.
        throw Error.operationFailed("충전 전용 제어 실패: \(failures.joined(separator: "; "))")
    }

    static func setForceDischarging(enabled: Bool) throws {
        guard getuid() == 0 else { throw Error.rootRequired }
        let connection = try open()
        defer { IOServiceClose(connection) }
        var lastError: Swift.Error?
        var succeeded = false
        for candidate in adapterKeys {
            do {
                let current = try read(connection: connection, key: candidate.key)
                if current.bytes.0 == (enabled ? candidate.enabledValue : 0) {
                    succeeded = true
                    if enabled, candidate.key != fourCC("CHIE") { return }
                    continue
                }
                // Adapter keys differ across Apple Silicon generations. Older
                // machines accept a byte; newer firmware can require the key's
                // reported width or a 32-bit payload. Try each valid wire shape
                // and keep the first one the SMC accepts.
                try writeAdapterValue(
                    connection: connection,
                    key: candidate.key,
                    reportedSize: current.keyInfo.dataSize,
                    value: enabled ? candidate.enabledValue : 0x00
                )
                let value = try read(connection: connection, key: candidate.key).bytes.0
                guard value == (enabled ? candidate.enabledValue : 0) else { throw Error.operationFailed("SMC adapter verification failed.") }
                succeeded = true
                if enabled, candidate.key != fourCC("CHIE") { return }
            } catch {
                lastError = error
            }
        }
        guard succeeded else { throw lastError ?? Error.operationFailed("No supported adapter control key.") }
    }

    private static func writeAdapterValue(connection: io_connect_t, key: UInt32, reportedSize: UInt32, value: UInt8) throws {
        var widths: [UInt32] = [1]
        if (1...4).contains(reportedSize), !widths.contains(reportedSize) { widths.append(reportedSize) }
        if !widths.contains(4) { widths.append(4) }
        var lastError: Swift.Error?
        for width in widths {
            do {
                var input = SMCParamStruct()
                input.key = key
                input.keyInfo.dataSize = width
                input.command = 6
                input.bytes.0 = value
                _ = try call(connection: connection, input: &input)
                return
            } catch {
                lastError = error
            }
        }
        throw lastError ?? Error.operationFailed("SMC adapter write failed.")
    }

    private static func setAdapterInhibited(connection: io_connect_t, inhibited: Bool) throws {
        let key = fourCC("CHIE")
        let current = try read(connection: connection, key: key)
        try writeByte(connection: connection, key: key, keyInfo: current.keyInfo, value: inhibited ? 0x08 : 0x00)
        let actual = try read(connection: connection, key: key).bytes.0 != 0
        guard actual == inhibited else { throw Error.operationFailed("CHIE verification failed.") }
    }

    private static func writeByte(connection: io_connect_t, key: UInt32, keyInfo: SMCKeyInfoData, value: UInt8) throws {
        var input = SMCParamStruct()
        input.key = key
        input.keyInfo = keyInfo
        input.command = 6
        input.bytes.0 = value
        _ = try call(connection: connection, input: &input)
    }

    private static func read(connection: io_connect_t, key: UInt32) throws -> SMCParamStruct {
        var info = SMCParamStruct()
        info.key = key
        info.command = 9
        let keyInfo = try call(connection: connection, input: &info)
        guard (1...4).contains(keyInfo.keyInfo.dataSize) else { throw Error.operationFailed("Unsupported SMC key layout.") }
        var input = SMCParamStruct()
        input.key = key
        input.keyInfo.dataSize = keyInfo.keyInfo.dataSize
        input.command = 5
        var value = try call(connection: connection, input: &input)
        value.keyInfo = keyInfo.keyInfo
        return value
    }

    private static func open() throws -> io_connect_t {
        var service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMCKeysEndpoint"))
        if service == 0 {
            service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        }
        guard service != 0 else { throw Error.driverUnavailable }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { throw Error.driverUnavailable }
        return connection
    }

    private static func call(connection: io_connect_t, input: inout SMCParamStruct) throws -> SMCParamStruct {
        guard MemoryLayout<SMCParamStruct>.stride == 80,
              MemoryLayout<SMCParamStruct>.offset(of: \SMCParamStruct.command) == 42,
              MemoryLayout<SMCParamStruct>.offset(of: \SMCParamStruct.bytes) == 48 else {
            throw Error.operationFailed("Unexpected SMC structure layout.")
        }
        var output = SMCParamStruct()
        var outputSize = MemoryLayout<SMCParamStruct>.stride
        let result = IOConnectCallStructMethod(connection, 2, &input, MemoryLayout<SMCParamStruct>.stride, &output, &outputSize)
        guard result == kIOReturnSuccess, output.result == 0 else {
            throw Error.operationFailed("SMC request failed (\(result), \(output.result)).")
        }
        return output
    }

    private static func fourCC(_ value: String) -> UInt32 {
        value.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private static func fourCCString(_ value: UInt32) -> String {
        String(bytes: [
            UInt8((value >> 24) & 0xff), UInt8((value >> 16) & 0xff),
            UInt8((value >> 8) & 0xff), UInt8(value & 0xff)
        ], encoding: .ascii) ?? "????"
    }
}
