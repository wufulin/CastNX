// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Karto Contributors

import KartoCore
import KartoModel
import SwiftUI

/// Primary Home screen implementing Karto's console-style library gallery, hero stage,
/// non-blocking two-column onboarding empty state, and side metadata card (`docs/02-ui-ux-design-spec.md` §4.1).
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
            emptyOnboardingView
        } else {
            populatedLibraryView
        }
    }

    // MARK: - Non-Blocking Empty State

    private var emptyOnboardingView: some View {
        VStack {
            Spacer(minLength: 24)

            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("欢迎使用 \(BrandConfig.appName)")
                        .font(.manrope(24, .heavy))
                        .foregroundStyle(KartoTheme.textPrimary)
                    Text("将你合法提取的 Switch 1 / Switch 2 游戏转为 macOS、Android 与 iOS 原生程序")
                        .font(.manrope(13.5, .medium))
                        .foregroundStyle(KartoTheme.textSecondary)
                }

                HStack(alignment: .top, spacing: 18) {
                    onboardingKeysColumn
                    onboardingImportColumn
                }
                .fixedSize(horizontal: false, vertical: true)

                Divider().overlay(KartoTheme.border)

                HStack(spacing: 12) {
                    engineReadyPill
                    Spacer()
                    Button {
                        appStore.openFreeSpace(overview: true)
                    } label: {
                        Label("存储空间总览", systemImage: "internaldrive")
                    }
                    .buttonStyle(KartoSecondaryButtonStyle(size: .small))
                }
            }
            .padding(28)
            .frame(maxWidth: KartoTheme.Metrics.emptyCardWidth)
            .background(
                RoundedRectangle(cornerRadius: KartoTheme.Radii.emptyCard, style: .continuous)
                    .fill(KartoTheme.surfaceModal.opacity(0.92))
            )
            .overlay(
                RoundedRectangle(cornerRadius: KartoTheme.Radii.emptyCard, style: .continuous)
                    .stroke(Color.white.opacity(0.11), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 32, y: 14)

            Spacer(minLength: 32)
        }
        .padding(.horizontal, KartoTheme.Spacing.page)
    }

    private var onboardingKeysColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                stepBadge("1", done: engineStatus.hasProdKeys)
                Text("导入 prod.keys")
                    .font(.manrope(15, .heavy))
                    .foregroundStyle(KartoTheme.textPrimary)
                Spacer()
                if engineStatus.hasProdKeys {
                    Text("已就绪")
                        .font(.manrope(11, .bold))
                        .foregroundStyle(KartoTheme.stateOk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(KartoTheme.stateOk.opacity(0.14)))
                } else {
                    Text("Switch 2 免密钥")
                        .font(.manrope(11, .bold))
                        .foregroundStyle(KartoTheme.badgeSwitch2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(KartoTheme.badgeSwitch2.opacity(0.16)))
                }
            }

            if engineStatus.hasProdKeys, let summary = engineStatus.prodKeysValidation?.summary {
                Text("已完成校验（\(summary)），支持解包 Switch 1 游戏及更新补丁")
                    .font(.manrope(12.5, .regular))
                    .foregroundStyle(KartoTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Switch 1 游戏解包需要从自有主机导出的 prod.keys；Switch 2（.nup 或导出目录）无需密钥，可直接跳过此步")
                    .font(.manrope(12.5, .regular))
                    .foregroundStyle(KartoTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button(engineStatus.hasProdKeys ? "更换 prod.keys…" : "导入 prod.keys…") {
                if let url = MacDesktopHelpers.pickProdKeysFile() {
                    appStore.handleDroppedURLs([url])
                }
            }
            .buttonStyle(KartoSecondaryButtonStyle(size: .medium))
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: KartoTheme.Radii.card, style: .continuous).fill(KartoTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: KartoTheme.Radii.card, style: .continuous).stroke(KartoTheme.border, lineWidth: 1))
    }

    private var onboardingImportColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                stepBadge("2", done: false)
                Text("添加第一款游戏")
                    .font(.manrope(15, .heavy))
                    .foregroundStyle(KartoTheme.textPrimary)
            }

            Text("拖入文件夹、NSP、NSZ、XCI、XCZ 或 Switch 2 NUP，Karto 会按 TitleID 自动合并本体、最新更新与 DLC")
                .font(.manrope(12.5, .regular))
                .foregroundStyle(KartoTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            HStack(spacing: 10) {
                Button("选择游戏文件或文件夹") {
                    let urls = MacDesktopHelpers.pickGameFilesOrFolders()
                    if !urls.isEmpty {
                        appStore.handleDroppedURLs(urls)
                    }
                }
                .buttonStyle(KartoPrimaryButtonStyle(size: .medium))
            }

            Text("或直接拖拽到窗口任意位置")
                .font(.manrope(11.5, .medium))
                .foregroundStyle(KartoTheme.textTertiary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: KartoTheme.Radii.card, style: .continuous).fill(KartoTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: KartoTheme.Radii.card, style: .continuous).stroke(KartoTheme.focusBorder.opacity(0.6), lineWidth: 1))
    }

    private func stepBadge(_ text: String, done: Bool) -> some View {
        ZStack {
            Circle()
                .fill(done ? KartoTheme.stateOk.opacity(0.2) : Color.white.opacity(0.1))
                .frame(width: 24, height: 24)
            if done {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(KartoTheme.stateOk)
            } else {
                Text(text)
                    .font(.manrope(12, .heavy))
                    .foregroundStyle(KartoTheme.textPrimary)
            }
        }
    }

    private var engineReadyPill: some View {
        HStack(spacing: 7) {
            StatusDotView(color: engineStatus.syncState.isReady ? KartoTheme.stateOk : KartoTheme.stateWarn)
            Text(engineStatus.syncState.summary)
                .font(.manrope(12, .medium))
                .foregroundStyle(KartoTheme.textSecondary)
                .lineLimit(1)
        }
    }

    // MARK: - Populated Console Library View

    private var populatedLibraryView: some View {
        let filtered = library.filteredEntries
        let selected = appStore.selectedGame

        return VStack(alignment: .leading, spacing: 0) {
            filterHeaderBar
                .padding(.horizontal, KartoTheme.Spacing.page)
                .padding(.top, 14)

            if filtered.isEmpty {
                emptyFilterResultsView
            } else {
                shelfRow(entries: filtered, selectedID: selected?.titleID)
                    .padding(.top, 10)

                Spacer(minLength: 12)

                if let game = selected {
                    heroAndMetaFooter(game: game)
                        .padding(.horizontal, KartoTheme.Spacing.page)
                        .padding(.bottom, 28)
                }
            }
        }
    }

    private var filterHeaderBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(LibraryFilterGroup.allCases) { group in
                    let active = library.filterGroup == group
                    let count = library.count(for: group)
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            library.filterGroup = group
                            if let current = appStore.selectedGameID,
                               !library.filteredEntries.contains(where: { $0.titleID == current }) {
                                appStore.selectedGameID = library.filteredEntries.first?.titleID
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(group.title)
                            Text("\(count)")
                                .font(.manrope(11, .heavy).monospacedDigit())
                                .foregroundStyle(active ? KartoTheme.primaryInk.opacity(0.75) : KartoTheme.textTertiary)
                        }
                        .font(.manrope(12.5, active ? .heavy : .semibold))
                        .foregroundStyle(active ? KartoTheme.primaryInk : KartoTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(active ? KartoTheme.primary : Color.black.opacity(0.28))
                        )
                        .overlay(
                            Capsule().stroke(active ? Color.clear : Color.white.opacity(0.12), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            Button {
                appStore.openFreeSpace(overview: true)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("存储空间")
                }
            }
            .buttonStyle(KartoSecondaryButtonStyle(size: .small))
        }
    }

    private var emptyFilterResultsView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(KartoTheme.textTertiary)
            Text("没有匹配的游戏")
                .font(.manrope(16, .heavy))
                .foregroundStyle(KartoTheme.textPrimary)
            Text("试试清除搜索词或切回「全部」分组")
                .font(.manrope(13, .regular))
                .foregroundStyle(KartoTheme.textSecondary)
            Button("重置筛选") {
                library.searchQuery = ""
                library.filterGroup = .all
            }
            .buttonStyle(KartoSecondaryButtonStyle(size: .small))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func shelfRow(entries: [GameCatalogEntry], selectedID: String?) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .center, spacing: 22) {
                    ForEach(entries) { entry in
                        let isSelected = entry.titleID == selectedID
                        gameTile(entry: entry, isSelected: isSelected)
                            .id(entry.titleID)
                    }
                }
                .padding(.horizontal, KartoTheme.Spacing.page)
                .padding(.vertical, 22)
            }
            .onChange(of: selectedID) { _, newID in
                if let newID {
                    withAnimation(.spring(response: DesignTokens.Motion.tileSpringResponse, dampingFraction: 0.82)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
    }

    private func gameTile(entry: GameCatalogEntry, isSelected: Bool) -> some View {
        let art = artworkStore.artwork(for: entry.titleID)
        let tileW = KartoTheme.Metrics.tileWidth
        let tileH = KartoTheme.Metrics.tileHeight

        return VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                GameCoverArtView(
                    titleID: entry.titleID,
                    coverURL: art.coverURL,
                    bannerURL: art.bannerURL,
                    cornerRadius: KartoTheme.Radii.tile
                )
                .frame(width: tileW, height: tileH)
                .overlay {
                    if KartoArtworkImageCache.image(at: art.coverURL) == nil
                        && KartoArtworkImageCache.image(at: art.bannerURL) == nil {
                        VStack(alignment: .leading) {
                            Spacer()
                            Text(entry.title)
                                .font(.manrope(13.5, .heavy))
                                .foregroundStyle(.white)
                                .lineLimit(3)
                                .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: KartoTheme.Radii.tile, style: .continuous)
                        .stroke(isSelected ? KartoTheme.focusBorder : Color.white.opacity(0.12), lineWidth: isSelected ? 2 : 1)
                )
                .shadow(color: .black.opacity(isSelected ? 0.62 : 0.34), radius: isSelected ? 22 : 10, y: isSelected ? 10 : 4)

                HStack(spacing: 4) {
                    if entry.switchGeneration == .switch2 {
                        Text("NS2")
                            .font(.manrope(10, .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(RoundedRectangle(cornerRadius: KartoTheme.Radii.badge, style: .continuous).fill(KartoTheme.badgeSwitch2))
                    }
                    Spacer()
                    if !entry.warnings.isEmpty {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(KartoTheme.stateWarn)
                            .padding(5)
                            .background(Circle().fill(Color.black.opacity(0.62)))
                    }
                }
                .padding(8)
                .frame(width: tileW)
            }
            .scaleEffect(isSelected ? KartoTheme.Metrics.tileSelectedScale : 1.0)
            .animation(.spring(response: DesignTokens.Motion.tileSpringResponse, dampingFraction: 0.78), value: isSelected)

            HStack(spacing: 5) {
                if entry.hasMacBuild {
                    platformMicroTag("Mac", color: KartoTheme.platformMac)
                }
                if entry.hasAndroidBuild {
                    platformMicroTag("APK", color: KartoTheme.platformAndroid)
                }
                if entry.hasIOSBuild {
                    platformMicroTag("iOS", color: KartoTheme.platformIOS)
                }
                if !entry.hasMacBuild && !entry.hasAndroidBuild && !entry.hasIOSBuild {
                    Text("未出包")
                        .font(.manrope(10.5, .semibold))
                        .foregroundStyle(KartoTheme.textTertiary)
                }
            }
            .padding(.top, isSelected ? 8 : 2)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            appStore.selectedGameID = entry.titleID
        }
        .onTapGesture(count: 2) {
            appStore.selectedGameID = entry.titleID
            if entry.hasMacBuild, let macPath = entry.macAppPath {
                MacDesktopHelpers.launchMacApp(at: URL(fileURLWithPath: macPath))
                appStore.showToast("正在启动 \(entry.title)（Mac）")
            } else {
                appStore.openExport(for: entry)
            }
        }
    }

    private func platformMicroTag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.manrope(10, .heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color.opacity(0.16)))
    }

    // MARK: - Hero Stage & Side Summary Card

    private func heroAndMetaFooter(game: GameCatalogEntry) -> some View {
        HStack(alignment: .bottom, spacing: 28) {
            VStack(alignment: .leading, spacing: 12) {
                heroEyebrow(game: game)

                VStack(alignment: .leading, spacing: 4) {
                    Text(game.title)
                        .font(.manrope(CGFloat(DesignTokens.Typography.heroTitle), .heavy))
                        .foregroundStyle(KartoTheme.textPrimary)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.45), radius: 10, y: 2)

                    if let en = game.englishTitle, !en.isEmpty, en.caseInsensitiveCompare(game.title) != .orderedSame {
                        Text(en)
                            .font(.manrope(13.5, .semibold))
                            .foregroundStyle(KartoTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                if !game.warnings.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(game.warnings) { warning in
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(KartoTheme.stateWarn)
                                Text(warning.message)
                                    .font(.manrope(12, .semibold))
                                    .foregroundStyle(KartoTheme.stateWarn)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KartoTheme.stateWarn.opacity(0.10)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(KartoTheme.stateWarn.opacity(0.32), lineWidth: 1))
                }

                heroActionButtons(game: game)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            sideInfoCard(game: game)
        }
    }

    private func heroEyebrow(game: GameCatalogEntry) -> some View {
        HStack(spacing: 8) {
            Text(game.switchGeneration.displayLabel)
                .font(.manrope(11.5, .heavy))
                .foregroundStyle(game.switchGeneration == .switch2 ? .white : KartoTheme.textPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: KartoTheme.Radii.badge, style: .continuous)
                        .fill(game.switchGeneration == .switch2 ? KartoTheme.badgeSwitch2 : Color.white.opacity(0.12))
                )

            Text("\(game.displayVersion) · \(game.contentSummary)")
                .font(.manrope(12.5, .semibold))
                .foregroundStyle(KartoTheme.textSecondary)

            Text("·")
                .foregroundStyle(KartoTheme.textTertiary)

            HStack(spacing: 5) {
                StatusDotView(color: compatColor(for: game.androidCompat.tier), size: 6)
                Text("Android：\(game.androidCompat.label)")
                    .font(.manrope(12.5, .semibold))
                    .foregroundStyle(compatColor(for: game.androidCompat.tier))
            }
            .help(game.androidCompat.detail ?? "")
        }
    }

    private func heroActionButtons(game: GameCatalogEntry) -> some View {
        HStack(spacing: 10) {
            if game.hasMacBuild, let macPath = game.macAppPath {
                Button {
                    MacDesktopHelpers.launchMacApp(at: URL(fileURLWithPath: macPath))
                    appStore.showToast("正在启动 \(game.title)（Mac）")
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11.5, weight: .bold))
                        Text("开始游戏 (Mac)")
                    }
                }
                .buttonStyle(KartoPrimaryButtonStyle(size: .large))

                Button("出包…") {
                    appStore.openExport(for: game)
                }
                .buttonStyle(KartoSecondaryButtonStyle(size: .large))
            } else {
                Button("出包…") {
                    appStore.openExport(for: game)
                }
                .buttonStyle(KartoPrimaryButtonStyle(size: .large))
            }

            Button {
                appStore.openSaveCenter(for: game)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .bold))
                    Text("存档中心")
                }
            }
            .buttonStyle(KartoSecondaryButtonStyle(size: .medium))

            Button {
                appStore.openFreeSpace(for: game, overview: false)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                    Text("空间清理")
                }
            }
            .buttonStyle(KartoSecondaryButtonStyle(size: .medium))
        }
    }

    private func sideInfoCard(game: GameCatalogEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("TITLE ID")
                    .font(.manrope(10.5, .heavy))
                    .foregroundStyle(KartoTheme.textTertiary)
                Spacer()
                Text(game.titleID)
                    .font(.castMono(11.5, .semibold))
                    .foregroundStyle(KartoTheme.textPrimary)
            }

            if game.totalSizeBytes > 0 {
                HStack {
                    Text("源文件大小")
                        .font(.manrope(12, .medium))
                        .foregroundStyle(KartoTheme.textTertiary)
                    Spacer()
                    Text(KartoFormat.bytes(game.totalSizeBytes))
                        .font(.manrope(12, .bold).monospacedDigit())
                        .foregroundStyle(KartoTheme.textSecondary)
                }
            }

            if let detail = game.androidCompat.detail, !detail.isEmpty {
                Text(detail)
                    .font(.manrope(11.5, .regular))
                    .foregroundStyle(KartoTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().overlay(KartoTheme.border)

            HStack(spacing: 6) {
                builtStatusPill("Mac", active: game.hasMacBuild, color: KartoTheme.platformMac)
                builtStatusPill("Android", active: game.hasAndroidBuild, color: KartoTheme.platformAndroid)
                builtStatusPill("iOS", active: game.hasIOSBuild, color: KartoTheme.platformIOS)
            }

            if game.requiresProdKeys && !engineStatus.hasProdKeys {
                HStack(spacing: 6) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(KartoTheme.stateWarn)
                    Text("出包前需补导入 prod.keys")
                        .font(.manrope(11.5, .semibold))
                        .foregroundStyle(KartoTheme.stateWarn)
                    Spacer()
                    Button("导入") {
                        if let url = MacDesktopHelpers.pickProdKeysFile() {
                            appStore.handleDroppedURLs([url])
                        }
                    }
                    .buttonStyle(KartoSecondaryButtonStyle(size: .small))
                }
            }

            HStack {
                if let sourceDir = game.sourceDirectory {
                    Button("显示源文件") {
                        MacDesktopHelpers.revealInFinder(sourceDir)
                    }
                    .buttonStyle(.plain)
                    .font(.manrope(11.5, .semibold))
                    .foregroundStyle(KartoTheme.platformMac)
                }
                Spacer()
                Button("移出游戏库") {
                    library.remove(titleID: game.titleID)
                    appStore.selectedGameID = library.filteredEntries.first?.titleID
                    appStore.showToast("已从游戏库移出「\(game.title)」（不删除源文件与存档）")
                }
                .buttonStyle(.plain)
                .font(.manrope(11.5, .medium))
                .foregroundStyle(KartoTheme.textTertiary)
            }
        }
        .padding(16)
        .frame(width: KartoTheme.Metrics.sideInfoWidth, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: KartoTheme.Radii.card, style: .continuous)
                .fill(Color.black.opacity(0.42))
        )
        .overlay(
            RoundedRectangle(cornerRadius: KartoTheme.Radii.card, style: .continuous)
                .stroke(Color.white.opacity(0.11), lineWidth: 1)
        )
    }

    private func builtStatusPill(_ title: String, active: Bool, color: Color) -> some View {
        HStack(spacing: 4) {
            StatusDotView(color: active ? color : KartoTheme.textTertiary.opacity(0.5), size: 5.5)
            Text(title)
                .font(.manrope(11, .bold))
                .foregroundStyle(active ? color : KartoTheme.textTertiary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(active ? color.opacity(0.14) : Color.white.opacity(0.04))
        )
    }

    private func compatColor(for tier: AndroidCompatBadge.Tier) -> Color {
        switch tier {
        case .verifiedOnDevice, .playable: return KartoTheme.stateOk
        case .inGame: return KartoTheme.stateWarn
        case .unverified: return KartoTheme.textTertiary
        }
    }
}
