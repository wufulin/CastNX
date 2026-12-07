import CastNXCore
import CastNXModel
import SwiftUI
import UniformTypeIdentifiers

/// Top-level CastNX MVP Launcher view wiring Home, Export Page, Mandatory Signing Key Modal,
/// Progress Session, Shared ADB Device status, drag-and-drop, and keyboard/gamepad navigation.
public struct CastNXRootView: View {
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var library: LibraryStore
    @ObservedObject private var engineStatus: EngineStatusStore
    @ObservedObject private var deviceStore: AndroidDeviceStore
    @ObservedObject private var exportSession: ExportSessionStore
    @StateObject private var padNav = PadNavigationController()
    @State private var isDropTargeted = false

    public init(store: AppStore) {
        self.appStore = store
        self.library = store.library
        self.engineStatus = store.engineStatus
        self.deviceStore = store.deviceStore
        self.exportSession = store.exportSession
    }

    public var body: some View {
        let activeTitleID = library.entries.isEmpty
            ? nil
            : (exportSession.activeGame?.titleID ?? appStore.selectedGame?.titleID)
        let isHomeWithLibrary = appStore.activeScreen == .home && !library.entries.isEmpty

        ZStack {
            HomeBackdropView(
                titleID: appStore.activeScreen == .home ? (library.entries.isEmpty ? nil : appStore.selectedGame?.titleID) : activeTitleID,
                artworkStore: appStore.artworkStore,
                frosted: appStore.activeScreen != .home
            )

            VStack(spacing: 0) {
                TopBarView(appStore: appStore, transparentChrome: isHomeWithLibrary)
                activeScreenView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .ignoresSafeArea(.container, edges: .top)

            if exportSession.showSigningKeyModal {
                SigningKeyModalView(session: exportSession, engineStatus: engineStatus)
                    .transition(.opacity)
                    .zIndex(50)
            }

            if let toast = appStore.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.manrope(12.5, .bold))
                        .foregroundStyle(CastNXTheme.primaryInk)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(CastNXTheme.primary.opacity(0.96)))
                        .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
                        .padding(.bottom, 84)
                }
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .zIndex(60)
            }

            if isDropTargeted {
                let dropInset: CGFloat = 10
                let dropRadius = max(12, CastNXTheme.Radii.window - dropInset)
                RoundedRectangle(cornerRadius: dropRadius, style: .continuous)
                    .strokeBorder(CastNXTheme.primary, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
                    .background(
                        RoundedRectangle(cornerRadius: dropRadius, style: .continuous)
                            .fill(CastNXTheme.canvas.opacity(0.55))
                    )
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 32, weight: .bold))
                                .foregroundStyle(CastNXTheme.primary)
                            Text("松开以按 TitleID 归组导入游戏或 prod.keys")
                                .font(.manrope(16, .heavy))
                                .foregroundStyle(CastNXTheme.textPrimary)
                        }
                    }
                    .padding(dropInset)
                    .zIndex(70)
            }
        }
        .foregroundStyle(CastNXTheme.textPrimary)
        .preferredColorScheme(.dark)
        .onAppear {
            appStore.bootstrap()
            padNav.start { action in
                handleNavAction(action)
            }
        }
        .onDisappear {
            padNav.stop()
            deviceStore.stopPolling()
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            MacDesktopHelpers.extractDroppedFileURLs(from: providers) { urls in
                if !urls.isEmpty {
                    appStore.handleDroppedURLs(urls)
                }
            }
            return true
        }
        .sheet(isPresented: $deviceStore.showUsbGuideSheet) {
            UsbDebuggingGuideSheet(
                onDismiss: { deviceStore.showUsbGuideSheet = false },
                onEnterWireless: { deviceStore.enterWirelessPairing() }
            )
        }
        .sheet(isPresented: Binding(
            get: { appStore.saveCenterSheetGameID != nil },
            set: { if !$0 { appStore.closeSaveCenter() } }
        )) {
            if let gid = appStore.saveCenterSheetGameID,
               let game = library.entries.first(where: { $0.titleID == gid }) {
                SaveCenterView(game: game, appStore: appStore)
            }
        }
        .sheet(isPresented: Binding(
            get: { appStore.freeSpaceSheetGameID != nil },
            set: { if !$0 { appStore.closeFreeSpace() } }
        )) {
            FreeSpaceView(
                appStore: appStore,
                gameID: appStore.freeSpaceSheetGameID == "__overview__" ? nil : appStore.freeSpaceSheetGameID,
                startsInOverview: appStore.freeSpaceStartsInOverview
            )
        }
        .onKeyPress(.leftArrow) {
            guard appStore.activeScreen == .home && !library.entries.isEmpty else { return .ignored }
            appStore.selectAdjacentGame(delta: -1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            guard appStore.activeScreen == .home && !library.entries.isEmpty else { return .ignored }
            appStore.selectAdjacentGame(delta: 1)
            return .handled
        }
        .onKeyPress(.return) {
            guard appStore.activeScreen == .home, let game = appStore.selectedGame else { return .ignored }
            if game.hasMacBuild, let path = game.macAppPath {
                MacDesktopHelpers.launchMacApp(at: URL(fileURLWithPath: path))
                appStore.showToast("正在启动 \(game.title)（Mac）")
            } else {
                appStore.openExport(for: game)
            }
            return .handled
        }
        .onKeyPress(.escape) {
            if exportSession.showSigningKeyModal {
                exportSession.closeSigningKeyModal()
                return .handled
            }
            if exportSession.showPreflight && !exportSession.preflightRunning {
                exportSession.showPreflight = false
                return .handled
            }
            if appStore.activeScreen == .export {
                appStore.openHome()
                return .handled
            }
            return .ignored
        }
        .animation(.easeOut(duration: 0.18), value: exportSession.showSigningKeyModal)
        .animation(.easeOut(duration: 0.18), value: appStore.toastMessage)
    }

    @ViewBuilder
    private var activeScreenView: some View {
        switch appStore.activeScreen {
        case .home:
            HomeView(appStore: appStore)
        case .export:
            if let game = exportSession.activeGame ?? appStore.selectedGame {
                ExportView(game: game, appStore: appStore)
            } else {
                HomeView(appStore: appStore)
            }
        case .session:
            ExportSessionView(appStore: appStore)
        }
    }

    private func handleNavAction(_ action: PadNavigationController.Action) {
        switch action {
        case .left:
            if appStore.activeScreen == .home { appStore.selectAdjacentGame(delta: -1) }
        case .right:
            if appStore.activeScreen == .home { appStore.selectAdjacentGame(delta: 1) }
        case .confirm:
            if appStore.activeScreen == .home, let game = appStore.selectedGame {
                if game.hasMacBuild, let path = game.macAppPath {
                    MacDesktopHelpers.launchMacApp(at: URL(fileURLWithPath: path))
                } else {
                    appStore.openExport(for: game)
                }
            }
        case .back:
            if exportSession.showSigningKeyModal {
                exportSession.closeSigningKeyModal()
            } else if appStore.activeScreen == .export {
                appStore.openHome()
            }
        }
    }
}
