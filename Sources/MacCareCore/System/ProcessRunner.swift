import Foundation

/// Result of running an external command.
public struct ProcessResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool

    public var succeeded: Bool { exitCode == 0 && !timedOut }
}

public enum ProcessRunnerError: Error, Equatable {
    case executableNotFound(String)
    case launchFailed(String)
}

/// Thin async wrapper around `Process` with a timeout and captured output.
/// Arguments are passed as an array — never through a shell — so paths with spaces or quotes are safe.
public enum ProcessRunner {
    public static func run(
        _ executable: String,
        _ arguments: [String] = [],
        timeout: TimeInterval = 60
    ) async throws -> ProcessResult {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw ProcessRunnerError.executableNotFound(executable)
        }

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try runSync(executable, arguments, timeout: timeout))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Blocking variant; call off the main thread.
    public static func runSync(
        _ executable: String,
        _ arguments: [String] = [],
        timeout: TimeInterval = 60
    ) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        // Drain pipes concurrently so large outputs can't deadlock the child.
        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global().async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        do {
            try process.run()
        } catch {
            throw ProcessRunnerError.launchFailed(error.localizedDescription)
        }

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }

        var timedOut = false
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if finished.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                process.waitUntilExit()
            }
        }
        group.wait()

        return ProcessResult(
            exitCode: process.terminationStatus,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self),
            timedOut: timedOut
        )
    }
}

/// Runs a shell command with administrator rights via the standard macOS password prompt.
/// Used for maintenance tasks such as flushing DNS or reindexing Spotlight.
/// Only call with commands built from constants inside the app — never with user-typed text.
public enum PrivilegedRunner {
    public static func run(shellCommand: String, prompt: String, timeout: TimeInterval = 300) async throws -> ProcessResult {
        let script = "do shell script \(appleScriptQuoted(shellCommand)) with prompt \(appleScriptQuoted(prompt)) with administrator privileges"
        return try await ProcessRunner.run("/usr/bin/osascript", ["-e", script], timeout: timeout)
    }

    /// Quotes a string as an AppleScript string literal.
    public static func appleScriptQuoted(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
