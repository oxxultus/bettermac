import Foundation

enum AdministratorCommand {
    static func run(_ arguments: [String]) throws { try runTogether([arguments]) }

    static func runTogether(_ commands: [[String]]) throws {
        let command = commands.map { arguments in
            arguments.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
        }.joined(separator: " && ")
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
