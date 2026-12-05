import AppKit
import CastNXCore
import CastNXLauncher
import CastNXModel
import SwiftUI

final class CastNXAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure `swift run CastNXApp` launches as a foreground desktop app with Dock icon & keyboard focus.
        NSApp.setActivationPolicy(.regular)
        if let dockIcon = CastNXBrandAssets.dockIconImage {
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
struct CastNXApp: App {
    @NSApplicationDelegateAdaptor(CastNXAppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup(BrandConfig.appName) {
            CastNXRootView(store: store)
                .frame(
                    minWidth: CastNXTheme.Metrics.minWindowWidth,
                    minHeight: CastNXTheme.Metrics.minWindowHeight
                )
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(
            width: CastNXTheme.Metrics.defaultWindowWidth,
            height: CastNXTheme.Metrics.defaultWindowHeight
        )
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于 \(BrandConfig.appName)") {
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: BrandConfig.appName,
                        .applicationIcon: CastNXBrandAssets.dockIconImage as Any,
                        .credits: NSAttributedString(
                            string: "CastNX — 将你合法提取的 Switch 1 / Switch 2 游戏原生投送到 macOS、Android、iOS 与 Windows 11 x64。\n仅限自用，不分发任何游戏或密钥。"
                        ),
                    ])
                }
            }
        }
    }
}
