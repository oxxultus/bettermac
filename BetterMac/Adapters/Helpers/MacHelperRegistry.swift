import BetterMacDomain
import BetterMacApplication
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
    // 0.5.0 could already be running an in-bundle job under the original label.
    // Retain that registration. A separate label allows pre-approval alongside a legacy job.
    private var bundledLabel: String {
        let next = BundledHelper.label(for: label)
        if hasLegacyFiles { return next }
        let status = SMAppService.daemon(plistName: next + ".plist").status
        if status == .enabled || status == .requiresApproval { return next }
        let previous = SMAppService.daemon(plistName: label + ".plist").status
        return previous == .enabled || previous == .requiresApproval ? label : next
    }
    var connectionLabel: String { hasLegacyFiles ? label : bundledLabel }
    fileprivate var service: SMAppService { .daemon(plistName: bundledLabel + ".plist") }

    var hasLegacyFiles: Bool {
        FileManager.default.fileExists(atPath: installed.path) || FileManager.default.fileExists(atPath: daemon.path)
    }

    var state: HelperState {
        hasLegacyFiles ? .enabled : bundledState
    }

    var bundledState: HelperState {
        guard HelperTrust.team != nil else { return .notInstalled }
        let name = bundledLabel + ".plist"
        switch SMAppService.daemon(plistName: name).status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notRegistered: return .notInstalled
        case .notFound:
            // macOS can report a missing background-task record before first registration.
            let plist = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LaunchDaemons/").appendingPathComponent(name)
            guard FileManager.default.isReadableFile(atPath: plist.path),
                  FileManager.default.isExecutableFile(atPath: bundled.path) else {
                return .unavailable("내장 헬퍼 파일을 찾을 수 없습니다.")
            }
            return .notInstalled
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
        // A healthy standalone daemon remains usable until its replacement is approved.
        return hasLegacyFiles ? local < (self == .fan ? 13 : 8) : local < offered
    }

    private static func failure(_ reason: String) -> NSError {
        NSError(domain: "BetterMac.Helper", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
    }

    fileprivate func legacyRemoval(handingOff: Bool) throws -> [String] {
        guard let rule = HelperTrust.requirement(for: "com.bettermac.app"),
              let scriptURL = Bundle.main.url(forResource: "maintain-helper", withExtension: "sh") else {
            throw Self.failure("기존 헬퍼 정리 도구를 찾을 수 없습니다.")
        }
        let script = try String(contentsOf: scriptURL, encoding: .utf8)
        guard Self.verifiedInfo(at: Bundle.main.bundleURL, requirement: rule) != nil else {
            throw Self.failure("앱 서명을 확인할 수 없습니다.")
        }
        return ["/bin/sh", "-c", script, "maintain-helper",
                handingOff ? "handoff" : "remove", label]
    }

    fileprivate func verifyBundle() throws -> Int {
        guard Self.canManage, let appRule = HelperTrust.requirement(for: "com.bettermac.app"),
              Self.verifiedInfo(at: Bundle.main.bundleURL, requirement: appRule) != nil,
              let revision = revision(at: bundled) else {
            throw Self.failure("서명된 BetterMac을 응용 프로그램 폴더에서 실행하세요.")
        }
        if hasLegacyFiles, FileManager.default.fileExists(atPath: installed.path) {
            guard let current = self.revision(at: installed), current <= revision else {
                throw Self.failure("기존 헬퍼의 서명과 버전을 확인하세요.")
            }
        }
        guard revision >= (installedRevision ?? 0) else { throw Self.failure("더 최신 헬퍼가 설치되어 있습니다.") }
        return revision
    }

    fileprivate func registerBundled() throws {
        let offered = try verifyBundle()
        let daemon = service
        if daemon.status == .requiresApproval { throw Self.failure("시스템 설정에서 BetterMac을 승인하세요.") }
        do { try daemon.register() }
        catch {
            if daemon.status != .requiresApproval {
                let detail = error as NSError
                throw Self.failure("\(title) 등록 오류 · \(detail.domain) \(detail.code) · \(detail.localizedDescription)")
            }
        }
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
    func bundledState(of helper: HelperKind) -> HelperState { helper.bundledState }
    func removeLegacy(_ helpers: [HelperKind], handingOff: Bool) throws {
        try AdministratorCommand.runTogether(helpers.map { try $0.legacyRemoval(handingOff: handingOff) })
    }

    func unregister(_ helper: HelperKind) async throws {
        try await helper.service.unregister()
        UserDefaults.standard.removeObject(forKey: helper.registrationKey)
    }

    func register(_ helper: HelperKind) throws { try helper.registerBundled() }
    func state(of helper: HelperKind) -> HelperState { helper.state }
    func needsUpdate(_ helper: HelperKind) -> Bool { helper.updateAvailable }
}
