import Foundation
import IOKit

private typealias FanSMCBytes = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)
private struct FanSMCVersion { var major: UInt8 = 0; var minor: UInt8 = 0; var build: UInt8 = 0; var reserved: UInt8 = 0; var release: UInt16 = 0 }
private struct FanSMCLimits { var version: UInt16 = 0; var length: UInt16 = 0; var cpu: UInt32 = 0; var gpu: UInt32 = 0; var memory: UInt32 = 0 }
private struct FanSMCKeyInfo { var dataSize: UInt32 = 0; var dataType: UInt32 = 0; var attributes: UInt8 = 0 }
private struct FanSMCParam {
    var key: UInt32 = 0
    var version = FanSMCVersion()
    var limits = FanSMCLimits()
    var keyInfo = FanSMCKeyInfo()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var command: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: FanSMCBytes = (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
}

enum FanSMCController {
    private static let controlLock = NSRecursiveLock()
    enum Error: LocalizedError {
        case rootRequired, unavailable, unsupported(String), failed(String)
        var errorDescription: String? {
            switch self {
            case .rootRequired: "Fan Helper는 관리자 권한이 필요합니다."
            case .unavailable: "AppleSMC를 사용할 수 없습니다."
            case .unsupported(let message), .failed(let message): message
            }
        }
    }

    private static let knownSensors: [(String, String)] = [
        ("TC0P", "CPU 근접"), ("TC0D", "CPU 다이오드"), ("TC0E", "CPU 코어"),
        ("TG0P", "GPU 근접"), ("TG0D", "GPU 다이오드"), ("TB0T", "배터리"),
        ("TW0P", "무선 모듈"), ("Ts0P", "팜레스트"), ("Tp0P", "전원 관리")
    ]

    static func snapshot() throws -> ThermalSnapshot {
        guard MemoryLayout<FanSMCParam>.stride == 80 else {
            throw Error.failed("SMC 통신 구조체 크기 오류: \(MemoryLayout<FanSMCParam>.stride)바이트")
        }
        var temperatures = HIDTemperatureReader.temperatures()
        guard let connection = try? open() else {
            let output = powermetricsOutput()
            if temperatures.isEmpty { temperatures = powermetricsTemperatures(output) }
            return ThermalSnapshot(sensors: temperatures, fans: powermetricsFans(output))
        }
        defer { IOServiceClose(connection) }
        if temperatures.isEmpty { temperatures = knownSensors.compactMap { key, name -> ThermalSensorReading? in
            guard let value = try? readValue(connection, key), (0...125).contains(value) else { return nil }
            return ThermalSensorReading(id: key, name: name, value: value)
        } }
        if temperatures.isEmpty { temperatures = discoverTemperatureSensors(connection) }
        if temperatures.isEmpty { temperatures = powermetricsTemperatures(powermetricsOutput()) }
        let fanCount: Int
        var fanDiagnostic: String?
        do {
            let value = try read(connection, "FNum")
            let bytes = byteArray(value.bytes, count: Int(value.keyInfo.dataSize))
            fanCount = Int(bytes.first ?? 0)
        } catch {
            fanCount = 0
            fanDiagnostic = "FNum: \(error.localizedDescription)"
            NSLog("BetterMac FanSMC FNum error=%@", error.localizedDescription)
        }
        let discoveredFanIndices = fanCount > 0 ? [] : discoverFanIndices(connection)
        let fanIndices = discoveredFanIndices.isEmpty
            ? (fanCount > 0 ? Array(0..<min(fanCount, 8)) : Array(0..<4))
            : discoveredFanIndices
        let fans = fanIndices.compactMap { index -> FanReading? in
            guard let current = try? readValue(connection, "F\(index)Ac"), (0...65_535).contains(current),
                  let minimum = try? readValue(connection, "F\(index)Mn"),
                  let maximum = try? readValue(connection, "F\(index)Mx"), minimum >= 0, maximum <= 65_535, maximum > minimum else {
                NSLog("BetterMac FanSMC fan %d unavailable", index)
                return nil
            }
            return FanReading(id: index, name: fanCount > 1 ? "팬 \(index + 1)" : "시스템 팬", currentRPM: Int(current.rounded()), minimumRPM: Int(minimum.rounded()), maximumRPM: Int(maximum.rounded()), controllable: true)
        }
        if fans.isEmpty, fanDiagnostic == nil { fanDiagnostic = "FNum=\(fanCount), 팬 키 직접 탐색 결과 없음" }
        return ThermalSnapshot(sensors: temperatures, fans: fans.isEmpty ? powermetricsFans(powermetricsOutput()) : fans, fanDiagnostic: fanDiagnostic)
    }

    private static func discoverFanIndices(_ connection: io_connect_t) -> [Int] {
        guard let count = try? readValue(connection, "#KEY"), count > 0 else { return [] }
        var suffixes: [Int: Set<String>] = [:]
        for offset in 0..<min(Int(count), 16_384) {
            guard let name = try? key(at: offset, connection: connection), name.count == 4 else { continue }
            let characters = Array(name)
            guard characters[0] == "F", let index = characters[1].wholeNumberValue else { continue }
            let suffix = String(characters[2...3])
            guard suffix == "Ac" || suffix == "Mn" || suffix == "Mx" else { continue }
            suffixes[index, default: []].insert(suffix)
        }
        let required: Set<String> = ["Ac", "Mn", "Mx"]
        return suffixes.compactMap { $0.value.isSuperset(of: required) ? $0.key : nil }.sorted()
    }

    private static func powermetricsOutput() -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/powermetrics")
        process.arguments = ["--samplers", "smc", "--sample-count", "1", "--sample-rate", "500"]
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let timeout = DispatchWorkItem {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3, execute: timeout)
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            timeout.cancel()
            return process.terminationStatus == 0 ? String(data: output, encoding: .utf8) : nil
        } catch { return nil }
    }

    private static func powermetricsTemperatures(_ output: String?) -> [ThermalSensorReading] {
        guard let output,
              let regex = try? NSRegularExpression(pattern: "(?im)^\\s*([^:\\n]*temperature[^:]*)\\s*:\\s*([0-9]+(?:\\.[0-9]+)?)\\s*C") else { return [] }
        let range = NSRange(output.startIndex..<output.endIndex, in: output)
        return regex.matches(in: output, range: range).enumerated().compactMap { index, match in
            guard let nameRange = Range(match.range(at: 1), in: output), let valueRange = Range(match.range(at: 2), in: output), let value = Double(output[valueRange]) else { return nil }
            return ThermalSensorReading(id: "powermetrics-\(index)", name: String(output[nameRange]).trimmingCharacters(in: .whitespaces), value: value)
        }
    }

    private static func powermetricsFans(_ output: String?) -> [FanReading] {
        guard let output,
              let regex = try? NSRegularExpression(pattern: "(?im)^\\s*(?:(Fan[^:]*):\\s*)?([0-9]+)\\s*rpm") else { return [] }
        let range = NSRange(output.startIndex..<output.endIndex, in: output)
        return regex.matches(in: output, range: range).enumerated().compactMap { index, match in
            guard let valueRange = Range(match.range(at: 2), in: output), let rpm = Int(output[valueRange]) else { return nil }
            let name: String
            if match.range(at: 1).location != NSNotFound, let nameRange = Range(match.range(at: 1), in: output) {
                name = String(output[nameRange]).trimmingCharacters(in: .whitespaces)
            } else {
                name = "시스템 팬 \(index + 1)"
            }
            return FanReading(id: index, name: name, currentRPM: rpm, minimumRPM: 0, maximumRPM: 0, controllable: false)
        }
    }


    private static func discoverTemperatureSensors(_ connection: io_connect_t) -> [ThermalSensorReading] {
        guard let count = try? readValue(connection, "#KEY"), count > 0 else { return [] }
        var result: [ThermalSensorReading] = []
        for index in 0..<min(Int(count), 8_192) {
            guard let key = try? key(at: index, connection: connection), key.first == "T",
                  let raw = try? read(connection, key) else { continue }
            let type = dataTypeString(raw.keyInfo.dataType)
            guard type == "sp78" || type == "flt " || type == "fpe2",
                  let value = try? readValue(connection, key), (10...125).contains(value) else { continue }
            result.append(ThermalSensorReading(id: key, name: sensorName(for: key), value: value))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func sensorName(for key: String) -> String {
        let suffix = String(key.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        if key.hasPrefix("Tp") || key.hasPrefix("TC") { return "CPU · \(suffix.isEmpty ? key : suffix)" }
        if key.hasPrefix("Tg") || key.hasPrefix("TG") { return "GPU · \(suffix.isEmpty ? key : suffix)" }
        if key.hasPrefix("Tb") || key.hasPrefix("TB") { return "배터리 · \(suffix.isEmpty ? key : suffix)" }
        if key.hasPrefix("Ts") { return "시스템 · \(suffix.isEmpty ? key : suffix)" }
        return "온도 센서 · \(key)"
    }

    static func apply(_ requests: [FanControlRequest]) throws {
        controlLock.lock()
        defer { controlLock.unlock() }
        guard !requests.isEmpty, requests.count <= 8,
              Set(requests.map(\.index)).count == requests.count,
              requests.allSatisfy({ (0..<8).contains($0.index) && $0.targetRPM >= 0 }) else {
            throw Error.failed("잘못된 팬 설정 요청")
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        do {
            for request in requests.sorted(by: { $0.index < $1.index }) {
                try setFan(index: request.index, automatic: request.automatic,
                           targetRPM: request.targetRPM, deadline: deadline)
            }
        } catch {
            let original = error.localizedDescription
            do { try restoreAutomatic() }
            catch { throw Error.failed("\(original) · 자동 복구도 실패: \(error.localizedDescription)") }
            throw Error.failed("\(original) · 부분 적용을 해제하고 자동 제어로 복구했습니다.")
        }
    }

    static func setFan(index: Int, automatic: Bool, targetRPM: Int,
                       deadline: TimeInterval = ProcessInfo.processInfo.systemUptime + 30) throws {
        controlLock.lock()
        defer { controlLock.unlock() }
        guard getuid() == 0 else { throw Error.rootRequired }
        let connection = try open()
        defer { IOServiceClose(connection) }
        // Match the rounded bounds exposed to the UI. SMC often reports an
        // integral limit with a small floating-point decoding error.
        let minimum = try readValue(connection, "F\(index)Mn")
        let maximum = try readValue(connection, "F\(index)Mx")
        guard minimum >= 0, maximum <= 65_535, maximum > minimum else { throw Error.failed("팬 RPM 범위를 읽을 수 없습니다.") }
        let safeTargetRPM = min(max(Double(targetRPM), minimum), maximum)
        #if arch(arm64)
        if automatic {
            try writeFanMode(connection, index: index, value: 0, allowArbitration: true, deadline: deadline)
        } else {
            // Apple Silicon accepts the target while automatic control still
            // owns the fan, then latches that target when manual mode is set.
            do {
                try writeValue(connection, "F\(index)Tg", safeTargetRPM)
            } catch {
                // thermalmonitord can temporarily reclaim the write path.
                // Acquire manual ownership, then retry the original target.
                _ = try writeFanMode(connection, index: index, value: 1, allowArbitration: true, deadline: deadline)
                try writeValue(connection, "F\(index)Tg", safeTargetRPM)
            }
            _ = try writeFanMode(connection, index: index, value: 1, allowArbitration: true, deadline: deadline)
            try writeValue(connection, "F\(index)Tg", safeTargetRPM)
            var observedTarget = 0.0
            do {
                try FanControlWait.until(deadline: min(deadline, ProcessInfo.processInfo.systemUptime + 3)) {
                    observedTarget = try readValue(connection, "F\(index)Tg")
                    return abs(observedTarget - safeTargetRPM) <= 2
                }
            } catch {
                throw Error.failed("팬 \(index + 1) 목표 RPM 확인 실패: 요청 \(Int(safeTargetRPM)), 읽기 \(Int(observedTarget))")
            }
        }
        #else
        var mask = Int((try? readValue(connection, "FS! ")) ?? 0)
        if automatic { mask &= ~(1 << index) }
        else { try writeValue(connection, "F\(index)Tg", safeTargetRPM); mask |= 1 << index }
        try writeValue(connection, "FS! ", Double(mask))
        #endif
    }

    #if arch(arm64)
    @discardableResult
    private static func writeFanMode(_ connection: io_connect_t, index: Int, value: Double, allowArbitration: Bool,
                                     deadline: TimeInterval = ProcessInfo.processInfo.systemUptime + 30) throws -> String {
        var lastError: Swift.Error?
        // M5-family controllers commonly expose the lowercase key; earlier
        // Apple Silicon models commonly use the uppercase variant.
        for key in ["F\(index)md", "F\(index)Md"] where (try? read(connection, key)) != nil {
            // Automatic ownership can reject redundant writes after Ftst is released.
            if (try? readValue(connection, key)) == value { return key }
            do {
                try writeValue(connection, key, value)
                guard try readValue(connection, key) == value else {
                    throw Error.failed("팬 모드 적용 확인 실패: \(key)")
                }
                return key
            } catch {
                lastError = error
                guard allowArbitration else { continue }
                do {
                    if try readValue(connection, "Ftst") != 1 {
                        try writeValue(connection, "Ftst", 1)
                    }
                    try FanControlWait.until(deadline: deadline) {
                        do {
                            try writeValue(connection, key, value)
                            return try readValue(connection, key) == value
                        } catch {
                            lastError = error
                            return false
                        }
                    }
                    return key
                } catch {
                    lastError = error
                }
            }
        }
        throw lastError ?? Error.unsupported("팬 \(index + 1)의 쓰기 가능한 Apple Silicon 제어 키를 찾지 못했습니다.")
    }
    #endif

    static func restoreAutomatic() throws {
        controlLock.lock()
        defer { controlLock.unlock() }
        let deadline = ProcessInfo.processInfo.systemUptime + 35
        guard getuid() == 0 else { throw Error.rootRequired }
        let connection = try open()
        defer { IOServiceClose(connection) }
        #if arch(arm64)
        var count = 0
        var discoveryFailure: String?
        do {
            let rawCount = try readValue(connection, "FNum")
            guard rawCount.isFinite, (0...8).contains(rawCount), rawCount.rounded() == rawCount else {
                throw Error.failed("잘못된 팬 개수")
            }
            count = Int(rawCount)
        } catch { discoveryFailure = "팬 개수 확인 실패: \(error.localizedDescription)" }
        // Ftst=0 alone leaves manual fan modes latched on this M4. Clear each
        // mode while ownership is writable, then release global ownership.
        let outcome = FanAutomaticRecovery.run(count: count, deadline: deadline, reset: { index, fanDeadline in
            try writeFanMode(connection, index: index, value: 0, allowArbitration: true, deadline: fanDeadline)
        }, release: { releaseDeadline in
            // A failed read must not prevent the best-effort release write.
            if (try? readValue(connection, "Ftst")) != 0 { try writeValue(connection, "Ftst", 0) }
            try FanControlWait.until(deadline: releaseDeadline) {
                (try? readValue(connection, "Ftst")) == 0
            }
        }, verifyOwnership: {
            guard try readValue(connection, "Ftst") == 0 else { throw Error.failed("소유권이 해제되지 않았습니다.") }
        }, verifyFan: { index in
            let keys = ["F\(index)md", "F\(index)Md"].filter { (try? read(connection, $0)) != nil }
            guard !keys.isEmpty else { throw Error.failed("팬 모드 키를 읽을 수 없습니다.") }
            let modes = try keys.map { try readValue(connection, $0) }
            // Firmware may replace our zero with mode 3 after ownership release.
            // Re-read Ftst after the modes; never accept a still-latched mode 1.
            let ownership = try readValue(connection, "Ftst")
            guard FanAutomaticRecovery.isAutomatic(ownership: ownership, modes: modes) else {
                throw Error.failed("자동 소유권 확인 실패: Ftst=\(ownership), 모드=\(modes)")
            }
        })
        let failures = outcome.verificationFailures + (discoveryFailure.map { [$0] } ?? [])
        if !failures.isEmpty {
            throw Error.failed((failures + outcome.attemptFailures).joined(separator: " · "))
        }
        #else
        try writeValue(connection, "FS! ", 0)
        #endif
    }

    private static func readValue(_ connection: io_connect_t, _ key: String) throws -> Double {
        let value = try read(connection, key)
        let bytes = byteArray(value.bytes, count: Int(value.keyInfo.dataSize))
        let type = dataTypeString(value.keyInfo.dataType)
        guard let number = FanSMCValue.decode(type: type, bytes: bytes) else {
            throw Error.unsupported("SMC 키 \(key)의 데이터가 올바르지 않습니다 (\(type), \(bytes.count)바이트).")
        }
        return number
    }

    private static func writeValue(_ connection: io_connect_t, _ key: String, _ value: Double) throws {
        let existing = try read(connection, key)
        let type = dataTypeString(existing.keyInfo.dataType)
        var bytes: [UInt8]
        switch type {
        case "fpe2":
            let raw = UInt16(max(0, min(value * 4, Double(UInt16.max))))
            bytes = [UInt8(raw >> 8), UInt8(raw & 0xff)]
        case "flt ":
            var raw = Float(value)
            bytes = withUnsafeBytes(of: &raw) { Array($0) }
        case "ui8 ": bytes = [UInt8(max(0, min(value, 255)))]
        case "ui16":
            let raw = UInt16(max(0, min(value, Double(UInt16.max))))
            bytes = [UInt8(raw >> 8), UInt8(raw & 0xff)]
        case "ui32":
            let raw = UInt32(max(0, min(value, Double(UInt32.max))))
            bytes = [UInt8(raw >> 24), UInt8((raw >> 16) & 0xff), UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)]
        default: throw Error.unsupported("이 Mac은 팬 제어 형식 \(type)을 지원하지 않습니다.")
        }
        let status = key.withCString { keyPointer in
            bytes.withUnsafeBufferPointer { bytePointer in
                BMSMCWrite(connection, keyPointer, bytePointer.baseAddress, UInt32(bytes.count))
            }
        }
        guard status == 0 else { throw Error.failed("SMC 키 \(key) 쓰기 실패 (\(status))") }
    }

    private static func read(_ connection: io_connect_t, _ key: String) throws -> FanSMCParam {
        var dataType: UInt32 = 0
        var dataSize: UInt32 = 0
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = key.withCString { keyPointer in
            bytes.withUnsafeMutableBufferPointer { bytePointer in
                BMSMCRead(connection, keyPointer, &dataType, &dataSize, bytePointer.baseAddress)
            }
        }
        guard status == 0 else { throw Error.failed("SMC 키 \(key) 읽기 실패 (\(status))") }
        guard (1...32).contains(dataSize) else { throw Error.unsupported("SMC 키 \(key)가 없습니다.") }
        var output = FanSMCParam()
        output.key = fourCC(key)
        output.keyInfo.dataSize = dataSize
        output.keyInfo.dataType = dataType
        withUnsafeMutableBytes(of: &output.bytes) { $0.copyBytes(from: bytes) }
        return output
    }

    private static func key(at index: Int, connection: io_connect_t) throws -> String {
        var bytes = [CChar](repeating: 0, count: 4)
        let status = bytes.withUnsafeMutableBufferPointer { BMSMCKeyAt(connection, UInt32(index), $0.baseAddress) }
        guard status == 0 else { throw Error.failed("SMC 키 목록 읽기 실패 (\(status))") }
        return String(bytes: bytes.map { UInt8(bitPattern: $0) }, encoding: .ascii) ?? ""
    }

    private static func open() throws -> io_connect_t {
        var connection: UInt32 = 0
        guard BMSMCOpen(&connection) == 0, connection != 0 else { throw Error.unavailable }
        return connection
    }

    private static func byteArray(_ bytes: FanSMCBytes, count: Int) -> [UInt8] {
        withUnsafeBytes(of: bytes) { Array($0.prefix(count)) }
    }
    private static func fourCC(_ value: String) -> UInt32 { value.utf8.prefix(4).reduce(0) { ($0 << 8) | UInt32($1) } }
    private static func fourCCString(_ value: UInt32) -> String {
        String(bytes: [UInt8(value >> 24), UInt8((value >> 16) & 0xff), UInt8((value >> 8) & 0xff), UInt8(value & 0xff)], encoding: .ascii) ?? ""
    }
    private static func dataTypeString(_ value: UInt32) -> String {
        var bigEndian = value.bigEndian
        return withUnsafeBytes(of: &bigEndian) { String(bytes: $0, encoding: .ascii) ?? "" }
    }
}
