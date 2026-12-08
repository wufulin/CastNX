// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Modified for CastNX (2026):
//   - Split from S2Arm's `ExportSessionView` to keep every Swift file well under 800 lines.
//   - Renders CastNX Mac (①–④), Android (①–⑤), and iOS 26+ Shared Shell (①–⑤) milestone progress cards
//     and completion delivery cards matching `docs/02-ui-ux-design-spec.md` §4.5 (with zero share/distribute entry points).

import CastNXCore
import CastNXModel
import SwiftUI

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
        let cardState = platformStatus
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(CastNXTheme.color(for: platform))
                    .frame(width: 4, height: 14)
                Image(systemName: platformIconName)
                    .font(.system(size: 13, weight: .semibold))
                Text(platformTitle)
                    .font(.manrope(14, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Spacer()
                Text(cardState.label)
                    .font(.manrope(12, .bold))
                    .foregroundStyle(cardState.color)
            }

            if session.phase == .completed, let artifacts = session.artifactsByPlatform[platform] {
                completionBody(artifacts: artifacts)
            } else {
                milestonesBody
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).fill(CastNXTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).stroke(cardState.borderColor, lineWidth: 1))
    }

    private var milestonesBody: some View {
        let list = ExportMilestoneKind.milestones(for: platform)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(list) { ms in
                let st = session.milestoneStates[platform]?[ms] ?? .pending
                let label: String = (platform == .android && ms == .checkProfileAndExtract && session.reusedSeedForAndroid)
                    ? "检查 Profile 与解包（复用 Mac 阶段结果）"
                    : ms.title(for: platform)
                milestoneRow(ms: ms, label: label, state: st)
            }
        }
    }

    private func milestoneRow(ms: ExportMilestoneKind, label: String, state: MilestoneRunState) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(iconFill(state))
                    .frame(width: 20, height: 20)
                Circle()
                    .stroke(iconStroke(state), lineWidth: 1.5)
                    .frame(width: 20, height: 20)
                switch state {
                case .running:
                    ProgressView().controlSize(.mini)
                case .completed:
                    Text("✓").font(.manrope(10.5, .heavy)).foregroundStyle(CastNXTheme.stateOk)
                case .failed:
                    Text("✕").font(.manrope(10.5, .heavy)).foregroundStyle(CastNXTheme.stateError)
                case .pending:
                    Text(ms.badgeNumber).font(.manrope(10, .bold)).foregroundStyle(CastNXTheme.textTertiary)
                }
            }

            Text(label)
                .font(.manrope(13, .medium))
                .foregroundStyle(rowTextColor(state))
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(rightDetailText(state))
                .font(.manrope(12, .medium).monospacedDigit())
                .foregroundStyle(rowDetailColor(state))
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func completionBody(artifacts: ExportPlatformArtifacts) -> some View {
        let macPrimary = session.platformQueue.contains(.macOS)

        if platform == .macOS {
            let appURL = artifacts.macAppURL
            let engName = session.activeRequest?.macEngine.shortName ?? "通用引擎"
            Text("已生成 \(appURL?.lastPathComponent ?? "\(game.title).app") · \(engName)")
                .font(.manrope(13, .semibold))
                .foregroundStyle(CastNXTheme.textSecondary)

            pathBox(appURL?.path ?? "exports/mac/\(game.title).app")

            HStack(spacing: 8) {
                Button("▶ 开始游戏") {
                    if let url = appURL {
                        MacDesktopHelpers.launchMacApp(at: url)
                        appStore.showToast("正在启动 \(game.title)（Mac）")
                    }
                }
                .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
                .disabled(appURL == nil)

                Button("在访达中显示") {
                    if let url = appURL {
                        MacDesktopHelpers.revealInFinder(url)
                    }
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                .disabled(appURL == nil)
            }
        } else if platform == .iOS {
            iosCompletionBody(artifacts: artifacts, macPrimary: macPrimary)
        } else {
            let installedDevice = artifacts.installedDeviceName
            if let deviceName = installedDevice {
                let hasExternalRomfs = artifacts.androidRomfsURL != nil
                Text("已安装到 \(deviceName)\(hasExternalRomfs ? "（外置 .romfs 已推入 Android/media 自动挂载）" : "")")
                    .font(.manrope(13, .semibold))
                    .foregroundStyle(CastNXTheme.textSecondary)

                pathBox(artifacts.androidPackageID ?? (try? BrandConfig.androidGamePackage(for: game.titleID)) ?? "")

                HStack(spacing: 8) {
                    if macPrimary {
                        Button("在手机上打开") {
                            Task {
                                _ = await appStore.deviceStore.launchGameOnPhone(titleID: game.titleID)
                                if let msg = appStore.deviceStore.lastActionMessage {
                                    appStore.showToast(msg)
                                }
                            }
                        }
                        .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                    } else {
                        Button("在手机上打开") {
                            Task {
                                _ = await appStore.deviceStore.launchGameOnPhone(titleID: game.titleID)
                                if let msg = appStore.deviceStore.lastActionMessage {
                                    appStore.showToast(msg)
                                }
                            }
                        }
                        .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
                    }

                    Button("存档中心") {
                        appStore.openSaveCenter(for: game)
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))

                    Button("备份手机存档") {
                        Task {
                            let msg = await appStore.deviceStore.backupPhoneSaves(for: game.titleID)
                            appStore.showToast(msg)
                        }
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                }
            } else {
                let hasRomfs = artifacts.androidRomfsURL != nil
                Text("已导出独立 APK\(hasRomfs ? " 与外置 .romfs 数据包" : "（资源已内嵌进 APK）")")
                    .font(.manrope(13, .semibold))
                    .foregroundStyle(CastNXTheme.textSecondary)

                let pathsText = [artifacts.androidAPKURL?.path, artifacts.androidRomfsURL?.path]
                    .compactMap { $0 }
                    .joined(separator: "\n")
                pathBox(pathsText)

                HStack(spacing: 8) {
                    Button("在访达中显示") {
                        if let apk = artifacts.androidAPKURL {
                            MacDesktopHelpers.revealInFinder(apk)
                        }
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                    .disabled(artifacts.androidAPKURL == nil)

                    Button("连接手机后安装") {
                        if appStore.deviceStore.state.isReady {
                            session.androidExportOnly = false
                            session.beginSession(for: game, experimentalBuild: false, installOnlyRetry: true)
                        } else {
                            appStore.showToast("请先连接并授权 Android 手机")
                        }
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                }
            }
        }
    }

    @ViewBuilder
    private func iosCompletionBody(artifacts: ExportPlatformArtifacts, macPrimary: Bool) -> some View {
        let bundleID = artifacts.iosShellBundleID ?? BrandConfig.iosShellBundleID
        if let deviceName = artifacts.installedDeviceName {
            Text("已将 CastNX 共享壳与游戏镜像同步到 \(deviceName)")
                .font(.manrope(13, .semibold))
                .foregroundStyle(CastNXTheme.textSecondary)

            pathBox("\(bundleID) · Documents/games/\(game.titleID)/romfs.img")

            HStack(spacing: 8) {
                if macPrimary {
                    Button("在 iOS 设备打开") {
                        launchIOSShell()
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                } else {
                    Button("在 iOS 设备打开") {
                        launchIOSShell()
                    }
                    .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
                }

                Button("在访达中显示") {
                    if let target = artifacts.iosFrameworkURL ?? artifacts.iosRomfsImageURL {
                        MacDesktopHelpers.revealInFinder(target)
                    }
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                .disabled(artifacts.iosFrameworkURL == nil && artifacts.iosRomfsImageURL == nil)
            }
        } else {
            Text("已导出 iOS 游戏框架与带 DMMSLTR1 着色器尾部的镜像")
                .font(.manrope(13, .semibold))
                .foregroundStyle(CastNXTheme.textSecondary)

            let pathsText = [artifacts.iosFrameworkURL?.path, artifacts.iosRomfsImageURL?.path]
                .compactMap { $0 }
                .joined(separator: "\n")
            pathBox(pathsText)

            HStack(spacing: 8) {
                Button("在访达中显示") {
                    if let target = artifacts.iosFrameworkURL ?? artifacts.iosRomfsImageURL {
                        MacDesktopHelpers.revealInFinder(target)
                    }
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                .disabled(artifacts.iosFrameworkURL == nil && artifacts.iosRomfsImageURL == nil)

                Button("连接 iPhone 后安装") {
                    if appStore.appleDeviceStore.activeDevice != nil {
                        session.iosExportOnly = false
                        session.beginSession(for: game, experimentalBuild: false, installOnlyRetry: true)
                    } else {
                        appStore.showToast("请先连接并信任 iOS 26+ 设备")
                    }
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
            }
        }
    }

    private func launchIOSShell() {
        Task {
            let res = await appStore.appleDeviceStore.launchShellOnActiveDevice(autoPlayTitleID: game.titleID)
            appStore.showToast(res.succeeded ? "已在 iOS 设备上启动 CastNX" : "请在设备上解锁后点击 CastNX 图标打开")
        }
    }

    private var platformIconName: String {
        switch platform {
        case .macOS: return "desktopcomputer"
        case .android: return "iphone.gen3"
        case .iOS: return "ipad.and.iphone"
        case .windowsX64: return "pc"
        }
    }

    private var platformTitle: String {
        switch platform {
        case .macOS: return "这台 Mac"
        case .android: return "Android 独立 APK"
        case .iOS: return "iPhone / iPad 共享壳"
        case .windowsX64: return "Windows 11 x64"
        }
    }

    private func pathBox(_ text: String) -> some View {
        let shortened = text.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
        return Text(shortened)
            .font(.castMono(11.5, .regular))
            .foregroundStyle(CastNXTheme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.28)))
            .textSelection(.enabled)
    }

    private var platformStatus: (label: String, color: Color, borderColor: Color) {
        if case .failed(let info) = session.phase, info.platform == platform {
            return ("失败", CastNXTheme.stateError, CastNXTheme.stateError.opacity(0.45))
        }
        if session.artifactsByPlatform[platform] != nil {
            return ("已完成", CastNXTheme.stateOk, CastNXTheme.stateOk.opacity(0.40))
        }
        if session.phase == .running && session.currentPlatform == platform {
            return ("进行中", CastNXTheme.textPrimary, CastNXTheme.focusBorder)
        }
        return ("等待", CastNXTheme.textSecondary, CastNXTheme.border)
    }

    private func iconFill(_ state: MilestoneRunState) -> Color {
        switch state {
        case .completed: return CastNXTheme.stateOk.opacity(0.16)
        case .failed: return CastNXTheme.stateError.opacity(0.16)
        case .running, .pending: return .clear
        }
    }

    private func iconStroke(_ state: MilestoneRunState) -> Color {
        switch state {
        case .completed: return CastNXTheme.stateOk.opacity(0.50)
        case .failed: return CastNXTheme.stateError
        case .running: return CastNXTheme.primary
        case .pending: return Color.white.opacity(0.20)
        }
    }

    private func rowTextColor(_ state: MilestoneRunState) -> Color {
        switch state {
        case .running: return CastNXTheme.textPrimary
        case .completed: return CastNXTheme.textSecondary
        case .failed: return CastNXTheme.stateError
        case .pending: return CastNXTheme.textTertiary
        }
    }

    private func rowDetailColor(_ state: MilestoneRunState) -> Color {
        switch state {
        case .failed: return CastNXTheme.stateError
        case .running: return CastNXTheme.textPrimary
        default: return CastNXTheme.textSecondary
        }
    }

    private func rightDetailText(_ state: MilestoneRunState) -> String {
        switch state {
        case .pending: return ""
        case .completed(let detail): return detail ?? "完成"
        case .failed: return "失败"
        case .running(let detail, let frac):
            if let detail, !detail.isEmpty { return detail }
            if let frac { return "\(Int((frac * 100).rounded()))%" }
            return "进行中"
        }
    }
}
