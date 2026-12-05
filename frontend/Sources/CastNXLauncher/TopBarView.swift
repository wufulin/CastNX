import CastNXCore
import CastNXModel
import SwiftUI

/// 52pt unified top bar: brand home button, expanding search field, shared ADB pill, and `+ 添加游戏`.
public struct TopBarView: View {
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var library: LibraryStore
    @ObservedObject private var deviceStore: AndroidDeviceStore
    @FocusState private var searchFocused: Bool

    public init(appStore: AppStore) {
        self.appStore = appStore
        self.library = appStore.library
        self.deviceStore = appStore.deviceStore
    }

    public var body: some View {
        HStack(spacing: 12) {
            Button {
                appStore.openHome()
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(BrandConfig.appName)
                        .font(.manrope(16, .heavy))
                        .foregroundStyle(CastNXTheme.textPrimary)
                    Text("MVP")
                        .font(.manrope(11, .semibold))
                        .foregroundStyle(CastNXTheme.textTertiary)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CastNXTheme.textTertiary)
                TextField("搜索名称、全拼或 TitleID", text: $library.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textPrimary)
                    .focused($searchFocused)
                    .onChange(of: library.searchQuery) { _, newValue in
                        if !newValue.isEmpty && appStore.activeScreen != .home {
                            appStore.openHome()
                        }
                    }
                if !library.searchQuery.isEmpty {
                    Button {
                        library.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(CastNXTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11)
            .frame(width: searchFocused ? 290 : 230, height: 32)
            .background(Capsule().fill(CastNXTheme.surface))
            .overlay(
                Capsule().stroke(searchFocused ? CastNXTheme.focusBorder : CastNXTheme.border, lineWidth: 1)
            )
            .animation(.easeOut(duration: 0.2), value: searchFocused)

            TopBarDevicePillView(
                deviceStore: deviceStore,
                activeTitleID: appStore.selectedGame?.titleID,
                onInstallAdb: {
                    Task {
                        appStore.showToast("正在安装 Android 连接工具（adb）…")
                        let res = await appStore.engineStatus.repairToolchain(.installAndroidComponents)
                        await deviceStore.refresh()
                        appStore.showToast(res.succeeded ? "Android 连接工具已就绪" : "安装未完成，请检查 Homebrew / Android 命令行工具")
                    }
                },
                onToast: { msg in appStore.showToast(msg) }
            )

            Button {
                let urls = MacDesktopHelpers.pickGameFilesOrFolders()
                if !urls.isEmpty {
                    appStore.handleDroppedURLs(urls)
                }
            } label: {
                Text("＋ 添加游戏")
            }
            .buttonStyle(CastNXPillButtonStyle(highlighted: true))
        }
        .padding(.leading, 82)
        .padding(.trailing, 18)
        .frame(height: CastNXTheme.Metrics.topBarHeight)
        .background(CastNXTheme.canvas.opacity(0.55))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
        }
    }
}
