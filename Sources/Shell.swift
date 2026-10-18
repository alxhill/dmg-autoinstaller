import Foundation

struct InstallError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct ShellError: LocalizedError {
    let command: String
    let status: Int32
    let output: String

    var errorDescription: String? {
        let detail = output.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300)
        return "\(command) failed (exit \(status))" + (detail.isEmpty ? "" : ": \(detail)")
    }
}

/// Runs a command off the main thread and returns its combined stdout and stderr.
@discardableResult
func run(_ executable: String, _ arguments: [String], input: String? = nil) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global().async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let output = Pipe()
            let stdin = Pipe()
            process.standardOutput = output
            process.standardError = output
            process.standardInput = stdin
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
                return
            }
            if let input {
                try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            }
            try? stdin.fileHandleForWriting.close()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            let text = String(decoding: data, as: UTF8.self)
            if process.terminationStatus == 0 {
                continuation.resume(returning: text)
            } else {
                let name = URL(fileURLWithPath: executable).lastPathComponent
                continuation.resume(throwing: ShellError(command: name, status: process.terminationStatus, output: text))
            }
        }
    }
}

func log(_ message: String) {
    print("[\(Date().formatted(.iso8601))] \(message)")
}
