import Foundation

public enum AppleDeviceTransport: String, Codable, Equatable, Sendable {
    case wired
    case wifi
    case unknown

    public var badgeLabel: String {
        switch self {
        case .wired: return "USB 有线"
        case .wifi: return "Wi-Fi 无线"
        case .unknown: return "已连接"
        }
    }
}

public struct AppleDeviceInfo: Identifiable, Equatable, Codable, Sendable {
    public let id: String            // CoreDevice identifier UUID
    public let udid: String          // Hardware UDID (e.g. 00008120-0011223344556677)
    public let name: String          // User device name (e.g. "My iPhone")
    public let modelName: String     // Marketing name (e.g. "iPhone 15")
    public let productType: String   // e.g. "iPhone15,4"
    public let osVersion: String     // e.g. "27.2.1"
    public let transport: AppleDeviceTransport
    public let developerModeEnabled: Bool
    public let isPaired: Bool

    public init(
        id: String,
        udid: String,
        name: String,
        modelName: String,
        productType: String,
        osVersion: String,
        transport: AppleDeviceTransport,
        developerModeEnabled: Bool,
        isPaired: Bool
    ) {
        self.id = id
        self.udid = udid
        self.name = name
        self.modelName = modelName
        self.productType = productType
        self.osVersion = osVersion
        self.transport = transport
        self.developerModeEnabled = developerModeEnabled
        self.isPaired = isPaired
    }

    public var osMajorVersion: Int {
        Int(osVersion.split(separator: ".").first ?? "") ?? 0
    }

    public var isOS26OrNewer: Bool {
        osMajorVersion >= 26
    }

    public var displayName: String {
        if modelName.isEmpty || modelName.lowercased() == name.lowercased() {
            return name
        }
        return "\(modelName)（\(name)）"
    }

    /// Best-effort indicator for whether this device GPU supports native hardware BC textures (A17 Pro / M1+).
    /// Older chips like A16 (iPhone 15 / 14 Pro) automatically use CastNX's GPU BC->ASTC 4x4 transcoder.
    public var usesBCToASTCTranscode: Bool {
        if productType.hasPrefix("iPhone") {
            let suffix = productType.dropFirst("iPhone".count)
            let parts = suffix.split(separator: ",")
            let major = Int(parts.first ?? "") ?? 0
            // iPhone16,* = iPhone 15 Pro (A17 Pro, native BC); iPhone15,* and older = A16 or earlier
            return major > 0 && major < 16
        }
        return false
    }
}

public struct AppleSigningTeam: Identifiable, Equatable, Codable, Sendable {
    public let id: String                  // 10-char Team ID (OU)
    public let displayName: String         // Organization or personal Apple ID label
    public let identityName: String        // Full Keychain identity CN
    public let supportsIncreasedMemory: Bool

    public init(
        id: String,
        displayName: String,
        identityName: String,
        supportsIncreasedMemory: Bool
    ) {
        self.id = id
        self.displayName = displayName
        self.identityName = identityName
        self.supportsIncreasedMemory = supportsIncreasedMemory
    }

    public var badgeLabel: String {
        supportsIncreasedMemory ? "付费团队 · 大内存已开" : "个人开发团队"
    }
}

public enum AppleDeviceConnectionState: Equatable, Sendable {
    case noXcode
    case noDevice
    case needsPairing(AppleDeviceInfo)
    case needsDeveloperMode(AppleDeviceInfo)
    case osTooOld(AppleDeviceInfo)
    case ready([AppleDeviceInfo])

    public var readyDevices: [AppleDeviceInfo] {
        if case .ready(let list) = self { return list }
        return []
    }

    public var message: String {
        switch self {
        case .noXcode:
            return "未检测到 Xcode 与 devicectl，请先安装 Xcode（含 iOS 26+ SDK）"
        case .noDevice:
            return "未检测到已连接的 iPhone / iPad（支持 USB 或同 Wi-Fi 配对）"
        case .needsPairing(let d):
            return "「\(d.displayName)」尚未信任这台 Mac，请解锁设备并点击「信任此电脑」"
        case .needsDeveloperMode(let d):
            return "「\(d.displayName)」未开启开发者模式，请在 设置 → 隐私与安全性 → 开发者模式 中开启"
        case .osTooOld(let d):
            return "「\(d.displayName)」当前为 iOS \(d.osVersion)，CastNX iOS 共享壳需要 iOS 26 及以上系统"
        case .ready(let list):
            if let first = list.first {
                return "\(first.displayName) · iOS \(first.osVersion)"
            }
            return "已就绪"
        }
    }
}

/// Discovers connected physical iOS devices via `xcrun devicectl` and available Apple Development signing teams
/// via Keychain + Xcode provisioning profiles.
/// MIT License — adapted from LNPANDY/NX2Apple `Devices.swift` and `XcodeSelection.swift`.
public struct AppleDeviceDiscovery: Sendable {
    public let runner: any CommandRunning
    public let control: AppleDeviceControl

    public init(runner: any CommandRunning = SystemCommandRunner()) {
        self.runner = runner
        self.control = AppleDeviceControl(runner: runner)
    }

    public func probeDevices() async -> AppleDeviceConnectionState {
        let findRes = await runner.run(executable: "/usr/bin/xcrun", arguments: ["--find", "devicectl"], timeoutSeconds: 8)
        guard findRes.succeeded else { return .noXcode }

        let (res, data) = await control.listDevicesJSON(timeoutSeconds: 15)
        guard res.succeeded, let data else { return .noDevice }
        let all = Self.parseDevicectlDevicesJSON(data)
        guard !all.isEmpty else { return .noDevice }

        let ready = all.filter { $0.isPaired && $0.developerModeEnabled && $0.isOS26OrNewer }
        if !ready.isEmpty {
            let sorted = ready.sorted { lhs, rhs in
                if lhs.transport != rhs.transport {
                    return lhs.transport == .wired
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            return .ready(sorted)
        }

        if let unpaired = all.first(where: { !$0.isPaired }) {
            return .needsPairing(unpaired)
        }
        if let noDevMode = all.first(where: { !$0.developerModeEnabled }) {
            return .needsDeveloperMode(noDevMode)
        }
        if let old = all.first(where: { !$0.isOS26OrNewer }) {
            return .osTooOld(old)
        }
        return .noDevice
    }

    /// Parses `xcrun devicectl list devices --json-output` JSON data into physical iPhone / iPad entries.
    public static func parseDevicectlDevicesJSON(_ data: Data) -> [AppleDeviceInfo] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let devices = result["devices"] as? [[String: Any]] else {
            return []
        }

        var parsed: [AppleDeviceInfo] = []
        for entry in devices {
            let hw = entry["hardwareProperties"] as? [String: Any] ?? [:]
            let platform = (hw["platform"] as? String ?? "").lowercased()
            let deviceType = (hw["deviceType"] as? String ?? "").lowercased()
            guard platform == "ios" || deviceType == "iphone" || deviceType == "ipad" else {
                continue
            }
            let props = entry["deviceProperties"] as? [String: Any] ?? [:]
            let conn = entry["connectionProperties"] as? [String: Any] ?? [:]
            let visibility = (entry["visibilityClass"] as? String ?? "").lowercased()
            let tunnelState = (conn["tunnelState"] as? String ?? "").lowercased()
            let pairingState = (conn["pairingState"] as? String ?? "").lowercased()
            let transportRaw = (conn["transportType"] as? String ?? "").lowercased()

            // Skip disconnected/unavailable historical records when neither wired nor reachable over tunnel.
            if tunnelState == "unavailable" && transportRaw.isEmpty && visibility == "default" {
                continue
            }

            let id = (entry["identifier"] as? String) ?? (hw["udid"] as? String) ?? ""
            let udid = (hw["udid"] as? String) ?? id
            guard !id.isEmpty else { continue }

            let name = (props["name"] as? String) ?? "iOS Device"
            let modelName = (hw["marketingName"] as? String) ?? (hw["productType"] as? String) ?? "iPhone"
            let productType = (hw["productType"] as? String) ?? ""
            let osVersion = (props["osVersionNumber"] as? String) ?? "0.0"
            let devMode = (props["developerModeStatus"] as? String ?? "").lowercased() == "enabled"
            let isPaired = pairingState == "paired" || tunnelState == "connected"

            let transport: AppleDeviceTransport
            if transportRaw.contains("wired") || transportRaw.contains("usb") {
                transport = .wired
            } else if transportRaw.contains("localnetwork") || transportRaw.contains("wifi") {
                transport = .wifi
            } else {
                transport = .unknown
            }

            parsed.append(AppleDeviceInfo(
                id: id,
                udid: udid,
                name: name,
                modelName: modelName,
                productType: productType,
                osVersion: osVersion,
                transport: transport,
                developerModeEnabled: devMode,
                isPaired: isPaired
            ))
        }
        return parsed
    }

    /// Discovers Apple Development signing teams from the macOS Keychain and annotates Increased Memory capability
    /// from local Xcode provisioning profiles.
    public func discoverSigningTeams(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) async -> [AppleSigningTeam] {
        let listed = await runner.run(
            executable: "/usr/bin/security",
            arguments: ["find-identity", "-v", "-p", "codesigning"],
            timeoutSeconds: 10
        )
        guard listed.succeeded else { return [] }

        let identities = Self.parseCodeSigningIdentities(listed.stdout)
        guard !identities.isEmpty else { return [] }

        let profileCaps = await scanProvisioningProfileCapabilities(homeDirectory: homeDirectory)
        var teamsByID: [String: AppleSigningTeam] = [:]

        for identity in identities {
            let certRes = await runner.run(
                executable: "/usr/bin/security",
                arguments: ["find-certificate", "-c", identity, "-p"],
                timeoutSeconds: 8
            )
            guard certRes.succeeded, !certRes.stdout.isEmpty else { continue }
            let subjRes = await runner.run(
                executable: "/bin/sh",
                arguments: ["-c", "printf '%s' \"$CASTNX_CERT_PEM\" | /usr/bin/openssl x509 -noout -subject"],
                environment: ["CASTNX_CERT_PEM": certRes.stdout],
                timeoutSeconds: 8
            )
            guard subjRes.succeeded, let teamID = Self.extractTeamID(fromOpenSSLSubject: subjRes.stdout) else {
                continue
            }
            let cap = profileCaps[teamID]
            let displayName = cap?.teamName ?? Self.extractFriendlyName(fromIdentity: identity)
            let supportsMem = cap?.increasedMemory ?? false
            let existing = teamsByID[teamID]
            if existing == nil || (supportsMem && !(existing?.supportsIncreasedMemory ?? false)) {
                teamsByID[teamID] = AppleSigningTeam(
                    id: teamID,
                    displayName: displayName,
                    identityName: identity,
                    supportsIncreasedMemory: supportsMem
                )
            }
        }

        return teamsByID.values.sorted { lhs, rhs in
            if lhs.supportsIncreasedMemory != rhs.supportsIncreasedMemory {
                return lhs.supportsIncreasedMemory && !rhs.supportsIncreasedMemory
            }
            return lhs.id < rhs.id
        }
    }

    public static func parseCodeSigningIdentities(_ stdout: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for line in stdout.split(whereSeparator: \.isNewline) {
            let s = String(line)
            guard let openQ = s.firstIndex(of: "\""),
                  let closeQ = s.lastIndex(of: "\""),
                  closeQ > openQ else { continue }
            let name = String(s[s.index(after: openQ)..<closeQ])
            if (name.hasPrefix("Apple Development:") || name.hasPrefix("iPhone Developer:")) && !seen.contains(name) {
                seen.insert(name)
                result.append(name)
            }
        }
        return result
    }

    public static func extractTeamID(fromOpenSSLSubject subject: String) -> String? {
        let pattern = #"(?:^|[,/\s])OU\s*=\s*([A-Z0-9]{10})(?=$|[,/\s])"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: subject, range: NSRange(subject.startIndex..., in: subject)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: subject) else {
            return nil
        }
        return String(subject[range])
    }

    private static func extractFriendlyName(fromIdentity identity: String) -> String {
        if let colon = identity.firstIndex(of: ":") {
            return identity[identity.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return identity
    }

    private struct ProfileCap {
        var teamName: String?
        var increasedMemory: Bool
    }

    private func scanProvisioningProfileCapabilities(homeDirectory: URL) async -> [String: ProfileCap] {
        let fm = FileManager.default
        let dirs = [
            homeDirectory.appendingPathComponent("Library/Developer/Xcode/UserData/Provisioning Profiles", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/MobileDevice/Provisioning Profiles", isDirectory: true),
        ]
        var caps: [String: ProfileCap] = [:]
        for dir in dirs {
            guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for file in files where file.pathExtension == "mobileprovision" {
                let decoded = await runner.run(
                    executable: "/usr/bin/security",
                    arguments: ["cms", "-D", "-i", file.path],
                    timeoutSeconds: 5
                )
                guard decoded.succeeded,
                      let data = decoded.stdout.data(using: .utf8),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                      let teamIDs = plist["TeamIdentifier"] as? [String],
                      let tid = teamIDs.first, !tid.isEmpty else {
                    continue
                }
                let teamName = plist["TeamName"] as? String
                let ents = plist["Entitlements"] as? [String: Any] ?? [:]
                let hasIncMem = (ents["com.apple.developer.kernel.increased-memory-limit"] as? Bool) == true
                var current = caps[tid] ?? ProfileCap(teamName: teamName, increasedMemory: false)
                if let teamName, !teamName.isEmpty, current.teamName == nil {
                    current.teamName = teamName
                }
                if hasIncMem { current.increasedMemory = true }
                caps[tid] = current
            }
        }
        return caps
    }
}
