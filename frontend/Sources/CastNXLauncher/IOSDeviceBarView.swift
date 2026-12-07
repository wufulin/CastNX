import CastNXCore
import CastNXModel
import SwiftUI

/// Export Page iOS target device & Apple Development signing team bar (`Phase I1`).
public struct ExportIOSDeviceBarView: View {
    @ObservedObject private var appleStore: AppleDeviceStore
    @Binding private var exportOnly: Bool
    private let onRefresh: () -> Void

    public init(
        appleStore: AppleDeviceStore,
        exportOnly: Binding<Bool>,
        onRefresh: @escaping () -> Void
    ) {
        self.appleStore = appleStore
        self._exportOnly = exportOnly
        self.onRefresh = onRefresh
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("iOS 共享壳安装到")
                    .font(.manrope(13, .heavy))
                    .foregroundStyle(CastNXTheme.platformIOS)

                if exportOnly {
                    HStack(spacing: 8) {
                        StatusDotView(color: CastNXTheme.textTertiary)
                        Text("只导出游戏框架与着色器镜像，稍后再签名安装")
                            .font(.manrope(13, .medium))
                            .foregroundStyle(CastNXTheme.textSecondary)
                    }
                    Spacer(minLength: 8)
                } else {
                    deviceStatusSummary
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 2) {
                    segmentButton("安装到 iPhone/iPad", active: !exportOnly) { exportOnly = false }
                    segmentButton("只导出框架", active: exportOnly) { exportOnly = true }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)))
            }

            if !exportOnly {
                HStack(spacing: 12) {
                    Text("签名团队")
                        .font(.manrope(12, .bold))
                        .foregroundStyle(CastNXTheme.textTertiary)

                    if appleStore.signingTeams.isEmpty {
                        StatusDotView(color: CastNXTheme.stateWarn)
                        Text("未检测到 Apple Development 证书（请在 Xcode → Settings → Accounts 登录 Apple ID）")
                            .font(.manrope(12, .medium))
                            .foregroundStyle(CastNXTheme.textSecondary)
                            .lineLimit(1)
                    } else {
                        Picker("签名团队", selection: Binding(
                            get: { appleStore.activeSigningTeam?.id ?? "" },
                            set: { appleStore.selectedTeamID = $0 }
                        )) {
                            ForEach(appleStore.signingTeams) { team in
                                Text("\(team.displayName) (\(team.id)) · \(team.badgeLabel)")
                                    .tag(team.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: 380, alignment: .leading)
                    }

                    Spacer(minLength: 8)

                    if let dev = appleStore.activeDevice, dev.usesBCToASTCTranscode {
                        Text("A16 及更早 GPU · 自动启用 BC→ASTC 4×4 GPU 转码")
                            .font(.manrope(11.5, .semibold))
                            .foregroundStyle(CastNXTheme.platformIOS)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(CastNXTheme.platformIOS.opacity(0.14)))
                    }

                    Button(appleStore.isRefreshing ? "刷新中…" : "刷新设备") {
                        onRefresh()
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                    .disabled(appleStore.isRefreshing)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(CastNXTheme.platformIOS.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(CastNXTheme.platformIOS.opacity(0.28), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var deviceStatusSummary: some View {
        switch appleStore.state {
        case .ready(let list):
            if list.count == 1, let dev = list.first {
                HStack(spacing: 8) {
                    StatusDotView(color: CastNXTheme.stateOk)
                    Text("\(dev.displayName) · iOS \(dev.osVersion) · \(dev.transport.badgeLabel)\(dev.transport == .wifi ? "（建议插 USB 线加速大镜像传输）" : "")")
                        .font(.manrope(12.5, .medium))
                        .foregroundStyle(CastNXTheme.textPrimary)
                        .lineLimit(1)
                }
            } else {
                HStack(spacing: 8) {
                    StatusDotView(color: CastNXTheme.stateOk)
                    Picker("iOS 设备", selection: Binding(
                        get: { appleStore.activeDevice?.id ?? "" },
                        set: { appleStore.selectedDeviceID = $0 }
                    )) {
                        ForEach(list) { dev in
                            Text("\(dev.displayName) · iOS \(dev.osVersion) · \(dev.transport.badgeLabel)")
                                .tag(dev.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }
        case .needsPairing, .needsDeveloperMode, .osTooOld, .noXcode:
            HStack(spacing: 8) {
                StatusDotView(color: CastNXTheme.stateWarn)
                Text(appleStore.state.message)
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textPrimary)
                    .lineLimit(2)
            }
        case .noDevice:
            HStack(spacing: 8) {
                StatusDotView(color: CastNXTheme.textTertiary)
                Text(appleStore.state.message)
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .lineLimit(1)
            }
        }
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

/// iOS device section rendered inside the top-bar device popover alongside Android ADB status.
public struct IOSDevicePopoverSectionView: View {
    @ObservedObject private var appleStore: AppleDeviceStore
    private let activeTitleID: String?
    private let onToast: (String) -> Void

    public init(
        appleStore: AppleDeviceStore,
        activeTitleID: String?,
        onToast: @escaping (String) -> Void
    ) {
        self.appleStore = appleStore
        self.activeTitleID = activeTitleID
        self.onToast = onToast
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("iPhone / iPad（iOS 26+ 共享壳）")
                    .font(.manrope(13.5, .heavy))
                    .foregroundStyle(CastNXTheme.platformIOS)
                Spacer()
                Text(appleStore.topBarSummary)
                    .font(.manrope(12, .semibold))
                    .foregroundStyle(CastNXTheme.textTertiary)
            }

            HStack(spacing: 8) {
                StatusDotView(color: dotColor)
                Text(appleStore.state.message)
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textPrimary)
                    .lineLimit(2)
            }

            if let team = appleStore.activeSigningTeam {
                Text("签名团队：\(team.displayName) (\(team.id)) · 已嵌入 \(appleStore.shellState.games.count) 款游戏")
                    .font(.manrope(11.5, .regular))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .lineLimit(1)
            }

            if appleStore.activeDevice != nil {
                HStack(spacing: 8) {
                    Button("打开 CastNX 共享壳") {
                        Task {
                            let res = await appleStore.launchShellOnActiveDevice(autoPlayTitleID: nil)
                            onToast(res.succeeded ? "已在 iOS 设备上启动 CastNX" : "启动失败：请先安装 CastNX 共享壳并解锁设备")
                        }
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .small))

                    Button("刷新") {
                        Task { await appleStore.refresh() }
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                }
            }
        }
    }

    private var dotColor: Color {
        switch appleStore.state {
        case .ready: return CastNXTheme.stateOk
        case .needsPairing, .needsDeveloperMode, .osTooOld, .noXcode: return CastNXTheme.stateWarn
        case .noDevice: return CastNXTheme.textTertiary
        }
    }
}
