import Foundation
import Security

enum HelperTrust {
    static let team: String? = {
        var code: SecCode?
        var source: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &source) == errSecSuccess, let source,
              SecCodeCopySigningInformation(source, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
              team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil else { return nil }
        return team
    }()

    static func requirement(for identifier: String) -> String? {
        guard let team else { return nil }
        return #"anchor apple generic and identifier "\#(identifier)" and certificate leaf[subject.OU] = "\#(team)""#
    }

    static func restrictClients(of listener: NSXPCListener) {
        guard let requirement = requirement(for: "com.bettermac.app") else {
            NSLog("BetterMac helper requires a team-signed build.")
            exit(EXIT_FAILURE)
        }
        listener.setConnectionCodeSigningRequirement(requirement)
    }
}
