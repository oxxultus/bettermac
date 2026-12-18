import CryptoKit
import Foundation
import Security

enum HelperInstallation {
    case battery, fan

    private var label: String { self == .battery ? batteryHelperMachService : fanHelperMachService }
    private var executable: String { self == .battery ? "BetterMacBatteryHelper" : "BetterMacFanHelper" }
    private var identifier: String { self == .battery ? "com.bettermac.battery-helper" : "com.bettermac.fan-helper" }
    private var installed: URL { URL(fileURLWithPath: "/Library/PrivilegedHelperTools/\(label)") }
    private var daemon: URL { URL(fileURLWithPath: "/Library/LaunchDaemons/\(label).plist") }
    private var bundled: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LaunchServices/\(executable)") }
    private var manifest: URL? { Bundle.main.url(forResource: label, withExtension: "plist") }

    var state: BatteryHelperState {
        FileManager.default.fileExists(atPath: installed.path) || FileManager.default.fileExists(atPath: daemon.path)
            ? .enabled : .notInstalled
    }

    private func revision(at url: URL) -> Int? {
        guard let requirement = HelperTrust.requirement(for: identifier),
              let info = Self.verifiedInfo(at: url, requirement: requirement),
              let plist = info[kSecCodeInfoPList as String] as? [String: Any],
              let version = plist["CFBundleVersion"] as? String else { return nil }
        return Int(version)
    }

    private static func verifiedInfo(at url: URL, requirement: String) -> [String: Any]? {
        var signature: SecStaticCode?
        var rule: SecRequirement?
        var info: CFDictionary?
        guard SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess,
              SecStaticCodeCreateWithPath(url as CFURL, [], &signature) == errSecSuccess, let signature,
              SecStaticCodeCheckValidity(signature, [], rule) == errSecSuccess,
              SecCodeCopySigningInformation(signature, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
        else { return nil }
        return info as? [String: Any]
    }

    var installedRevision: Int? {
        guard let manifest, let expected = try? Data(contentsOf: manifest),
              (try? Data(contentsOf: daemon)) == expected,
              FileManager.default.isExecutableFile(atPath: installed.path) else { return nil }
        return revision(at: installed)
    }

    var updateAvailable: Bool {
        guard state == .enabled else { return false }
        guard let local = revision(at: installed), let offered = revision(at: bundled) else { return true }
        if local != offered { return local < offered }
        guard let manifest, let expected = try? Data(contentsOf: manifest) else { return true }
        return !FileManager.default.isExecutableFile(atPath: installed.path) || (try? Data(contentsOf: daemon)) != expected
    }

    private static func failure(_ reason: String) -> NSError {
        NSError(domain: "BetterMac.Helper", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
    }

    func maintain(install: Bool) throws {
        guard let rule = HelperTrust.requirement(for: identifier),
              let appRule = HelperTrust.requirement(for: "com.bettermac.app"),
              let scriptURL = Bundle.main.url(forResource: "maintain-helper", withExtension: "sh")
        else { throw Self.failure("앱과 헬퍼에 동일한 Apple 개발팀 서명이 필요합니다.") }
        let script = try String(contentsOf: scriptURL, encoding: .utf8)
        var arguments = [install ? "install" : "remove", label]
        if install {
            guard let manifest, let offered = revision(at: bundled) else {
                throw Self.failure("내장 헬퍼의 서명 또는 버전을 확인할 수 없습니다.")
            }
            if let current = revision(at: installed), current > offered {
                throw Self.failure("더 최신 헬퍼가 설치되어 있습니다. 앱을 먼저 업데이트하세요.")
            }
            let files = [bundled, manifest]
            arguments += files.map(\.path)
            arguments += try files.map { url in
                SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
            }
            arguments.append(rule)
        }
        guard Self.verifiedInfo(at: Bundle.main.bundleURL, requirement: appRule) != nil else {
            throw Self.failure("앱 서명 확인에 실패했습니다. 앱을 다시 설치하세요.")
        }
        try AdministratorCommand.run(["/bin/sh", "-c", script, "maintain-helper"] + arguments)
    }
}

enum AdministratorCommand {
    static func run(_ arguments: [String]) throws {
        let command = arguments.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", """
            on run argv
                try
                    do shell script (item 1 of argv) with administrator privileges
                on error number -128
                    return "cancelled"
                end try
            end run
            """, command]
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        process.waitUntilExit()
        if output == "cancelled" { throw CocoaError(.userCancelled) }
        guard process.terminationStatus == 0 else {
            throw ServiceError(output.isEmpty ? "관리자 작업을 완료하지 못했습니다." : output)
        }
    }
}
