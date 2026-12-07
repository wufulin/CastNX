// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Modified for CastNX (2026):
//   - Adapted from S2Arm's Home gallery & hero concept to CastNX's MVP spec (`docs/02-ui-ux-design-spec.md` §4.1):
//     non-blocking two-column empty state (Switch 2 keyless import), TitleID-grouped shelf with
//     Mac/APK/Switch 2 badges, primary/secondary button flip, Android compat status, and side summary card.

import CastNXCore
import CastNXModel
import SwiftUI

public struct HomeView: View {
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var library: LibraryStore
    @ObservedObject private var engineStatus: EngineStatusStore
    @ObservedObject private var artworkStore: ArtworkStore

    public init(appStore: AppStore) {
        self.appStore = appStore
        self.library = appStore.library
        self.engineStatus = appStore.engineStatus
        self.artworkStore = appStore.artworkStore
    }

    public var body: some View {
        if library.entries.isEmpty {
            HomeEmptyStateView(appStore: appStore, engineStatus: engineStatus)
        } else {
            VStack(spacing: 0) {
                groupTabsBar
                coverGalleryShelf
                Spacer(minLength: 12)
                if let game = appStore.selectedGame, library.filteredEntries.contains(where: { $0.titleID == game.titleID }) {
                    heroSection(for: game)
                } else if let first = library.filteredEntries.first {
                    heroSection(for: first)
                } else {
                    emptySearchNotice
                }
            }
        }
    }

    private var groupTabsBar: some View {
        HStack(spacing: 6) {
            ForEach(LibraryFilterGroup.allCases) { group in
                let isSelected = library.filterGroup == group
                Button {
                    library.filterGroup = group
                    if let first = library.filteredEntries.first,
                       !library.filteredEntries.contains(where: { $0.titleID == appStore.selectedGameID }) {
                        appStore.selectedGameID = first.titleID
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(group.title)
                        Text("\(library.count(for: group))")
                            .font(.manrope(12, .bold).monospacedDigit())
                            .foregroundStyle(CastNXTheme.textTertiary)
                    }
                    .font(.manrope(13, .semibold))
                    .foregroundStyle(isSelected ? Color.white : CastNXTheme.textSecondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(
                        Capsule().fill(isSelected ? CastNXTheme.surfaceSelected : Color.clear)
                    )
                    .overlay(
                        Capsule().stroke(isSelected ? Color.white.opacity(0.16) : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            HStack(spacing: 10) {
                Button {
                    appStore.openFreeSpace(for: appStore.selectedGame, overview: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "internaldrive")
                            .font(.system(size: 11, weight: .semibold))
                        Text("存储总览")
                    }
                    .font(.manrope(12, .semibold))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)

                HStack(spacing: 6) {
                    keyCap("←")
                    keyCap("→")
                    Text("切换游戏")
                    keyCap("Enter")
                    Text("确认")
                }
                .font(.manrope(11.5, .medium))
                .foregroundStyle(CastNXTheme.textTertiary)
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, 18)
        .padding(.bottom, 4)
    }

    private var coverGalleryShelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(library.filteredEntries) { entry in
                    let isSelected = appStore.selectedGame?.titleID == entry.titleID
                    let art = artworkStore.artwork(for: entry.titleID)
                    GameGalleryTileView(entry: entry, artwork: art, isSelected: isSelected) {
                        withAnimation(.spring(response: DesignTokens.Motion.tileSpringResponse, dampingFraction: 0.82)) {
                            appStore.selectedGameID = entry.titleID
                        }
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 26)
        }
        .frame(minHeight: 234)
    }

    private func heroSection(for game: GameCatalogEntry) -> some View {
        let tuned = EngineCatalog.recommendedTunedEngine(for: game.titleID)
        return HStack(alignment: .bottom, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("\(game.switchGeneration.displayLabel) · \(game.displayVersion) · \(game.contentSummary)")
                        .font(.manrope(13, .semibold))
                        .foregroundStyle(CastNXTheme.textSecondary)

                    compatChip(game.androidCompat)

                    if let tuned {
                        Text("可选 \(tuned.shortName)")
                            .font(.manrope(11.5, .bold))
                            .foregroundStyle(Color(red: 0.992, green: 0.902, blue: 0.541))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(CastNXTheme.stateWarn.opacity(0.12)))
                            .overlay(Capsule().stroke(CastNXTheme.stateWarn.opacity(0.35), lineWidth: 1))
                    }
                }

                Text(game.title)
                    .font(.manrope(CGFloat(DesignTokens.Typography.heroTitle), .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 2)
                    .lineLimit(2)

                if let warning = game.warnings.first {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(CastNXTheme.stateWarn)
                        Text(warning.message)
                            .font(.manrope(12.5, .medium))
                            .foregroundStyle(Color(red: 0.992, green: 0.902, blue: 0.541))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(CastNXTheme.stateWarn.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(CastNXTheme.stateWarn.opacity(0.28), lineWidth: 1))
                }

                HStack(spacing: 12) {
                    if game.hasMacBuild, let macPath = game.macAppPath {
                        Button {
                            MacDesktopHelpers.launchMacApp(at: URL(fileURLWithPath: macPath))
                            appStore.showToast("正在启动 \(game.title)（Mac）")
                        } label: {
                            Text("▶ 开始游戏 (Mac)")
                        }
                        .buttonStyle(CastNXPrimaryButtonStyle(size: .hero))

                        Button {
                            appStore.openExport(for: game)
                        } label: {
                            Text("出包…")
                        }
                        .buttonStyle(CastNXSecondaryButtonStyle(size: .hero))
                    } else {
                        Button {
                            appStore.openExport(for: game)
                        } label: {
                            Text("出包…")
                        }
                        .buttonStyle(CastNXPrimaryButtonStyle(size: .hero))
                    }

                    Button {
                        appStore.openSaveCenter(for: game)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.left.arrow.right.circle")
                            Text("存档中心")
                        }
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .hero))

                    Button {
                        appStore.openFreeSpace(for: game, overview: false)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "internaldrive")
                            Text("释放空间")
                        }
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .hero))
                }
                .padding(.top, 8)
            }

            Spacer(minLength: 16)

            sideInfoCard(for: game, tuned: tuned)
        }
        .padding(.horizontal, 40)
        .padding(.bottom, 34)
    }

    private func sideInfoCard(for game: GameCatalogEntry, tuned: MacEngineOption?) -> some View {
        VStack(spacing: 8) {
            infoRow(label: "TitleID", value: game.titleID, mono: true)
            infoRow(
                label: "这台 Mac",
                value: game.hasMacBuild ? "✓ 已出包" : "未出包",
                highlight: game.hasMacBuild ? CastNXTheme.stateOk : nil
            )
            infoRow(
                label: "Android APK",
                value: game.hasAndroidBuild ? "✓ 已出包" : "未出包",
                highlight: game.hasAndroidBuild ? CastNXTheme.stateOk : nil
            )
            infoRow(
                label: "iOS 共享壳",
                value: game.hasIOSBuild ? "✓ 已嵌入" : "未出包",
                highlight: game.hasIOSBuild ? CastNXTheme.stateOk : nil
            )
            infoRow(
                label: "引擎",
                value: tuned != nil ? "通用引擎 · 可选特调" : "通用引擎"
            )
            if game.totalSizeBytes > 0 {
                infoRow(label: "源文件体积", value: ByteFormatter.format(game.totalSizeBytes), mono: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: CastNXTheme.Metrics.sideInfoWidth)
        .background(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).fill(CastNXTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).stroke(CastNXTheme.border, lineWidth: 1))
    }

    private func infoRow(label: String, value: String, mono: Bool = false, highlight: Color? = nil) -> some View {
        HStack {
            Text(label)
                .font(.manrope(12.5, .medium))
                .foregroundStyle(CastNXTheme.textSecondary)
            Spacer()
            Text(value)
                .font(mono ? .castMono(12, .semibold) : .manrope(12.5, .bold))
                .foregroundStyle(highlight ?? CastNXTheme.textPrimary)
                .lineLimit(1)
        }
    }

    private func compatChip(_ compat: AndroidCompatBadge) -> some View {
        let isPositive = compat.tier == .verifiedOnDevice || compat.tier == .playable
        return Text("Android：\(compat.label)")
            .font(.manrope(11.5, .bold))
            .foregroundStyle(isPositive ? CastNXTheme.stateOk : CastNXTheme.textSecondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule().fill(isPositive ? CastNXTheme.stateOk.opacity(0.10) : CastNXTheme.surface))
            .overlay(Capsule().stroke(isPositive ? CastNXTheme.stateOk.opacity(0.35) : CastNXTheme.border, lineWidth: 1))
    }

    private var emptySearchNotice: some View {
        VStack(spacing: 10) {
            Text("没有匹配的游戏")
                .font(.manrope(18, .bold))
                .foregroundStyle(CastNXTheme.textSecondary)
            Text("尝试搜索中文名、英文名、全拼或 16 位 TitleID")
                .font(.manrope(13, .regular))
                .foregroundStyle(CastNXTheme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 70)
    }

    private func keyCap(_ text: String) -> some View {
        Text(text)
            .font(.manrope(10.5, .bold))
            .foregroundStyle(CastNXTheme.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }
}

private struct GameGalleryTileView: View {
    let entry: GameCatalogEntry
    let artwork: GameArtworkFiles
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        let coverView = GameCoverArtView(
            titleID: entry.titleID,
            coverURL: artwork.coverURL,
            bannerURL: artwork.bannerURL,
            cornerRadius: CastNXTheme.Radii.tile
        )
        let hasArt = coverView.hasArtwork

        Button(action: onTap) {
            ZStack(alignment: .bottomLeading) {
                coverView

                if !hasArt {
                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.84)],
                        startPoint: UnitPoint(x: 0.5, y: 0.35),
                        endPoint: .bottom
                    )
                }

                VStack {
                    HStack(spacing: 4) {
                        if entry.switchGeneration == .switch2 {
                            Text("Switch 2")
                                .font(.manrope(9.5, .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(CastNXTheme.badgeSwitch2))
                                .shadow(color: .black.opacity(0.45), radius: 4, y: 1)
                        }
                        if !entry.warnings.isEmpty {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(CastNXTheme.stateWarn)
                        }
                        Spacer()
                        if entry.hasMacBuild {
                            platformBadge("Mac", color: CastNXTheme.platformMac)
                        }
                        if entry.hasAndroidBuild {
                            platformBadge("APK", color: CastNXTheme.platformAndroid)
                        }
                        if entry.hasIOSBuild {
                            platformBadge("iOS", color: CastNXTheme.platformIOS)
                        }
                    }
                    .padding(9)
                    Spacer()
                }

                if !hasArt {
                    Text(entry.title)
                        .font(.manrope(12.5, .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .shadow(color: .black.opacity(0.8), radius: 4, y: 2)
                        .padding(12)
                }
            }
            .frame(width: CastNXTheme.Metrics.tileWidth, height: CastNXTheme.Metrics.tileHeight)
            .clipShape(RoundedRectangle(cornerRadius: CastNXTheme.Radii.tile, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CastNXTheme.Radii.tile, style: .continuous)
                    .stroke(isSelected ? CastNXTheme.primary : Color.white.opacity(0.14), lineWidth: isSelected ? 2.2 : 1)
            )
            .shadow(
                color: isSelected ? Color.black.opacity(0.65) : Color.black.opacity(0.32),
                radius: isSelected ? 22 : 10,
                y: isSelected ? 10 : 4
            )
            .scaleEffect(isSelected ? CastNXTheme.Metrics.tileSelectedScale : 1.0)
            .padding(.horizontal, isSelected ? 10 : 0)
        }
        .buttonStyle(.plain)
    }

    private func platformBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.manrope(9.5, .heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.black.opacity(0.62)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(color.opacity(0.65), lineWidth: 1))
    }
}

/// Non-blocking two-column onboarding card (`docs/02-ui-ux-design-spec.md` §4.1).
/// Never locks game drop behind `prod.keys` so Switch 2 `.nup` / dump folders work immediately.
public struct HomeEmptyStateView: View {
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var engineStatus: EngineStatusStore

    public init(appStore: AppStore, engineStatus: EngineStatusStore) {
        self.appStore = appStore
        self.engineStatus = engineStatus
    }

    public var body: some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 0) {
                Text("欢迎使用 \(BrandConfig.appName)")
                    .font(.manrope(24, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Text("导入 Switch 1 密钥或直接拖入游戏即可开始（Switch 2 .nup / 导出目录无需密钥）")
                    .font(.manrope(13.5, .regular))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .padding(.top, 6)
                    .padding(.bottom, 22)

                HStack(spacing: 16) {
                    onboardingCard(
                        number: "1",
                        title: "导入 prod.keys（Switch 1 必需）",
                        bodyText: "把 prod.keys 拖到窗口，或点击选择文件。Switch 2 游戏可跳过此步",
                        done: engineStatus.hasProdKeys,
                        footer: {
                            HStack(spacing: 6) {
                                if engineStatus.hasProdKeys {
                                    tagPill(
                                        "✓ \(engineStatus.prodKeysValidation?.summary ?? "已校验，可解开 Switch 1 本体与更新")",
                                        positive: true
                                    )
                                } else {
                                    tagPill("未导入（Switch 2 游戏无需导入）", positive: false)
                                }
                            }
                        },
                        action: {
                            if let url = MacDesktopHelpers.pickProdKeysFile() {
                                do {
                                    let res = try engineStatus.importProdKeys(from: url)
                                    appStore.showToast("prod.keys 校验通过：\(res.summary)")
                                } catch {
                                    appStore.showToast(error.localizedDescription)
                                }
                            }
                        }
                    )

                    onboardingCard(
                        number: "2",
                        title: "拖入第一款游戏",
                        bodyText: "按 TitleID 自动合并本体、最新更新和 DLC，先入库再按需出包",
                        done: false,
                        footer: {
                            HStack(spacing: 6) {
                                tagPill("文件夹", positive: false)
                                tagPill("NSP / XCI", positive: false)
                                tagPill("NSZ / XCZ", positive: false)
                                tagPill("Switch 2 NUP", positive: false)
                            }
                        },
                        action: {
                            let urls = MacDesktopHelpers.pickGameFilesOrFolders()
                            if !urls.isEmpty {
                                appStore.handleDroppedURLs(urls)
                            }
                        }
                    )
                }

                Text("只支持你自己合法提取的游戏和密钥 · \(BrandConfig.appName) 不提供任何游戏、密钥或固件")
                    .font(.manrope(12, .regular))
                    .foregroundStyle(CastNXTheme.textTertiary)
                    .padding(.top, 18)
            }
            .padding(32)
            .frame(width: CastNXTheme.Metrics.emptyCardWidth)
            .background(RoundedRectangle(cornerRadius: CastNXTheme.Radii.emptyCard, style: .continuous).fill(CastNXTheme.surface))
            .overlay(RoundedRectangle(cornerRadius: CastNXTheme.Radii.emptyCard, style: .continuous).stroke(CastNXTheme.border, lineWidth: 1))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func onboardingCard<Footer: View>(
        number: String,
        title: String,
        bodyText: String,
        done: Bool,
        @ViewBuilder footer: () -> Footer,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Text(done ? "✓" : number)
                    .font(.manrope(13, .heavy))
                    .foregroundStyle(CastNXTheme.primaryInk)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(done ? CastNXTheme.stateOk : CastNXTheme.primary))

                Text(title)
                    .font(.manrope(16, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)

                Text(bodyText)
                    .font(.manrope(12.5, .regular))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 10)
                footer()
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 196, maxHeight: 196, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.02))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(
                        done ? CastNXTheme.stateOk.opacity(0.55) : Color.white.opacity(0.20),
                        style: done ? StrokeStyle(lineWidth: 1.5) : StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func tagPill(_ text: String, positive: Bool) -> some View {
        Text(text)
            .font(.manrope(11, .semibold))
            .foregroundStyle(positive ? CastNXTheme.stateOk : CastNXTheme.textSecondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(positive ? CastNXTheme.stateOk.opacity(0.12) : Color.white.opacity(0.07)))
    }
}
