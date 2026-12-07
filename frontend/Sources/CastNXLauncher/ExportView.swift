// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Modified for CastNX (2026):
//   - Adapted from S2Arm's ExportView concept to CastNX's 4-platform vision (`docs/02-ui-ux-design-spec.md` §4.2):
//     Mac + Android + iOS 26+ Shared Shell selectable cards, Windows ("Windows 版启动器提供") non-selectable card,
//     shared ADB & iOS device/signing bars, per-platform engine drawer with accurate save-interop badges, and inline preflight.

import CastNXCore
import CastNXModel
import SwiftUI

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
                    VStack(alignment: .leading, spacing: 14) {
                        headerRow
                        Text("出包到哪些平台")
                            .font(.manrope(12, .heavy))
                            .foregroundStyle(CastNXTheme.textTertiary)
                        platformCardsGrid

                        if session.androidSelected {
                            ExportDeviceBarView(
                                deviceStore: deviceStore,
                                exportOnly: $session.androidExportOnly,
                                onInstallAdb: {
                                    Task {
                                        appStore.showToast("正在安装 Android 连接工具…")
                                        _ = await engineStatus.repairToolchain(.installAndroidComponents)
                                        await deviceStore.refresh()
                                    }
                                }
                            )
                        }

                        if session.iosSelected {
                            ExportIOSDeviceBarView(
                                appleStore: appleDeviceStore,
                                exportOnly: $session.iosExportOnly,
                                onRefresh: {
                                    Task { await appleDeviceStore.refresh() }
                                }
                            )
                        }

                        ExportEngineDrawerView(game: game, session: session, deviceStore: deviceStore)
                    }
                    .padding(.horizontal, 40)
                    .padding(.top, 20)
                    .padding(.bottom, 24)
                }
                .scrollContentBackground(.hidden)

                bottomActionBar
            }

            if session.showPreflight {
                PreflightOverlayView(appStore: appStore, session: session)
                    .padding(.trailing, 40)
                    .padding(.bottom, 76)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeOut(duration: 0.18), value: session.showPreflight)
    }

    private var headerRow: some View {
        let art = artworkStore.artwork(for: game.titleID)
        return HStack(spacing: 16) {
            GameCoverArtView(
                titleID: game.titleID,
                coverURL: art.coverURL,
                bannerURL: art.bannerURL,
                cornerRadius: 14
            )
            .frame(width: 64, height: 64)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.4), radius: 8, y: 3)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(game.title)
                        .font(.manrope(CGFloat(DesignTokens.Typography.sectionTitle), .heavy))
                        .foregroundStyle(CastNXTheme.textPrimary)
                        .lineLimit(1)
                    Text(game.titleID)
                        .font(.castMono(12.5, .medium))
                        .foregroundStyle(CastNXTheme.textTertiary)
                }
                Text("\(game.contentSummary)（\(game.displayVersion)）· \(game.switchGeneration.displayLabel)\(game.switchGeneration == .switch2 ? "（免 prod.keys）" : "")")
                    .font(.manrope(13, .medium))
                    .foregroundStyle(CastNXTheme.textSecondary)
            }

            Spacer()

            Button("← 返回") {
                appStore.openHome()
            }
            .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
        }
        .padding(.bottom, 4)
    }

    private var platformCardsGrid: some View {
        HStack(spacing: 12) {
            selectablePlatformCard(
                target: .macOS,
                icon: "desktopcomputer",
                title: "这台 Mac",
                subtitle: "Apple Silicon · 生成 .app\(game.hasMacBuild ? " · 将覆盖已有版本" : "")",
                selected: session.macSelected
            ) {
                session.togglePlatform(.macOS)
            }

            selectablePlatformCard(
                target: .android,
                icon: "iphone.gen3",
                title: "Android 独立 APK",
                subtitle: "每款游戏一个 APK · 通过 adb 安装",
                selected: session.androidSelected
            ) {
                session.togglePlatform(.android)
            }

            selectablePlatformCard(
                target: .iOS,
                icon: "ipad.and.iphone",
                title: "iPhone / iPad 共享壳",
                subtitle: "iOS 26+ · 一次签名装多款\(game.hasIOSBuild ? " · 已嵌入共享壳" : "")",
                selected: session.iosSelected
            ) {
                session.togglePlatform(.iOS)
                if session.iosSelected {
                    Task { await appleDeviceStore.refresh() }
                }
            }

            disabledPlatformCard(
                target: .windowsX64,
                icon: "pc",
                title: "Windows",
                badge: "Windows 版启动器提供"
            )
        }
    }

    private func selectablePlatformCard(
        target: PlatformTarget,
        icon: String,
        title: String,
        subtitle: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let accent = CastNXTheme.color(for: target)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(accent)
                        .frame(width: 4, height: 14)
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(CastNXTheme.textPrimary)
                    Text(title)
                        .font(.manrope(14, .heavy))
                        .foregroundStyle(CastNXTheme.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    ZStack {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(selected ? CastNXTheme.primary : Color.clear)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(selected ? Color.clear : Color.white.opacity(0.30), lineWidth: 1.5)
                        if selected {
                            Text("✓")
                                .font(.manrope(11, .heavy))
                                .foregroundStyle(CastNXTheme.primaryInk)
                        }
                    }
                    .frame(width: 18, height: 18)
                }
                Text(subtitle)
                    .font(.manrope(12, .regular))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 102, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous)
                    .fill(selected ? CastNXTheme.surfaceSelected : CastNXTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous)
                    .stroke(selected ? accent : CastNXTheme.border, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func disabledPlatformCard(
        target: PlatformTarget,
        icon: String,
        title: String,
        badge: String
    ) -> some View {
        let accent = CastNXTheme.color(for: target)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(accent)
                    .frame(width: 4, height: 14)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Text(title)
                    .font(.manrope(14, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
            }
            Spacer(minLength: 4)
            Text(badge)
                .font(.manrope(11, .bold))
                .foregroundStyle(CastNXTheme.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 102, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).fill(CastNXTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).stroke(CastNXTheme.border, lineWidth: 1.5))
        .opacity(0.50)
    }

    private var bottomActionBar: some View {
        let count = session.selectedPlatforms.count
        let abbreviatedPath = engineStatus.exportRootDirectory.path
            .replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")

        return HStack(spacing: 12) {
            Text("导出目录")
                .font(.manrope(12.5, .medium))
                .foregroundStyle(CastNXTheme.textSecondary)
            Text(abbreviatedPath)
                .font(.castMono(12, .medium))
                .foregroundStyle(CastNXTheme.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            Button("更改") {
                if let dir = MacDesktopHelpers.pickDirectory(
                    title: "选择导出目录",
                    message: "CastNX 将把构建好的 Mac .app 和 Android 独立 APK 写入此目录"
                ) {
                    engineStatus.setExportRootDirectory(dir)
                    appStore.showToast("已更新导出目录")
                }
            }
            .buttonStyle(.plain)
            .font(.manrope(12.5, .bold))
            .foregroundStyle(CastNXTheme.platformMac)

            Spacer()

            if count == 0 {
                Text("至少勾选一个平台")
                    .font(.manrope(12, .semibold))
                    .foregroundStyle(CastNXTheme.stateWarn)
            }

            Button("取消") {
                appStore.openHome()
            }
            .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))

            Button("开始出包 · \(count) 个平台") {
                session.startPreflight(for: game)
            }
            .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
            .disabled(count == 0 || session.preflightRunning)
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 14)
        .background(CastNXTheme.canvas.opacity(0.75))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
        }
    }
}
