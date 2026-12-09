// SPDX-License-Identifier: MIT
// Copyright (c) 2026 CastNX Contributors

import CastNXCore
import CastNXModel
import SwiftUI

/// Per-platform milestone checklist and completion delivery card rendered inside `ExportSessionView`.
/// Supports Mac (①–④), Android (①–⑤ with ColorOS phone-confirmation hint), and iOS 26+ Shared Shell (①–⑤).
/// Intentionally exposes zero APK / EXE / IPA share or distribution entry points.
public struct SessionPlatformCardView: View {
    public let platform: PlatformTarget
    public let game: GameCatalogEntry
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var session: ExportSessionStore

    public init(platform: PlatformTarget, game: GameCatalogEntry, appStore: AppStore) {
        self.platform = platform
        self.game = game
        self.appStore = appStore
        self.session = appStore.exportSession
    }

    public var body: some View {
        let accent = CastNXTheme.accent(for: platform)
        let artifacts = session.artifactsByPlatform[platform]

        VStack(alignment: .leading, spacing: 14) {
            cardHeader(accent: accent, completed: artifacts != nil)

            if let artifacts {
                deliveryContent(artifacts: artifacts)
            } else {
                milestonesChecklist
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).fill(CastNXTheme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous)
                .stroke(artifacts != nil ? accent.opacity(0.42) : CastNXTheme.border, lineWidth: 1)
        )
    }

    // MARK: - Card Header

    private func cardHeader(accent: Color, completed: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: platformSymbol)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(accent)

            Text(platformTitle)
                .font(.manrope(15, .heavy))
                .foregroundStyle(CastNXTheme.textPrimary)

            Spacer()

            if completed {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                    Text("已交付")
                        .font(.manrope(11.5, .heavy))
                }
                .foregroundStyle(CastNXTheme.stateOk)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(CastNXTheme.stateOk.opacity(0.14)))
            } else if session.currentPlatform == platform && session.phase == .running {
                Text("执行中")
                    .font(.manrope(11.5, .heavy))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(accent.opacity(0.14)))
            }
        }
    }

    private var platformSymbol: String {
        switch platform {
        case .macOS: return "laptopcomputer"
        case .android: return "iphone.gen3"
        case .iOS: return "ipad.and.iphone"
        case .windowsX64: return "desktopcomputer"
        }
    }

    private var platformTitle: String {
        switch platform {
        case .macOS: return "这台 Mac · 原生 .app"
        case .android: return "Android · 独立 APK"
        case .iOS: return "iPhone / iPad · CastNX 共享壳"
        case .windowsX64: return "Windows 11 x64"
        }
    }

    // MARK: - Live Milestones Checklist

    private var milestonesChecklist: some View {
        let list = ExportMilestoneKind.milestones(for: platform)
        let states = session.milestoneStates[platform] ?? [:]

        return VStack(alignment: .leading, spacing: 9) {
            ForEach(list) { ms in
                let state = states[ms] ?? .pending
                milestoneRow(ms: ms, state: state)

                if platform == .android,
                   ms == .installAndPushData,
                   !session.androidExportOnly,
                   case .running = state {
                    HStack(spacing: 8) {
                        Image(systemName: "iphone.radiowaves.left.and.right")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(CastNXTheme.stateWarn)
                        Text("请在手机上确认安装（ColorOS 可能要求输入账号密码）；大游戏相同哈希 .romfs 将自动跳过重复推送")
                            .font(.manrope(12, .semibold))
                            .foregroundStyle(CastNXTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(CastNXTheme.stateWarn.opacity(0.10)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(CastNXTheme.stateWarn.opacity(0.32), lineWidth: 1))
                }
            }
        }
    }

    private func milestoneRow(ms: ExportMilestoneKind, state: MilestoneRunState) -> some View {
        HStack(spacing: 10) {
            Group {
                switch state {
                case .pending:
                    StatusDotView(color: CastNXTheme.textTertiary.opacity(0.6), size: 6)
                case .running:
                    ProgressView().controlSize(.mini)
                case .completed:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(CastNXTheme.stateOk)
                case .failed:
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(CastNXTheme.stateError)
                }
            }
            .frame(width: 18)

            Text("\(ms.badgeNumber) \(ms.title(for: platform))")
                .font(.manrope(13, state.isRunning ? .heavy : .semibold))
                .foregroundStyle(state.isPending ? CastNXTheme.textTertiary : CastNXTheme.textPrimary)

            Spacer(minLength: 10)

            switch state {
            case .pending:
                Text("等待")
                    .font(.manrope(11.5, .regular))
                    .foregroundStyle(CastNXTheme.textTertiary)
            case .running(let detail, let frac):
                HStack(spacing: 6) {
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.manrope(12, .semibold).monospacedDigit())
                            .foregroundStyle(CastNXTheme.accent(for: platform))
                    } else if let frac {
                        Text("\(Int((min(max(frac, 0), 1) * 100).rounded()))%")
                            .font(.manrope(12, .bold).monospacedDigit())
                            .foregroundStyle(CastNXTheme.accent(for: platform))
                    } else {
                        Text("进行中…")
                            .font(.manrope(12, .medium))
                            .foregroundStyle(CastNXTheme.textSecondary)
                    }
                }
            case .completed(let detail):
                Text(detail ?? "完成")
                    .font(.manrope(12, .semibold))
                    .foregroundStyle(CastNXTheme.stateOk)
            case .failed(let reason):
                Text(reason)
                    .font(.manrope(12, .bold))
                    .foregroundStyle(CastNXTheme.stateError)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Completed Platform Delivery Cards

    @ViewBuilder
    private func deliveryContent(artifacts: ExportPlatformArtifacts) -> some View {
        switch platform {
        case .macOS:
            macDeliveryCard(artifacts: artifacts)
        case .android:
            androidDeliveryCard(artifacts: artifacts)
        case .iOS:
            iosDeliveryCard(artifacts: artifacts)
        case .windowsX64:
            EmptyView()
        }
    }

    private func macDeliveryCard(artifacts: ExportPlatformArtifacts) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let appURL = artifacts.macAppURL {
                Text(CastNXFormat.abbreviatedPath(appURL.path))
                    .font(.castMono(12, .regular))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 10) {
                    Button {
                        MacDesktopHelpers.launchMacApp(at: appURL)
                        appStore.showToast("正在启动 \(game.title)（Mac）")
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text("开始游戏")
                        }
                    }
                    .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))

                    Button("在访达中显示") {
                        MacDesktopHelpers.revealInFinder(appURL)
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                }
            }

            personalUseNotice("产物包含游戏内容，仅限自用，请勿分享")
        }
    }

    private func androidDeliveryCard(artifacts: ExportPlatformArtifacts) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let deviceName = artifacts.installedDeviceName {
                HStack(spacing: 7) {
                    StatusDotView(color: CastNXTheme.stateOk)
                    Text("已安装到 \(deviceName)")
                        .font(.manrope(13.5, .heavy))
                        .foregroundStyle(CastNXTheme.textPrimary)
                }

                if let pkg = artifacts.androidPackageID {
                    Text(pkg)
                        .font(.castMono(11.5, .regular))
                        .foregroundStyle(CastNXTheme.textTertiary)
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            _ = await appStore.deviceStore.launchGameOnPhone(titleID: game.titleID)
                            if let msg = appStore.deviceStore.lastActionMessage {
                                appStore.showToast(msg)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text("在手机上打开")
                        }
                    }
                    .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))

                    Button("备份存档 / 存档中心") {
                        appStore.openSaveCenter(for: game)
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))

                    if let apk = artifacts.androidAPKURL {
                        Button("在访达中显示") {
                            MacDesktopHelpers.revealInFinder(apk)
                        }
                        .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    if let apk = artifacts.androidAPKURL {
                        Text("APK：\(apk.lastPathComponent)")
                            .font(.castMono(12, .semibold))
                            .foregroundStyle(CastNXTheme.textPrimary)
                    }
                    if let romfs = artifacts.androidRomfsURL {
                        Text("数据包：\(romfs.lastPathComponent)")
                            .font(.castMono(12, .regular))
                            .foregroundStyle(CastNXTheme.textSecondary)
                    }
                }

                HStack(spacing: 10) {
                    if let targetURL = artifacts.androidAPKURL ?? artifacts.androidRomfsURL {
                        Button("在访达中显示") {
                            MacDesktopHelpers.revealInFinder(targetURL)
                        }
                        .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
                    }

                    Button("连接手机后安装") {
                        session.androidExportOnly = false
                        session.beginSession(for: game, experimentalBuild: false, installOnlyRetry: true)
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                }
            }

            HStack(spacing: 7) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(CastNXTheme.platformAndroid)
                Text("第一次在手机上打开会编译着色器，需要等待一会儿")
                    .font(.manrope(12, .medium))
                    .foregroundStyle(CastNXTheme.textSecondary)
            }

            personalUseNotice("卸载游戏会删除存档（可在游戏暂停菜单 ≡ 导出存档）· 产物包含游戏内容，仅限自用，请勿分享")
        }
    }

    private func iosDeliveryCard(artifacts: ExportPlatformArtifacts) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let deviceName = artifacts.installedDeviceName {
                HStack(spacing: 7) {
                    StatusDotView(color: CastNXTheme.stateOk)
                    Text("已安装到 \(deviceName)")
                        .font(.manrope(13.5, .heavy))
                        .foregroundStyle(CastNXTheme.textPrimary)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                if let fw = artifacts.iosFrameworkURL {
                    Text("游戏框架：\(fw.lastPathComponent)")
                        .font(.castMono(12, .semibold))
                        .foregroundStyle(CastNXTheme.textPrimary)
                }
                if let img = artifacts.iosRomfsImageURL {
                    Text("数据镜像：\(img.lastPathComponent)")
                        .font(.castMono(12, .regular))
                        .foregroundStyle(CastNXTheme.textSecondary)
                }
                if let bundle = artifacts.iosShellBundleID {
                    Text("共享壳标识：\(bundle)")
                        .font(.castMono(11.5, .regular))
                        .foregroundStyle(CastNXTheme.textTertiary)
                }
            }

            HStack(spacing: 10) {
                if artifacts.installedDeviceName != nil {
                    Button {
                        Task {
                            let res = await appStore.appleDeviceStore.launchShellOnActiveDevice(autoPlayTitleID: game.titleID)
                            appStore.showToast(res.succeeded ? "已在 iOS 设备上启动 CastNX 共享壳" : "无法自动启动，请在设备主屏幕点击 CastNX 打开")
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text("在 iOS 设备上打开")
                        }
                    }
                    .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
                }

                if let revealTarget = artifacts.iosFrameworkURL ?? artifacts.iosRomfsImageURL ?? artifacts.iosShellAppURL {
                    Button("在访达中显示") {
                        MacDesktopHelpers.revealInFinder(revealTarget)
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                }
            }

            personalUseNotice("产物包含游戏内容，仅限自用，请勿分发签名包或游戏镜像")
        }
    }

    private func personalUseNotice(_ text: String) -> some View {
        Text(text)
            .font(.manrope(11.5, .medium))
            .foregroundStyle(CastNXTheme.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private extension MilestoneRunState {
    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var isPending: Bool {
        if case .pending = self { return true }
        return false
    }
}
