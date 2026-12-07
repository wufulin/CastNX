import CastNXCore
import CastNXModel
import SwiftUI

/// 52pt unified macOS 26 Tahoe top bar: CastNX brand logo + wordmark aligned on the traffic-light midline,
/// with interactive search, ADB device capsule, and `+ 添加游戏` mounted cleanly in the titlebar chrome.
public struct TopBarView: View {
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var library: LibraryStore
    @ObservedObject private var deviceStore: AndroidDeviceStore
    @ObservedObject private var appleDeviceStore: AppleDeviceStore
    public let transparentChrome: Bool
    @State private var trailingControlsWidth: CGFloat = 480
    @FocusState private var searchFocused: Bool

    public init(appStore: AppStore, transparentChrome: Bool = false) {
        self.appStore = appStore
        self.library = appStore.library
        self.deviceStore = appStore.deviceStore
        self.appleDeviceStore = appStore.appleDeviceStore
        self.transparentChrome = transparentChrome
    }

    public var body: some View {
        HStack(spacing: 12) {
            Button {
                appStore.openHome()
            } label: {
                HStack(alignment: .center, spacing: 9) {
                    if let logo = CastNXBrandAssets.topBarLogoImage {
                        Image(nsImage: logo)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 26, height: 26)
                            .shadow(color: .black.opacity(0.45), radius: 5, y: 1)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(BrandConfig.appName.uppercased())
                            .font(.manrope(15, .heavy))
                            .tracking(1.6)
                            .foregroundStyle(CastNXTheme.textPrimary)
                            .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                        Text("v0.2")
                            .font(.manrope(11, .semibold))
                            .foregroundStyle(CastNXTheme.textTertiary)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer()
        }
        .padding(.leading, 88)
        .padding(.trailing, max(24, trailingControlsWidth + 18))
        .frame(height: CastNXTheme.Metrics.topBarHeight)
        .background(transparentChrome ? Color.clear : CastNXTheme.canvas.opacity(0.55))
        .background(
            UnifiedTitlebarChrome(trailingWidth: $trailingControlsWidth) {
                trailingControls
            }
        )
        .overlay(alignment: .bottom) {
            if !transparentChrome {
                Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            }
        }
    }

    private var trailingControls: some View {
        HStack(spacing: 10) {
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
            .frame(width: searchFocused ? 260 : 210, height: 32)
            .background(Capsule().fill(Color.black.opacity(0.34)))
            .overlay(
                Capsule().stroke(searchFocused ? CastNXTheme.focusBorder : Color.white.opacity(0.14), lineWidth: 1)
            )
            .animation(.easeOut(duration: 0.2), value: searchFocused)

            TopBarDevicePillView(
                deviceStore: deviceStore,
                appleDeviceStore: appleDeviceStore,
                activeTitleID: appStore.selectedGame?.titleID,
                onInstallAdb: {
                    Task {
                        appStore.showToast("正在安装 Android 连接工具（adb）…")
                        let res = await appStore.engineStatus.repairToolchain(.installAndroidComponents)
                        await deviceStore.refresh()
                        appStore.showToast(res.succeeded ? "Android 连接工具已就绪" : "安装未完成，请检查 Homebrew / Android 命令行工具")
                    }
                },
                onOpenSaveCenter: {
                    appStore.openSaveCenter()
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
    }
}
