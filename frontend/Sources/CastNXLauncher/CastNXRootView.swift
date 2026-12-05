import CastNXCore
import CastNXModel
import SwiftUI

/// Phase P0 baseline launcher shell connecting CastNXModel to reusable SwiftUI components.
public struct CastNXRootView: View {
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var library: LibraryStore
    @ObservedObject private var engineStatus: EngineStatusStore

    public init(store: AppStore) {
        self.appStore = store
        self.library = store.library
        self.engineStatus = store.engineStatus
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().overlay(CastNXTheme.border)
            HStack(spacing: 0) {
                librarySidebar
                    .frame(width: 280)
                Divider().overlay(CastNXTheme.border)
                detailWorkspace
            }
            Divider().overlay(CastNXTheme.border)
            complianceFooter
        }
        .background(CastNXTheme.canvas)
        .foregroundStyle(CastNXTheme.textPrimary)
        .onAppear {
            appStore.bootstrap()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(BrandConfig.appName)
                    .font(.title2.weight(.semibold))
                Text("Switch 1 / Switch 2 原生移植工作台")
                    .font(.caption)
                    .foregroundStyle(CastNXTheme.textSecondary)
            }
            Spacer()
            Text(engineStatus.syncState.summary)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    (engineStatus.syncState.isReady ? CastNXTheme.success : CastNXTheme.warning)
                        .opacity(0.16)
                )
                .clipShape(RoundedRectangle(cornerRadius: CastNXTheme.cornerRadiusBadge))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(CastNXTheme.surface)
    }

    private var librarySidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("搜索游戏或 TitleID…", text: $library.searchQuery)
                .textFieldStyle(.roundedBorder)

            if library.filteredEntries.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("尚未导入游戏")
                        .font(.headline)
                    Text("将 Switch 1 (.nsp/.nsz/.xci) 或 Switch 2 (.nup / 导出目录 / build-seed) 拖入窗口即可按 TitleID 自动归组。")
                        .font(.caption)
                        .foregroundStyle(CastNXTheme.textSecondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CastNXTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: CastNXTheme.cornerRadiusCard))
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(library.filteredEntries) { entry in
                            Button {
                                appStore.selectedGameID = entry.titleID
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.title)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Text(entry.titleID)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(CastNXTheme.textSecondary)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    appStore.selectedGameID == entry.titleID
                                        ? CastNXTheme.accent.opacity(0.22)
                                        : CastNXTheme.surface
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(16)
    }

    private var detailWorkspace: some View {
        VStack(alignment: .leading, spacing: CastNXTheme.spacingSection) {
            Text("目标平台")
                .font(.headline)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                ForEach(PlatformTarget.allCases) { target in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(target.displayName)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(target.isSupportedInMacMVP ? "MVP 可用" : "规划中")
                                .font(.caption2)
                                .foregroundStyle(target.isSupportedInMacMVP ? CastNXTheme.success : CastNXTheme.textSecondary)
                        }
                        Text(target.availabilitySummary)
                            .font(.caption)
                            .foregroundStyle(CastNXTheme.textSecondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        appStore.selectedPlatform == target
                            ? CastNXTheme.surfaceElevated
                            : CastNXTheme.surface
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: CastNXTheme.cornerRadiusCard)
                            .stroke(
                                appStore.selectedPlatform == target ? CastNXTheme.accent : CastNXTheme.border,
                                lineWidth: 1
                            )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CastNXTheme.cornerRadiusCard))
                    .onTapGesture {
                        appStore.selectedPlatform = target
                    }
                }
            }

            Text(SaveInteroperability.sharedDmHostFormat.userNotice)
                .font(.caption)
                .foregroundStyle(CastNXTheme.textSecondary)

            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var complianceFooter: some View {
        HStack {
            Text("所有生成产物均仅限自用，不提供分发或分享入口。")
                .font(.caption2)
                .foregroundStyle(CastNXTheme.textSecondary)
            Spacer()
            Text("数据目录：\(appStore.paths.root.path)")
                .font(.caption2.monospaced())
                .foregroundStyle(CastNXTheme.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(CastNXTheme.surface)
    }
}
