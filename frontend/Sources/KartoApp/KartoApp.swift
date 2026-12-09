import AppKit
import KartoCore
import KartoLauncher
import KartoModel
import SwiftUI

final class KartoAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure `swift run KartoApp` launches as a foreground desktop app with Dock icon & keyboard focus.
        NSApp.setActivationPolicy(.regular)
        if let dockIcon = KartoBrandAssets.dockIconImage {
            NSApp.applicationIconImage = dockIcon
        }
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            for window in NSApp.windows {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct KartoApp: App {
    @NSApplicationDelegateAdaptor(KartoAppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup(BrandConfig.appName) {
            KartoRootView(store: store)
                .frame(
                    minWidth: KartoTheme.Metrics.minWindowWidth,
                    minHeight: KartoTheme.Metrics.minWindowHeight
                )
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(
            width: KartoTheme.Metrics.defaultWindowWidth,
            height: KartoTheme.Metrics.defaultWindowHeight
        )
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于 \(BrandConfig.appName)") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: BrandConfig.appName,
                        .applicationIcon: KartoBrandAssets.dockIconImage as Any,
                        .credits: NSAttributedString(
                            string: "Karto — 将你合法提取的 Switch 1 / Switch 2 游戏原生投送到 macOS、Android、iOS 与 Windows 11 x64。\n仅限自用，不分发任何游戏或密钥。"
                        ),
                    ])
                }
            }
        }
    }
}
