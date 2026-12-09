// SPDX-License-Identifier: MIT
// Copyright (c) 2026 CastNX Contributors

import CastNXCore
import CastNXModel
import SwiftUI

/// Four-platform Export configuration page (`docs/02-ui-ux-design-spec.md` §4.2 & `Phase I1`).
///
/// Presents selectable macOS / Android / iOS 26+ Shared Shell targets alongside the
/// Windows 11 x64 companion card, contextual device bars, collapsible engine drawer,
/// and inline preflight overlay.
public struct ExportView: View {
    public let game: GameCatalogEntry
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var session: ExportSessionStore
    @ObservedObject private var deviceStore: AndroidDeviceStore
    @ObservedObject private var appleDeviceStore: AppleDeviceStore
    @ObservedObject private var engineStatus: EngineStatusStore
    @ObservedObject private var artworkStore: ArtworkStore

    public init(game: GameCatalogEntry, appStore: AppStore) {
        self.game = game
        self.appStore = appStore
        self.session = appStore.exportSession
        self.deviceStore = appStore.deviceStore
        self.appleDeviceStore = appStore.appleDeviceStore
        self.engineStatus = appStore.engineStatus
        self.artworkStore = appStore.artworkStore
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        gameSummaryHeader
                        platformCardsSection

                        if session.androidSelected {
                            ExportDeviceBarView(
                                deviceStore: deviceStore,
                                exportOnly: $session.androidExportOnly,
                                onInstallAdb: { installAdbTools() }
                            )
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        if session.iosSelected {
                            ExportIOSDeviceBarView(
                                appleStore: appleDeviceStore,
                                exportOnly: $session.iosExportOnly,
                                onRefresh: {
                                    Task { await appleDeviceStore.refresh() }
                                }
                            )
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        ExportEngineDrawerView(
                            game: game,
                            session: session,
                            deviceStore: deviceStore
                        )
                    }
                    .padding(.horizontal, CastNXTheme.Spacing.page)
                    .padding(.top, 20)
                    .padding(.bottom, 28)
                }

                Divider().overlay(CastNXTheme.border)

                exportActionFooter
                    .padding(.horizontal, CastNXTheme.Spacing.page)
                    .padding(.vertical, 14)
                    .background(CastNXTheme.canvas.opacity(0.76))
            }

            if session.showPreflight {
                PreflightOverlayView(appStore: appStore, session: session)
                    .padding(.trailing, CastNXTheme.Spacing.page)
                    .padding(.bottom, 76)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .zIndex(20)
            }
        }
        .animation(.easeOut(duration: 0.18), value: session.androidSelected)
        .animation(.easeOut(duration: 0.18), value: session.iosSelected)
        .animation(.easeOut(duration: 0.18), value: session.showPreflight)
    }

    // MARK: - Game Header

    private var gameSummaryHeader: some View {
        let art = artworkStore.artwork(for: game.titleID)
        return HStack(spacing: 16) {
            GameCoverArtView(
                titleID: game.titleID,
                coverURL: art.coverURL,
                bannerURL: art.bannerURL,
                cornerRadius: 14
            )
            .frame(width: 60, height: 60)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(game.title)
                        .font(.manrope(CGFloat(DesignTokens.Typography.sectionTitle), .heavy))
                        .foregroundStyle(CastNXTheme.textPrimary)
                        .lineLimit(1)

                    Text(game.titleID)
                        .font(.castMono(12, .semibold))
                        .foregroundStyle(CastNXTheme.textTertiary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.06)))
                }

                HStack(spacing: 8) {
                    Text(game.switchGeneration.displayLabel)
                        .font(.manrope(11.5, .bold))
                        .foregroundStyle(game.switchGeneration == .switch2 ? CastNXTheme.badgeSwitch2 : CastNXTheme.textSecondary)
                    Text("·")
                        .foregroundStyle(CastNXTheme.textTertiary)
                    Text("\(game.displayVersion) · \(game.contentSummary)")
                        .font(.manrope(12.5, .medium))
                        .foregroundStyle(CastNXTheme.textSecondary)
                    if game.totalSizeBytes > 0 {
                        Text("·")
                            .foregroundStyle(CastNXTheme.textTertiary)
                        Text(CastNXFormat.bytes(game.totalSizeBytes))
                            .font(.manrope(12.5, .semibold).monospacedDigit())
                            .foregroundStyle(CastNXTheme.textSecondary)
                    }
                }
            }

            Spacer(minLength: 12)

            Button {
                session.showPreflight = false
                appStore.openHome()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold))
                    Text("返回游戏库")
                }
            }
            .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
        }
    }

    // MARK: - Four-Platform Selection Grid

    private var platformCardsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("出包到哪些平台")
                    .font(.manrope(14, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Spacer()
                if session.macSelected && session.androidSelected {
                    Text("将先构建 Mac，Android 自动复用解包种子")
                        .font(.manrope(12, .medium))
                        .foregroundStyle(CastNXTheme.textTertiary)
                }
            }

            HStack(spacing: 12) {
                platformCard(
                    target: .macOS,
                    icon: "laptopcomputer",
                    title: "这台 Mac",
                    subtitle: "Apple Silicon 原生 .app · Metal",
                    tag: game.hasMacBuild ? "已出包" : nil,
                    selected: session.macSelected,
                    enabled: true
                )

                platformCard(
                    target: .android,
                    icon: "iphone.gen3",
                    title: "Android 独立 APK",
                    subtitle: "Vulkan · 免 JDK 打包 · adb 安装",
                    tag: androidTag,
                    selected: session.androidSelected,
                    enabled: true
                )

                platformCard(
                    target: .iOS,
                    icon: "ipad.and.iphone",
                    title: "iPhone / iPad",
                    subtitle: "iOS 26+ 共享壳 · Metal 4",
                    tag: iosTag,
                    selected: session.iosSelected,
                    enabled: true
                )

                platformCard(
                    target: .windowsX64,
                    icon: "desktopcomputer",
                    title: "Windows 11 x64",
                    subtitle: "Windows 版启动器提供",
                    tag: "Windows 端",
                    selected: false,
                    enabled: false
                )
            }
        }
    }

    private var androidTag: String? {
        if !engineStatus.keystoreStatus.canProceedWithAndroidExport {
            return "首次需备份签名"
        }
        return game.hasAndroidBuild ? "已出包" : nil
    }

    private var iosTag: String? {
        let count = appleDeviceStore.shellState.games.count
        if count > 0 {
            return "壳内 \(count) 款"
        }
        return game.hasIOSBuild ? "已入壳" : "iOS 26+"
    }

    private func platformCard(
        target: PlatformTarget,
        icon: String,
        title: String,
        subtitle: String,
        tag: String?,
        selected: Bool,
        enabled: Bool
    ) -> some View {
        let accent = CastNXTheme.accent(for: target)
        let shape = RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous)

        return Button {
            guard enabled else { return }
            session.togglePlatform(target)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(enabled ? accent : CastNXTheme.textTertiary)

                    Spacer()

                    if enabled {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(selected ? accent : CastNXTheme.textTertiary)
                    } else {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CastNXTheme.textTertiary)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.manrope(14, .heavy))
                        .foregroundStyle(enabled ? CastNXTheme.textPrimary : CastNXTheme.textSecondary)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.manrope(11.5, .medium))
                        .foregroundStyle(enabled ? CastNXTheme.textSecondary : CastNXTheme.textSecondary.opacity(0.8))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                if let tag {
                    Text(tag)
                        .font(.manrope(10.5, .bold))
                        .foregroundStyle(enabled ? accent : CastNXTheme.textSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule().fill(enabled ? accent.opacity(0.14) : Color.white.opacity(0.07))
                        )
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .background(
                shape.fill(selected ? accent.opacity(0.10) : CastNXTheme.surface)
            )
            .overlay(
                shape.stroke(selected ? accent.opacity(0.55) : CastNXTheme.border, lineWidth: selected ? 1.5 : 1)
            )
            .opacity(enabled ? 1.0 : 0.68)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: - Sticky Action Footer

    private var exportActionFooter: some View {
        let count = session.selectedPlatforms.count

        return HStack(spacing: 12) {
            HStack(spacing: 8) {
                Text("导出目录")
                    .font(.manrope(12, .semibold))
                    .foregroundStyle(CastNXTheme.textTertiary)
                Text(CastNXFormat.abbreviatedPath(engineStatus.exportRootDirectory.path))
                    .font(.castMono(12, .medium))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("更改") {
                    if let dir = MacDesktopHelpers.pickDirectory(
                        title: "选择 CastNX 导出目录",
                        message: "生成的 Mac .app、Android APK 及相关文件将存放在此目录",
                        initialDirectory: engineStatus.exportRootDirectory
                    ) {
                        engineStatus.setExportRootDirectory(dir)
                    }
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
            }

            Spacer(minLength: 12)

            Button("取消") {
                session.showPreflight = false
                appStore.openHome()
            }
            .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))

            Button(count > 0 ? "开始出包 · \(count) 个平台" : "请先选择平台") {
                session.startPreflight(for: game)
            }
            .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
            .disabled(count == 0 || session.preflightRunning)
        }
    }

    private func installAdbTools() {
        Task {
            appStore.showToast("正在安装 Android 连接工具（adb）…")
            let res = await engineStatus.repairToolchain(.installAndroidComponents)
            await deviceStore.refresh()
            appStore.showToast(res.succeeded ? "Android 连接工具已就绪" : "安装未完成，请检查 Homebrew / Android 命令行工具")
        }
    }
}
