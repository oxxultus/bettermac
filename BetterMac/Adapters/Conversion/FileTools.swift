import Foundation

enum FileTools {
    static var executable: URL {
        #if FILE_TOOL_TESTS
        return URL(fileURLWithPath: ".build/Build/Products/Debug/BetterMac.app/Contents/Helpers/BetterMacFiles")
        #else
        return Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/BetterMacFiles")
        #endif
    }

    // Run on a detached worker. Office must finish closing its private copy on cancellation.
    static func run(_ program: URL, _ arguments: [String], failure: String, interruptible: Bool = true) throws {
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let deadline = ProcessInfo.processInfo.systemUptime + 300
        while process.isRunning {
            if (interruptible && Task.isCancelled) || ProcessInfo.processInfo.systemUptime > deadline {
                process.terminate()
                process.waitUntilExit()
                throw Task.isCancelled ? CancellationError() : ConversionError.tool(failure)
            }
            Thread.sleep(forTimeInterval: 0.06)
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else { throw ConversionError.tool(failure) }
    }

    static func archive(_ urls: [URL], unpack: Bool, in folder: URL) throws -> URL {
        guard let first = urls.first else { throw ConversionError.input }
        let fm = FileManager.default
        let scratch = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: folder, create: true)
        defer { try? fm.removeItem(at: scratch) }
        let temp = scratch.appendingPathComponent("contents")
        let reason = unpack ? "ZIP을 풀 수 없습니다. 암호, 경로, 용량 또는 손상 여부를 확인하세요."
                            : "압축할 수 없습니다. 중복 이름과 전체 크기(최대 2GB)를 확인하세요."
        try run(executable, [unpack ? "unzip" : "zip", temp.path] + urls.map(\.path), failure: reason)
        return try ConversionFiles.save(first, suffix: unpack ? "" : "zip", folder: folder,
                                        label: urls.count > 1 ? " 외 \(urls.count - 1)개" : "") {
            try fm.moveItem(at: temp, to: $0)
        }
    }

    static func numberedName(_ file: URL, prefix: String, number: Int) throws -> String {
        let stem = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stem.isEmpty, !stem.hasPrefix("."), !stem.contains(where: { "/:\\\0".contains($0) || $0.isNewline }),
              (0...999999).contains(number) else { throw ConversionError.tool("파일 이름과 시작 번호를 확인하세요.") }
        let ext = file.pathExtension
        let name = stem + String(format: "_%03d", number) + (ext.isEmpty ? "" : "." + ext)
        guard name.utf8.count <= 255 else { throw ConversionError.tool("파일 이름을 더 짧게 입력하세요.") }
        return name
    }

    static func copy(_ file: URL, in folder: URL, prefix: String, number: Int) throws -> URL {
        let dest = folder.appendingPathComponent(try numberedName(file, prefix: prefix, number: number))
        let fm = FileManager.default
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw ConversionError.unavailable
        }
        let scratch = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: folder, create: true)
        defer { try? fm.removeItem(at: scratch) }
        let temp = scratch.appendingPathComponent("copy")
        try fm.copyItem(at: file, to: temp)
        try Task.checkCancellation()
        do { try fm.moveItem(at: temp, to: dest) }
        catch CocoaError.fileWriteFileExists { throw ConversionError.tool("\(dest.lastPathComponent) 파일이 이미 있습니다.") }
        return dest
    }
}
