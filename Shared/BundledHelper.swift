import Foundation

enum BundledHelper {
    static func label(for original: String) -> String { original + ".bundled" }

    /// A staged job may start before macOS has retired the old process. It must not
    /// touch SMC, IOHID or power assertions while the old installation owns them.
    static func waitForHandoff(_ original: String) -> String {
        guard ProcessInfo.processInfo.environment["BETTERMAC_BUNDLED"] == "1" else { return original }
        let files = ["/Library/PrivilegedHelperTools/\(original)",
                     "/Library/LaunchDaemons/\(original).plist",
                     "/Library/PrivilegedHelperTools/.\(original).transaction"]
        while files.contains(where: FileManager.default.fileExists(atPath:)) {
            Thread.sleep(forTimeInterval: 1)
        }
        return label(for: original)
    }
}
