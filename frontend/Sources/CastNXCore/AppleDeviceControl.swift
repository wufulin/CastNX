import Foundation

/// Metadata for a single file or directory returned by `devicectl device info files`.
public struct AppleDeviceFileEntry: Equatable, Sendable {
    public let name: String
    public let relativePath: String
    public let isDirectory: Bool
    public let sizeBytes: UInt64

    public init(name: String, relativePath: String, isDirectory: Bool, sizeBytes: UInt64) {
        self.name = name
        self.relativePath = relativePath
        self.isDirectory = isDirectory
        self.sizeBytes = sizeBytes
    }
}

/// Thin wrapper around `xcrun devicectl` for physical iPhone/iPad inspection, app installation,
/// app-container data transfer, and remote launch.
/// MIT License — adapted from LNPANDY/NX2Apple `DeviceControl.swift`.
public struct AppleDeviceControl: Sendable {
    public let runner: any CommandRunning

    public init(runner: any CommandRunning = SystemCommandRunner()) {
        self.runner = runner
    }

    public func listDevicesJSON(timeoutSeconds: TimeInterval = 15) async -> (result: CommandResult, jsonData: Data?) {
        await runJSONCommand(
            arguments: ["devicectl", "list", "devices"],
            timeoutSeconds: timeoutSeconds
        )
    }

    public func listFiles(
        deviceID: String,
        bundleID: String,
        subdirectory: String,
        timeoutSeconds: TimeInterval = 20
    ) async -> [AppleDeviceFileEntry] {
        let (res, data) = await runJSONCommand(
            arguments: [
                "devicectl", "device", "info", "files",
                "--device", deviceID,
                "--domain-type", "appDataContainer",
                "--domain-identifier", bundleID,
                "--subdirectory", subdirectory,
            ],
            timeoutSeconds: timeoutSeconds
        )
        guard res.succeeded, let data else { return [] }
        return Self.parseFilesJSON(data)
    }

    public func installApp(
        deviceID: String,
        appURL: URL,
        timeoutSeconds: TimeInterval = 300
    ) async -> CommandResult {
        await runner.run(
            executable: "/usr/bin/xcrun",
            arguments: [
                "devicectl", "device", "install", "app",
                "--device", deviceID,
                appURL.path,
            ],
            timeoutSeconds: timeoutSeconds
        )
    }

    public func copyToDevice(
        deviceID: String,
        bundleID: String,
        sourceURL: URL,
        destinationPath: String,
        timeoutSeconds: TimeInterval = 1800
    ) async -> CommandResult {
        await runner.run(
            executable: "/usr/bin/xcrun",
            arguments: [
                "devicectl", "device", "copy", "to",
                "--device", deviceID,
                "--domain-type", "appDataContainer",
                "--domain-identifier", bundleID,
                "--source", sourceURL.path,
                "--destination", destinationPath,
            ],
            timeoutSeconds: timeoutSeconds
        )
    }

    public func copyFromDevice(
        deviceID: String,
        bundleID: String,
        sourcePath: String,
        destinationURL: URL,
        timeoutSeconds: TimeInterval = 120
    ) async -> CommandResult {
        await runner.run(
            executable: "/usr/bin/xcrun",
            arguments: [
                "devicectl", "device", "copy", "from",
                "--device", deviceID,
                "--domain-type", "appDataContainer",
                "--domain-identifier", bundleID,
                "--source", sourcePath,
                "--destination", destinationURL.path,
            ],
            timeoutSeconds: timeoutSeconds
        )
    }

    public func launchApp(
        deviceID: String,
        bundleID: String,
        childEnvironment: [String: String] = [:],
        timeoutSeconds: TimeInterval = 30
    ) async -> CommandResult {
        var env = ProcessInfo.processInfo.environment
        for (k, v) in childEnvironment {
            env["DEVICECTL_CHILD_\(k)"] = v
        }
        return await runner.run(
            executable: "/usr/bin/xcrun",
            arguments: [
                "devicectl", "device", "process", "launch",
                "--device", deviceID,
                bundleID,
            ],
            environment: env,
            timeoutSeconds: timeoutSeconds
        )
    }

    /// Parses `devicectl device info files --json-output` into flat entries.
    public static func parseFilesJSON(_ data: Data) -> [AppleDeviceFileEntry] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let files = result["files"] as? [[String: Any]] else {
            return []
        }
        return files.compactMap { item in
            guard let name = item["name"] as? String else { return nil }
            let rel = (item["relativePath"] as? String) ?? name
            let isDir = (item["isDirectory"] as? Bool) ?? false
            let resources = item["resources"] as? [String: Any]
            let size: UInt64
            if let num = resources?["fileSize"] as? NSNumber {
                size = num.uint64Value
            } else if let num = item["fileSize"] as? NSNumber {
                size = num.uint64Value
            } else {
                size = 0
            }
            return AppleDeviceFileEntry(name: name, relativePath: rel, isDirectory: isDir, sizeBytes: size)
        }
    }

    private func runJSONCommand(
        arguments: [String],
        timeoutSeconds: TimeInterval
    ) async -> (result: CommandResult, jsonData: Data?) {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("castnx-devicectl-\(UUID().uuidString).json", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: tmp) }

        var fullArgs = arguments
        fullArgs.append(contentsOf: ["--json-output", tmp.path])
        let res = await runner.run(
            executable: "/usr/bin/xcrun",
            arguments: fullArgs,
            timeoutSeconds: timeoutSeconds
        )
        let data = try? Data(contentsOf: tmp)
        return (res, data)
    }
}
