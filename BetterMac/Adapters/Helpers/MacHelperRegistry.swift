import BetterMacDomain
import BetterMacApplication
import CryptoKit
import Foundation
import Security
import ServiceManagement

extension HelperKind {
    private var label: String { self == .battery ? batteryHelperMachService : fanHelperMachService }
    private var executable: String { self == .battery ? "BetterMacBatteryHelper" : "BetterMacFanHelper" }
    private var identifier: String { self == .battery ? "com.bettermac.battery-helper" : "com.bettermac.fan-helper" }
    private var installed: URL { URL(fileURLWithPath: "/Library/PrivilegedHelperTools/\(label)") }
    private var daemon: URL { URL(fileURLWithPath: "/Library/LaunchDaemons/\(label).plist") }
    private var bundled: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LaunchServices/\(executable)") }
    private var manifest: URL? { Bundle.main.url(forResource: label, withExtension: "plist") }

    fileprivate var registrationKey: String { "BundledHelperRevision." + label }
    fileprivate var service: SMAppService { .daemon(plistName: label + ".plist") }
    var hasLegacyFiles: Bool {
        FileManager.default.fileExists(atPath: installed.path) || FileManager.default.fileExists(atPath: daemon.path)
    }

    var state: HelperState {
        if hasLegacyFiles { return .enabled }
        guard HelperTrust.team != nil else { return .notInstalled }
        switch service.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notRegistered: return .notInstalled
        case .notFound: return .unavailable("내장 헬퍼를 찾을 수 없습니다.")
        @unknown default: return .unavailable("등록 상태 확인 필요")
        }
    }

    static var canManage: Bool {
        let app = Bundle.main.bundleURL.standardizedFileURL
        return HelperTrust.team != nil && app.deletingLastPathComponent().path == "/Applications"
            && app.resolvingSymlinksInPath().path == app.path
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
        if !hasLegacyFiles {
            guard state == .enabled else { return nil }
            let saved = UserDefaults.standard.integer(forKey: registrationKey)
            return saved > 0 ? saved : revision(at: bundled)
        }
        guard let manifest, let expected = try? Data(contentsOf: manifest),
              (try? Data(contentsOf: daemon)) == expected,
              FileManager.default.isExecutableFile(atPath: installed.path) else { return nil }
        return revision(at: installed)
    }

    var updateAvailable: Bool {
        guard state == .enabled else { return false }
        guard let local = installedRevision, let offered = revision(at: bundled) else { return true }
        return local < offered
    }

    private static func failure(_ reason: String) -> NSError {
        NSError(domain: "BetterMac.Helper", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
    }

    fileprivate func legacyCommand(install: Bool) throws -> [String] {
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
        return ["/bin/sh", "-c", script, "maintain-helper"] + arguments
    }

    fileprivate func verifyBundle() throws -> Int {
        guard Self.canManage, let appRule = HelperTrust.requirement(for: "com.bettermac.app"),
              Self.verifiedInfo(at: Bundle.main.bundleURL, requirement: appRule) != nil,
              let revision = revision(at: bundled) else {
            throw Self.failure("서명된 BetterMac을 응용 프로그램 폴더에서 실행하세요.")
        }
        guard revision >= (installedRevision ?? 0) else { throw Self.failure("더 최신 헬퍼가 설치되어 있습니다.") }
        return revision
    }

    fileprivate func registerBundled() throws {
        let offered = try verifyBundle()
        let daemon = service
        if daemon.status == .requiresApproval { throw Self.failure("시스템 설정에서 BetterMac을 승인하세요.") }
        do { try daemon.register() }
        catch { if daemon.status != .requiresApproval { throw error } }
        guard daemon.status == .enabled || daemon.status == .requiresApproval else {
            throw Self.failure("\(title) 헬퍼 등록을 확인하지 못했습니다.")
        }
        UserDefaults.standard.set(offered, forKey: registrationKey)
    }

    var automaticUpdateAvailable: Bool {
        state == .enabled && canAutoUpdate(installed: installedRevision, offered: revision(at: bundled), legacy: hasLegacyFiles)
    }

    static func trashVerifiedApplication() throws {
        guard canManage, let rule = HelperTrust.requirement(for: "com.bettermac.app"),
              verifiedInfo(at: Bundle.main.bundleURL, requirement: rule) != nil else {
            throw failure("설치된 앱의 위치와 서명을 다시 확인하세요.")
        }
        try FileManager.default.trashItem(at: Bundle.main.bundleURL, resultingItemURL: nil)
    }
}

struct MacHelperRegistry: HelperEnvironment {
    var hasTeam: Bool { HelperTrust.team != nil }
    var canManage: Bool { HelperKind.canManage }
    func canAutoUpdate(_ kind: HelperKind) -> Bool { kind.automaticUpdateAvailable }
    func openApprovalSettings() { SMAppService.openSystemSettingsLoginItems() }
    func trashVerifiedApplication() throws { try HelperKind.trashVerifiedApplication() }

    func verify(_ helper: HelperKind) throws { _ = try helper.verifyBundle() }
    func isLegacy(_ helper: HelperKind) -> Bool { helper.hasLegacyFiles }
    func maintainLegacy(_ helpers: [HelperKind], install: Bool) throws {
        try AdministratorCommand.runTogether(helpers.map { try $0.legacyCommand(install: install) })
    }

    func unregister(_ helper: HelperKind) async throws {
        try await helper.service.unregister()
        UserDefaults.standard.removeObject(forKey: helper.registrationKey)
    }

    func register(_ helper: HelperKind) throws { try helper.registerBundled() }
    func state(of helper: HelperKind) -> HelperState { helper.state }
    func needsUpdate(_ helper: HelperKind) -> Bool { helper.updateAvailable }
}
