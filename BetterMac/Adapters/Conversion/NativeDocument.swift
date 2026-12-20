import AppKit

enum OfficeEngine: String, CaseIterable {
    case automatic = "자동", embedded = "내장 엔진"
}

enum NativeDocument: String, CaseIterable {
    case excel = "Excel", powerpoint = "PowerPoint", word = "Word", hangul = "한글"

    init?(_ url: URL) {
        switch url.pathExtension.lowercased() {
        case "xls", "xlsx": self = .excel
        case "ppt", "pptx": self = .powerpoint
        case "doc", "docx": self = .word
        case "hwp", "hwpx": self = .hangul
        default: return nil
        }
    }

    private var bundleID: String { "com.microsoft." + (self == .powerpoint ? "Powerpoint" : rawValue) }
    var installed: Bool { self == .hangul || NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }

    static func isLegacy(_ source: URL) -> Bool {
        ["xls", "ppt", "doc"].contains(source.pathExtension.lowercased())
    }

    func useEmbedded(_ source: URL, engine: OfficeEngine, installed: Bool) -> Bool {
        self == .hangul || (!Self.isLegacy(source) && (engine == .embedded || !installed))
    }

    func export(_ source: URL, in scratch: URL, engine: OfficeEngine) throws -> URL {
        let attrs = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard attrs.isRegularFile == true, attrs.isSymbolicLink != true else { throw ConversionError.unavailable }
        let id = UUID().uuidString
        let pdf = scratch.appendingPathComponent(id + ".pdf")
        let available = installed
        if useEmbedded(source, engine: engine, installed: available) {
            try FileTools.run(FileTools.executable, [self == .hangul ? "hwp" : "office", pdf.path, source.path],
                              failure: "\(rawValue) 문서를 렌더링하지 못했습니다. 문서 잠금, 지원 요소와 크기(최대 128MB)를 확인하세요.")
        } else {
            guard available else { throw ConversionError.tool("구형 문서를 열려면 Microsoft \(rawValue)이 필요합니다.") }
            let copy = scratch.appendingPathComponent(id).appendingPathExtension(source.pathExtension)
            try FileManager.default.copyItem(at: source, to: copy)
            defer { try? FileManager.default.removeItem(at: copy) }
            do {
                try FileTools.run(URL(fileURLWithPath: "/usr/bin/osascript"),
                                  ["-e", script, copy.resolvingSymlinksInPath().path,
                                   pdf.resolvingSymlinksInPath().path, copy.lastPathComponent],
                                  failure: "\(rawValue) 내보내기 실패. 자동화 권한, 잠금과 인쇄 설정을 확인하세요.",
                                  interruptible: false)
            } catch is CancellationError { throw CancellationError() }
            catch {
                if Self.isLegacy(source) { throw error }
                throw ConversionError.nativeExport(error.localizedDescription)
            }
        }
        guard let document = CGPDFDocument(pdf as CFURL), document.numberOfPages > 0, document.isUnlocked else {
            if self != .hangul, engine == .automatic, available, !Self.isLegacy(source) {
                throw ConversionError.nativeExport("\(rawValue)에서 유효한 PDF를 만들지 못했습니다.")
            }
            throw ConversionError.tool("PDF 페이지를 읽을 수 없습니다.")
        }
        return pdf
    }

    // File names are arguments, never executable script. Address only the unique scratch document.
    var script: String {
        let save: String, item: String
        switch self {
        case .excel:
            item = "workbook"
            save = "save tempDoc in destFile as PDF file format"
        case .powerpoint:
            item = "presentation"
            save = "save tempDoc in destFile as save as PDF"
        case .word:
            item = "document"
            save = "save tempDoc in destFile as format PDF"
        case .hangul: return ""
        }
        return """
        on run argv
            set srcPath to item 1 of argv
            set destPath to item 2 of argv
            set tempName to item 3 of argv
            set srcFile to (POSIX file srcPath) as alias
            set destFile to POSIX file destPath
            with timeout of 90 seconds
                tell application id "\(bundleID)"
                    set oldSecurity to automation security
                    try
                        if oldSecurity is not missing value then set automation security to msoAutomationSecurityForceDisable
                        open srcFile
                        if oldSecurity is not missing value then set automation security to oldSecurity
                        set tempDoc to \(item) tempName
                        \(save)
                        close tempDoc saving no
                    on error reason number errNum
                        try
                            if oldSecurity is not missing value then set automation security to oldSecurity
                        end try
                        try
                            close \(item) tempName saving no
                        end try
                        error reason number errNum
                    end try
                end tell
            end timeout
        end run
        """
    }
}
