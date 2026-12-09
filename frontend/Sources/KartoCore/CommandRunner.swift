import Foundation

public struct CommandResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }

    public var succeeded: Bool { exitCode == 0 }
    public var combinedOutput: String {
        [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

public protocol CommandRunning: Sendable {
    func run(
        executable: String,
        arguments: [String],
        environment: [String: String]?,
        workingDirectory: URL?,
        timeoutSeconds: TimeInterval?
    ) async -> CommandResult
}

public extension CommandRunning {
    func run(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        workingDirectory: URL? = nil,
        timeoutSeconds: TimeInterval? = 30
    ) async -> CommandResult {
        await run(
            executable: executable,
            arguments: arguments,
            environment: environment,
            workingDirectory: workingDirectory,
            timeoutSeconds: timeoutSeconds
        )
    }
}

/// Safe Foundation `Process` runner with concurrent pipe draining (prevents 64 KB pipe deadlocks)
/// and optional wall-clock timeout.
public struct SystemCommandRunner: CommandRunning {
    public init() {}

    public func run(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        workingDirectory: URL? = nil,
        timeoutSeconds: TimeInterval? = 30
    ) async -> CommandResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Self.runSync(
                    executable: executable,
                    arguments: arguments,
                    environment: environment,
                    workingDirectory: workingDirectory,
                    timeoutSeconds: timeoutSeconds
                )
                continuation.resume(returning: result)
            }
        }
    }

    public static func runSync(
        executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        workingDirectory: URL? = nil,
        timeoutSeconds: TimeInterval? = 30
    ) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            process.environment = environment
        }
        if let workingDirectory {
            process.currentDirectoryURL = workingDirectory
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return CommandResult(exitCode: -1, stdout: "", stderr: error.localizedDescription)
        }

        final class Box: @unchecked Sendable {
            var data = Data()
        }
        let outBox = Box()
        let errBox = Box()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        var timedOut = false
        if let timeoutSeconds, timeoutSeconds > 0 {
            let deadline = Date().addingTimeInterval(timeoutSeconds)
            while process.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if process.isRunning {
                timedOut = true
                process.terminate()
                Thread.sleep(forTimeInterval: 0.2)
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
        } else {
            process.waitUntilExit()
        }

        process.waitUntilExit()
        _ = group.wait(timeout: .now() + 2.0)

        let stdout = String(data: outBox.data, encoding: .utf8) ?? ""
        var stderr = String(data: errBox.data, encoding: .utf8) ?? ""
        if timedOut {
            stderr = (stderr.isEmpty ? "" : stderr + "\n") + "Command timed out after \(Int(timeoutSeconds ?? 0))s."
        }
        return CommandResult(
            exitCode: timedOut ? 124 : process.terminationStatus,
            stdout: stdout,
            stderr: stderr
        )
    }
}

/// Human-readable binary byte size formatter (never fabricates values).
public enum ByteFormatter {
    public static func format(_ bytes: UInt64) -> String {
        let gib = Double(1024 * 1024 * 1024)
        let mib = Double(1024 * 1024)
        let kib = Double(1024)
        let val = Double(bytes)
        if val >= gib {
            return String(format: "%.1f GB", val / gib)
        }
        if val >= mib {
            return String(format: "%.1f MB", val / mib)
        }
        if val >= kib {
            return String(format: "%.0f KB", val / kib)
        }
        return "\(bytes) B"
    }
}
