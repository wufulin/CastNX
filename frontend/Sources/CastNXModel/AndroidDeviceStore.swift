import CastNXCore
import Combine
import Foundation

/// Shared `@MainActor` store driving both the top-bar Android device pill/popover
/// and the Export Page device bar (`docs/02-ui-ux-design-spec.md` §4.4, `P1.4`).
@MainActor
public final class AndroidDeviceStore: ObservableObject {
    @Published public private(set) var state: AdbConnectionState = .noDevice
    @Published public private(set) var isRefreshing: Bool = false
    @Published public private(set) var isPairing: Bool = false
    @Published public private(set) var isBackingUpSaves: Bool = false
    @Published public var selectedSerial: String?
    @Published public var pairingAddress: String = ""
    @Published public var pairingCode: String = ""
    @Published public var pairingMessage: String?
    @Published public var showUsbGuideSheet: Bool = false
    @Published public var lastActionMessage: String?

    public let client: AdbClient
    private var pollingTask: Task<Void, Never>?
    private var manualWirelessMode: Bool = false

    public init(paths: CastNXPaths = .resolved(), runner: any CommandRunning = SystemCommandRunner()) {
        self.client = AdbClient(paths: paths, runner: runner)
    }

    public var activeDevice: AndroidDeviceInfo? {
        state.activeDevice
    }

    public func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let probed = await client.probeState(selectedSerial: selectedSerial)
        if manualWirelessMode && !probed.isReady {
            state = .wirelessPairing
            return
        }
        manualWirelessMode = false
        state = probed
        if let active = probed.activeDevice {
            selectedSerial = active.serial
        }
    }

    public func startPolling(intervalSeconds: TimeInterval = 3.0) {
        stopPolling()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: UInt64(intervalSeconds * 1_000_000_000))
            }
        }
    }

    public func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    public func selectDevice(serial: String) {
        selectedSerial = serial
        if case .multipleDevices(let devices, _) = state {
            state = .multipleDevices(devices: devices, selectedSerial: serial)
        }
    }

    public func enterWirelessPairing() {
        manualWirelessMode = true
        pairingMessage = nil
        state = .wirelessPairing
    }

    public func cancelWirelessPairing() {
        manualWirelessMode = false
        pairingMessage = nil
        Task { await refresh() }
    }

    public func submitWirelessPairing() async -> Bool {
        let addr = pairingAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = pairingCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !addr.isEmpty, code.count >= 6 else {
            pairingMessage = "请输入 6 位配对码以及 IP:端口"
            return false
        }
        isPairing = true
        defer { isPairing = false }
        let res = await client.pairWireless(address: addr, pairingCode: code)
        if res.succeeded {
            manualWirelessMode = false
            pairingCode = ""
            pairingMessage = nil
            lastActionMessage = "无线调试配对成功"
            await refresh()
            return true
        }
        pairingMessage = "配对失败：\(res.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))"
        return false
    }

    public func checkPhoneFreeSpace(requiredBytes: UInt64) async -> PhoneSpaceCheckResult {
        guard let serial = activeDevice?.serial else {
            return PhoneSpaceCheckResult(sufficient: false, availableBytes: nil, requiredBytes: requiredBytes)
        }
        return await client.checkPhoneFreeSpace(serial: serial, requiredBytes: requiredBytes)
    }

    public func backupPhoneSaves(for titleID: String) async -> String {
        guard let serial = activeDevice?.serial else {
            let msg = "请先连接 Android 手机再备份存档"
            lastActionMessage = msg
            return msg
        }
        isBackingUpSaves = true
        defer { isBackingUpSaves = false }
        do {
            let res = try await client.backupPhoneSaves(serial: serial, titleID: titleID)
            lastActionMessage = res.message
            return res.message
        } catch {
            let msg = error.localizedDescription
            lastActionMessage = msg
            return msg
        }
    }

    public func launchGameOnPhone(titleID: String) async -> Bool {
        guard let serial = activeDevice?.serial else {
            lastActionMessage = "未检测到已连接的手机"
            return false
        }
        let res = await client.launchGame(serial: serial, titleID: titleID)
        if res.succeeded {
            lastActionMessage = "已在 \(activeDevice?.displayName ?? "手机") 上打开游戏"
            return true
        }
        lastActionMessage = "无法打开手机上的游戏：\(res.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))"
        return false
    }

    /// Exposed for unit testing deterministic UI/preflight state transitions.
    public func applySimulatedState(_ simulated: AdbConnectionState) {
        self.state = simulated
        if let active = simulated.activeDevice {
            self.selectedSerial = active.serial
        }
    }
}
