import CastNXCore
import CastNXModel
import SwiftUI

/// Colored status dot matching CastNX state tokens.
public struct StatusDotView: View {
    public let color: Color
    public var size: CGFloat = 7

    public init(color: Color, size: CGFloat = 7) {
        self.color = color
        self.size = size
    }

    public var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }

    public static func color(for state: AdbConnectionState) -> Color {
        switch state {
        case .ready, .multipleDevices:
            return CastNXTheme.stateOk
        case .noAdb, .unauthorized:
            return CastNXTheme.stateWarn
        case .offline:
            return CastNXTheme.stateError
        case .noDevice, .wirelessPairing:
            return CastNXTheme.textTertiary
        }
    }
}

/// Top-bar Android device pill + rich popover shared with the Export Page (`docs/02-ui-ux-design-spec.md` §4.4).
public struct TopBarDevicePillView: View {
    @ObservedObject private var deviceStore: AndroidDeviceStore
    private let appleDeviceStore: AppleDeviceStore?
    private let activeTitleID: String?
    private let onInstallAdb: () -> Void
    private let onOpenSaveCenter: (() -> Void)?
    private let onToast: (String) -> Void
    @State private var popoverPresented = false

    public init(
        deviceStore: AndroidDeviceStore,
        appleDeviceStore: AppleDeviceStore? = nil,
        activeTitleID: String?,
        onInstallAdb: @escaping () -> Void,
        onOpenSaveCenter: (() -> Void)? = nil,
        onToast: @escaping (String) -> Void
    ) {
        self.deviceStore = deviceStore
        self.appleDeviceStore = appleDeviceStore
        self.activeTitleID = activeTitleID
        self.onInstallAdb = onInstallAdb
        self.onOpenSaveCenter = onOpenSaveCenter
        self.onToast = onToast
    }

    private var combinedPillText: String {
        let androidReady = deviceStore.state.isReady
        let iosDevice = appleDeviceStore?.activeDevice
        if androidReady, let iosDevice {
            return "\(deviceStore.state.pillText) · \(iosDevice.name)"
        }
        if let iosDevice {
            return iosDevice.displayName
        }
        return deviceStore.state.pillText
    }

    private var combinedDotColor: Color {
        if deviceStore.state.isReady || appleDeviceStore?.activeDevice != nil {
            return CastNXTheme.stateOk
        }
        return StatusDotView.color(for: deviceStore.state)
    }

    public var body: some View {
        Button {
            popoverPresented.toggle()
            if popoverPresented {
                Task {
                    await deviceStore.refresh()
                    if let appleDeviceStore {
                        await appleDeviceStore.refresh()
                    }
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: appleDeviceStore?.activeDevice != nil && !deviceStore.state.isReady ? "ipad.and.iphone" : "iphone.gen3")
                    .font(.system(size: 12, weight: .semibold))
                StatusDotView(color: combinedDotColor)
                Text(combinedPillText)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .buttonStyle(CastNXPillButtonStyle())
        .popover(isPresented: $popoverPresented, arrowEdge: .bottom) {
            devicePopoverContent
                .frame(width: 420)
                .padding(16)
                .background(CastNXTheme.surfacePopover)
        }
    }

    private var devicePopoverContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Android 设备")
                    .font(.manrope(13.5, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Spacer()
                Text(deviceStore.state.statusLabel)
                    .font(.manrope(12, .semibold))
                    .foregroundStyle(CastNXTheme.textTertiary)
            }

            AdbStateRowView(
                deviceStore: deviceStore,
                onInstallAdb: onInstallAdb
            )

            if deviceStore.state.isReady {
                Divider().overlay(CastNXTheme.border)
                HStack(spacing: 8) {
                    Text("跨端存档备份与双向互推")
                        .font(.manrope(12, .regular))
                        .foregroundStyle(CastNXTheme.textSecondary)
                    Spacer()
                    if let onOpenSaveCenter {
                        Button("存档中心…") {
                            popoverPresented = false
                            onOpenSaveCenter()
                        }
                        .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                        .disabled(activeTitleID == nil)
                    }
                    Button {
                        guard let tid = activeTitleID else {
                            onToast("请先在游戏库中选中一款游戏")
                            return
                        }
                        Task {
                            let msg = await deviceStore.backupPhoneSaves(for: tid)
                            onToast(msg)
                        }
                    } label: {
                        Text(deviceStore.isBackingUpSaves ? "正在备份…" : "备份手机存档")
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                    .disabled(deviceStore.isBackingUpSaves || activeTitleID == nil)
                }
            }

            if let appleDeviceStore {
                Divider().overlay(CastNXTheme.border)
                IOSDevicePopoverSectionView(
                    appleStore: appleDeviceStore,
                    activeTitleID: activeTitleID,
                    onToast: onToast
                )
            }

            HStack {
                Text("与出包页设备栏共用同一状态 · 支持 USB 和无线连接")
                    .font(.manrope(11.5, .regular))
                    .foregroundStyle(CastNXTheme.textTertiary)
                Spacer()
                if !deviceStore.state.isReady && deviceStore.state != .wirelessPairing && deviceStore.state != .noAdb {
                    Button("无线调试配对…") {
                        deviceStore.enterWirelessPairing()
                    }
                    .buttonStyle(.plain)
                    .font(.manrope(12, .bold))
                    .foregroundStyle(CastNXTheme.platformMac)
                }
            }
        }
    }
}

/// Shared inline status row for all 7 ADB states (`docs/02-ui-ux-design-spec.md` §4.4).
public struct AdbStateRowView: View {
    @ObservedObject private var deviceStore: AndroidDeviceStore
    private let onInstallAdb: () -> Void

    public init(deviceStore: AndroidDeviceStore, onInstallAdb: @escaping () -> Void) {
        self.deviceStore = deviceStore
        self.onInstallAdb = onInstallAdb
    }

    public var body: some View {
        switch deviceStore.state {
        case .ready(let device):
            HStack(spacing: 8) {
                StatusDotView(color: CastNXTheme.stateOk)
                Text(device.inlineSummary)
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textPrimary)
                    .lineLimit(2)
            }

        case .multipleDevices(let devices, let selectedSerial):
            HStack(spacing: 8) {
                StatusDotView(color: CastNXTheme.stateOk)
                Picker("目标设备", selection: Binding(
                    get: { selectedSerial },
                    set: { deviceStore.selectDevice(serial: $0) }
                )) {
                    ForEach(devices) { dev in
                        Text(dev.inlineSummary).tag(dev.serial)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

        case .wirelessPairing:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("六位配对码", text: $deviceStore.pairingCode)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 105)
                    TextField("IP:端口（如 192.168.1.8:37215）", text: $deviceStore.pairingAddress)
                        .textFieldStyle(.roundedBorder)
                    Button(deviceStore.isPairing ? "配对中…" : "配对") {
                        Task { _ = await deviceStore.submitWirelessPairing() }
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                    .disabled(deviceStore.isPairing)
                    Button("取消") {
                        deviceStore.cancelWirelessPairing()
                    }
                    .buttonStyle(.plain)
                    .font(.manrope(12, .bold))
                    .foregroundStyle(CastNXTheme.platformMac)
                }
                if let msg = deviceStore.pairingMessage {
                    Text(msg)
                        .font(.manrope(11.5, .medium))
                        .foregroundStyle(CastNXTheme.stateError)
                }
            }

        case .noAdb:
            HStack(spacing: 8) {
                StatusDotView(color: CastNXTheme.stateWarn)
                Text(deviceStore.state.message)
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Spacer(minLength: 8)
                Button("安装") { onInstallAdb() }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
            }

        case .noDevice:
            HStack(spacing: 8) {
                StatusDotView(color: CastNXTheme.textTertiary)
                Text(deviceStore.state.message)
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Spacer(minLength: 8)
                Button("如何开启 USB 调试") {
                    deviceStore.showUsbGuideSheet = true
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
            }

        case .unauthorized:
            HStack(spacing: 8) {
                StatusDotView(color: CastNXTheme.stateWarn)
                Text(deviceStore.state.message)
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Spacer(minLength: 8)
                ProgressView()
                    .controlSize(.small)
                Text("自动检测中")
                    .font(.manrope(12, .medium))
                    .foregroundStyle(CastNXTheme.textTertiary)
            }

        case .offline:
            HStack(spacing: 8) {
                StatusDotView(color: CastNXTheme.stateError)
                Text(deviceStore.state.message)
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Spacer(minLength: 8)
                Button("重试") {
                    Task { await deviceStore.refresh() }
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
            }
        }
    }
}

/// Export Page Android target device bar (`docs/02-ui-ux-design-spec.md` §4.2).
public struct ExportDeviceBarView: View {
    @ObservedObject private var deviceStore: AndroidDeviceStore
    @Binding private var exportOnly: Bool
    private let onInstallAdb: () -> Void

    public init(
        deviceStore: AndroidDeviceStore,
        exportOnly: Binding<Bool>,
        onInstallAdb: @escaping () -> Void
    ) {
        self.deviceStore = deviceStore
        self._exportOnly = exportOnly
        self.onInstallAdb = onInstallAdb
    }

    public var body: some View {
        HStack(spacing: 12) {
            Text("Android 安装到")
                .font(.manrope(13, .heavy))
                .foregroundStyle(CastNXTheme.platformAndroid)

            if exportOnly {
                HStack(spacing: 8) {
                    StatusDotView(color: CastNXTheme.textTertiary)
                    Text("只导出 APK 和数据文件，稍后再安装")
                        .font(.manrope(13, .medium))
                        .foregroundStyle(CastNXTheme.textSecondary)
                }
                Spacer(minLength: 8)
            } else {
                AdbStateRowView(deviceStore: deviceStore, onInstallAdb: onInstallAdb)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 2) {
                segmentButton("安装到手机", active: !exportOnly) { exportOnly = false }
                segmentButton("只导出文件", active: exportOnly) { exportOnly = true }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(CastNXTheme.platformAndroid.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(CastNXTheme.platformAndroid.opacity(0.24), lineWidth: 1)
        )
    }

    private func segmentButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.manrope(12, .bold))
                .foregroundStyle(active ? Color.white : CastNXTheme.textSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? CastNXTheme.surfaceSelected : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }
}

/// Brand-specific USB debugging guide modal prioritizing ColorOS (`docs/02-ui-ux-design-spec.md` §4.4).
public struct UsbDebuggingGuideSheet: View {
    private let onDismiss: () -> Void
    private let onEnterWireless: () -> Void

    public init(onDismiss: @escaping () -> Void, onEnterWireless: @escaping () -> Void) {
        self.onDismiss = onDismiss
        self.onEnterWireless = onEnterWireless
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("如何开启 USB 调试")
                    .font(.manrope(19, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Spacer()
                Button("关闭") { onDismiss() }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(AdbClient.usbDebuggingGuides) { guide in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(guide.brand)
                                .font(.manrope(14, .heavy))
                                .foregroundStyle(CastNXTheme.platformAndroid)
                            ForEach(Array(guide.steps.enumerated()), id: \.offset) { idx, step in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(idx + 1).")
                                        .font(.manrope(12.5, .bold).monospacedDigit())
                                        .foregroundStyle(CastNXTheme.textTertiary)
                                        .frame(width: 18, alignment: .leading)
                                    Text(step)
                                        .font(.manrope(13, .regular))
                                        .foregroundStyle(CastNXTheme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CastNXTheme.surface))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(CastNXTheme.border, lineWidth: 1))
                    }
                }
            }

            HStack {
                Button("改用无线调试配对…") {
                    onDismiss()
                    onEnterWireless()
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                Spacer()
                Button("我已开启") { onDismiss() }
                    .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
            }
        }
        .padding(24)
        .frame(width: 560, height: 480)
        .background(CastNXTheme.surfaceModal)
    }
}
